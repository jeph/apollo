import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/data/rpc_message_codec.dart';
import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/shared/crypto/background_sha256.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;
import 'package:pool/pool.dart';
import 'package:stream_channel/stream_channel.dart';

const _sendAttachmentsFailure = 'Could not send attachments.';

final class JsonRpcClientAdapter implements ApolloRpcClient {
  new(
    StreamChannel<Object?> channel, {
    required this._checkConnectionEvery,
    required this._checkConnectionNow,
    required this._remoteEnd,
    required this._log,
    this._helloSyncFrom,
  }) : _peer = json_rpc_2.Peer.withoutJson(channel) {
    _updateConnectionCheck();
    _eventsController = StreamController<RpcServerEvent>.broadcast(
      onListen: _flushPendingEvents,
    );
    _peer.registerFallback(_handleServerNotification);
    _listenFuture = _peer.listen();
    unawaited(_finishWithConnection());
  }

  final json_rpc_2.Peer _peer;
  final void Function(Duration interval) _checkConnectionEvery;
  final void Function(Duration patience) _checkConnectionNow;
  final RpcTransportException? Function() _remoteEnd;
  final AppLogger _log;
  final Completer<SyncResult?> _helloSync = Completer<SyncResult?>();
  SyncPosition? _helloSyncFrom;
  List<RpcServerEvent>? _eventsAfterHelloSync;
  Duration? _connectionCheckInterval;
  int _pendingRequests = 0;
  int _pendingUploads = 0;
  int _pendingDownloads = 0;
  bool _awaitingReply = false;
  late final StreamController<RpcServerEvent> _eventsController;
  final List<RpcServerEvent> _pendingEvents = <RpcServerEvent>[];
  bool _hasHadListener = false;
  late final Future<void> _listenFuture;
  Future<void> _stagedSends = Future<void>.value();
  final _downloadSlots = Pool(maxInFlightAttachmentChunks);

  @override
  Stream<RpcServerEvent> get events => _eventsController.stream;

  @override
  void setAwaitingReply({required bool awaiting}) {
    _awaitingReply = awaiting;
    _updateConnectionCheck();
  }

  @override
  void checkConnection() => _checkConnectionNow(
    // A ping queues behind file data on a slow connection.
    _pendingUploads + _pendingDownloads > 0
        ? waitingConnectionCheckInterval
        : networkChangeCheckInterval,
  );

  void _updateConnectionCheck() {
    // A ping queues behind upload data, so a slow upload needs more time.
    final waiting =
        _pendingUploads == 0 && (_awaitingReply || _pendingRequests > 0);
    final interval = waiting
        ? waitingConnectionCheckInterval
        : quietConnectionCheckInterval;
    if (interval == _connectionCheckInterval) return;
    _connectionCheckInterval = interval;
    _checkConnectionEvery(interval);
  }

  @override
  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  }) {
    if (_peer.isClosed) return;
    final notification = WireNotification.visibility(
      VisibilityParams(
        conversationId: conversationId,
        previews: previews.toList(growable: false),
        screenConversationId: screenConversationId,
        canControlPhone: canControlPhone ? true : null,
        tellingConversationId: tellingConversationId,
      ),
    );
    _peer.sendNotification(notification.method, notification.params);
  }

  @override
  Future<bool> shareScreen(String requestId, SharedScreen screen) async {
    final image = screen.image;
    if (image != null) _checkPictureSize(image);
    return await _answerScreenRequest(
      ShareScreenParams(
        requestId: requestId,
        app: screen.app,
        data: image,
        elements: screen.elements,
      ),
      isUpload: image != null,
    );
  }

  @override
  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason) =>
      _answerScreenRequest(
        ShareScreenParams(
          requestId: requestId,
          error: screenErrorToWire(reason),
        ),
      );

  Future<bool> _answerScreenRequest(
    ShareScreenParams params, {
    bool isUpload = false,
  }) => _callTyped(
    WireRequest.shareScreen(params).map((result) => result.accepted),
    isUpload: isUpload,
  );

  @override
  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result) =>
      _reportPhone(phoneActionReportToWire(requestId, result));

  @override
  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  ) => _reportPhone(phoneFailureReportToWire(requestId, failure));

  Future<bool> _reportPhone(ReportPhoneActionParams params) => _callTyped(
    WireRequest.reportPhoneAction(params).map((result) => result.accepted),
  );

  @override
  Future<PairCredentials> pair({required String deviceName}) {
    return _callTyped(
      WireRequest.pair(PairParams(deviceName: deviceName))
          .map(pairCredentialsFromWire),
    );
  }

  @override
  Future<bool> beginPush({required String fid, required String requestId}) =>
      _callTyped(
        WireRequest.beginPush(BeginPushParams(fid: fid, requestId: requestId))
            .map((result) => result.authorized),
        failureMessage: 'Could not begin push authorization',
      );

  @override
  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  }) => _acknowledgePush(
    WireRequest.confirmPush(
      ConfirmPushParams(fid: fid, requestId: requestId, challenge: challenge),
    ),
  );

  @override
  Future<void> clearPush() =>
      _acknowledgePush(WireRequest.clearPush(ClearPushParams()));

  Future<void> _acknowledgePush(WireRequest<void> request) => _callTyped(
    request,
    failureMessage: 'Could not update push authorization',
    invalidResponseMessage: 'Invalid push acknowledgement',
  );

  @override
  Future<SendReceipt> send({
    required String conversationId,
    required String clientMessageId,
    required String text,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
    bool resumeUpload = false,
  }) async {
    Future<SendReceipt> submit(List<UploadWire>? uploads, {Uint8List? data}) {
      final params = SendParams(
        attachments: uploads,
        data: data,
        conversationId: conversationId,
        clientMessageId: clientMessageId,
        text: text,
        inboxCardId: inboxCardId,
        canShowScreen: canShowScreen ? true : null,
        canControlPhone: canControlPhone ? true : null,
        fromLive: fromLive ? true : null,
        callContext: [for (final turn in callContext) spokenTurnToWire(turn)],
        spokenLines: [for (final line in spokenLines) spokenLineToWire(line)],
      );
      return _callTyped(
        WireRequest.send(params).map(sendReceiptFromWire),
        failureMessage: uploads == null ? null : _sendAttachmentsFailure,
        isUpload: uploads != null,
      );
    }

    if (attachments.isEmpty) return await submit(null);
    final total = attachments.fold<int>(
      0,
      (sum, file) => sum + file.bytes.length,
    );
    if (total <= rpcAttachmentChunkBytes) {
      final data = BytesBuilder(copy: false);
      for (final file in attachments) {
        data.add(file.bytes);
      }
      return await submit([
        for (final file in attachments) _uploadToWire(file),
      ], data: data.takeBytes());
    }

    final files = attachments.toList(growable: false);
    final previous = _stagedSends;
    final done = Completer<void>();
    _stagedSends = done.future;
    try {
      await previous;
      final checksums = _checksums(files)..ignore();
      final uploaded = resumeUpload ? await _uploadOffset(clientMessageId) : 0;
      final chunks = await _uploadChunks(clientMessageId, files, uploaded);
      final sha256 = await checksums;
      final receipt = submit([
        for (final (index, file) in files.indexed)
          _uploadToWire(file, sha256: sha256[index]),
      ])..ignore();
      await Future.wait(chunks);
      return await receipt;
    } finally {
      done.complete();
    }
  }

  Future<Iterable<Future<void>>> _uploadChunks(
    String clientMessageId,
    List<OutgoingAttachment> files,
    int uploaded,
  ) async {
    final inFlight = Queue<Future<void>>();
    final missing = Queue.of(files.expand(_chunksOf));
    var offset = 0;
    while (offset < uploaded && missing.isNotEmpty) {
      offset += missing.removeFirst().length;
    }
    if (offset != uploaded) {
      return await _uploadChunks(clientMessageId, files, 0);
    }
    for (final chunk in missing) {
      if (inFlight.length == maxInFlightAttachmentChunks) {
        await inFlight.removeFirst();
      }
      inFlight.add(
        _uploadChunk(
          UploadChunkParams(
            clientMessageId: clientMessageId,
            offset: offset,
            // Without a copy, sending a view would copy the whole file.
            data: Uint8List.fromList(chunk),
          ),
          nextOffset: offset + chunk.length,
        )..ignore(),
      );
      offset += chunk.length;
    }
    return inFlight;
  }

  Future<int> _uploadOffset(String clientMessageId) => _callTyped(
    WireRequest.uploadOffset(
      UploadOffsetParams(clientMessageId: clientMessageId),
    ).map((result) => result.nextOffset),
    failureMessage: _sendAttachmentsFailure,
  );

  Future<void> _uploadChunk(
    UploadChunkParams params, {
    required int nextOffset,
  }) async {
    final result = await _callTyped(
      WireRequest.uploadChunk(params),
      failureMessage: _sendAttachmentsFailure,
      isUpload: true,
    );
    if (result.nextOffset != nextOffset) {
      throw const RpcTransportException('Invalid attachment upload offset.');
    }
  }

  @override
  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  }) async {
    final inFlight = Queue<Future<_DownloadedChunk>>();
    String? sha256;
    Future<void> writeNext() async {
      final chunk = await inFlight.removeFirst();
      await write(chunk.bytes);
      sha256 = chunk.fileSha256;
    }

    for (
      var next = offset;
      next < attachment.sizeBytes;
      next += rpcAttachmentChunkBytes
    ) {
      if (inFlight.length == maxInFlightAttachmentChunks) {
        await writeNext();
      }
      inFlight.add(_downloadChunk(attachment, next)..ignore());
    }
    while (inFlight.isNotEmpty) {
      await writeNext();
    }
    return sha256 ??
        (throw const InvalidRpcParamsException('Missing attachment checksum.'));
  }

  Future<_DownloadedChunk> _downloadChunk(
    ChatAttachment attachment,
    int offset,
  ) async {
    final GetAttachmentResult result;
    _pendingDownloads++;
    try {
      result = await _downloadSlots.withResource(
        () => _callTyped(
          WireRequest.getAttachment(
            GetAttachmentParams(id: attachment.id, offset: offset),
          ),
          failureMessage: 'Could not retrieve the attachment.',
        ),
      );
    } finally {
      _pendingDownloads--;
    }
    final size = (attachment.sizeBytes - offset).clamp(
      0,
      rpcAttachmentChunkBytes,
    );
    if (result.data.length != size) {
      throw const InvalidRpcParamsException('Invalid attachment data.');
    }
    return (bytes: result.data, fileSha256: result.fileSha256);
  }

  @override
  Future<void> readConversation({
    required String conversationId,
    required int throughId,
  }) async {
    await _callTyped(
      WireRequest.readConversation(
        ReadConversationParams(
          conversationId: conversationId,
          throughId: throughId,
        ),
      ),
    );
  }

  @override
  Future<void> readInbox({required int throughId}) async {
    await _callTyped(
      WireRequest.readInbox(ReadInboxParams(throughId: throughId)),
    );
  }

  @override
  Future<void> ack({required String eventId, bool isSeen = true}) async {
    final result = await _callTyped(
      WireRequest.ack(
        AckParams(eventId: eventId, isSeen: isSeen ? null : false),
      ),
    );
    if (!result.ok) {
      throw const GatewayUnavailableRpcException(
        'Hermes did not accept the event acknowledgement',
      );
    }
  }

  @override
  Future<bool> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
  }) => _callTyped(
    WireRequest.addSpokenLines(
      AddSpokenLinesParams(
        conversationId: conversationId,
        lines: [for (final line in lines) spokenLineToWire(line)],
      ),
    ).map((result) => result.added),
  );

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) {
    return _callTyped(
      WireRequest.cancelQueued(
        CancelQueuedParams(
          conversationId: conversationId,
          clientMessageId: clientMessageId,
        ),
      ).map((result) => result.cancelled),
    );
  }

  @override
  Future<StopReceipt> stop({required String conversationId}) {
    return _callTyped(
      WireRequest.stop(StopParams(conversationId: conversationId))
          .map(stopReceiptFromWire),
    );
  }

  @override
  Future<RespondReceipt> respond({
    required String promptId,
    required String conversationId,
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  }) {
    return _callTyped(
      WireRequest.respond(
        RespondParams(
          promptId: promptId,
          conversationId: conversationId,
          choice: choice,
          choices: choices,
          provider: provider,
          text: text,
          skip: skip,
          cancel: cancel,
        ),
      ).map(respondReceiptFromWire),
    );
  }

  @override
  Future<SyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  }) async {
    final synced = await _takeHelloSync(
      (conversationCursor: conversationCursor, inboxRevision: inboxRevision),
      knownPromptIds: knownPromptIds,
      continuation: continuation,
    );
    var page =
        synced ??
        await _callTyped<SyncResult>(
          WireRequest.sync(
            SyncParams(
              inboxRevision: inboxRevision,
              conversationCursor: conversationCursor,
              knownPromptIds: knownPromptIds,
              continuation: continuation,
            ),
          ),
        );
    if (page.inboxPrefix == null) {
      final open = {for (final prompt in page.prompts) prompt.promptId};
      return syncSnapshotFromWire(
        page,
        closedPromptIds: synced == null
            ? page.closedPromptIds
            : [
                for (final id in knownPromptIds)
                  if (!open.contains(id)) id,
              ],
      );
    }
    final prefix = StringBuffer();
    var previous = continuation ?? 0;
    while (page.inboxPrefix != null) {
      final fragment = page.inboxPrefix!;
      final next = page.continuation;
      if (next == null || next <= previous || fragment.isEmpty) {
        throw const RpcTransportException('Invalid Inbox continuation');
      }
      prefix.write(fragment);
      previous = next;
      page = await _callTyped(
        WireRequest.sync(
          SyncParams(
            inboxRevision: inboxRevision,
            knownPromptIds: const [],
            continuation: next,
          ),
        ),
      );
    }
    if (page.inbox.length != 1) {
      throw const RpcTransportException('Missing Inbox card after fragment');
    }
    return syncSnapshotFromWire(page, prefix: prefix.toString());
  }

  /// The answer to the sync asked for in the hello, if it fits this one.
  Future<SyncResult?> _takeHelloSync(
    SyncPosition position, {
    required List<String> knownPromptIds,
    required int? continuation,
  }) async {
    final askedFrom = _helloSyncFrom;
    final laterEvents = _eventsAfterHelloSync;
    _helloSyncFrom = null;
    _eventsAfterHelloSync = null;
    laterEvents?.forEach(_emitEvent);
    if (askedFrom != position || continuation != null) return null;
    final synced = await _whilePending(() => _helloSync.future);
    // Hermes didn't know the prompts, so only a complete list shows which
    // ones have closed.
    final isIncomplete = synced?.continuation != null;
    return isIncomplete && knownPromptIds.isNotEmpty ? null : synced;
  }

  @override
  Future<List<RpcSlashCommand>> commands() {
    return _callTyped(
      WireRequest.commands(CommandsParams()).map(commandsFromWire),
    );
  }

  @override
  Future<RenameReceipt> rename({
    required String conversationId,
    required String title,
  }) {
    return _callTyped(
      WireRequest.rename(
        RenameParams(conversationId: conversationId, title: title),
      ).map(renameReceiptFromWire),
    );
  }

  @override
  Future<DeleteReceipt> delete({required String conversationId}) {
    return _callTyped(
      WireRequest.delete(DeleteParams(conversationId: conversationId))
          .map(deleteReceiptFromWire),
    );
  }

  @override
  Future<RpcHistoryPage> history({
    required String conversationId,
    int? afterId,
    int? beforeId,
    int? limit,
    String? fingerprint,
  }) {
    return _callTyped(
      WireRequest.history(
        HistoryParams(
          conversationId: conversationId,
          afterId: afterId,
          beforeId: beforeId,
          limit: limit,
          fingerprint: fingerprint,
        ),
      ).map(historyPageFromWire),
    );
  }

  @override
  Future<MessageMatchPage> search(String query, {int? beforeId}) => _callTyped(
    WireRequest.search(SearchParams(query: query, beforeId: beforeId))
        .map(messageMatchPageFromWire),
  );

  @override
  Future<StartedLiveCall> startLive({
    required String conversationId,
    required String offerSdp,
    String? voice,
    String? language,
    String? timeZone,
    String? agentName,
  }) => _callTyped(
    WireRequest.startLive(
      StartLiveParams(
        conversationId: conversationId,
        offerSdp: offerSdp,
        voice: voice,
        language: language,
        timeZone: timeZone,
        agentName: agentName,
      ),
    ).map(startedLiveCallFromWire),
    failureMessage: 'Could not start Live.',
  );

  @override
  Future<String?> lookAtScreen(
    Uint8List jpeg, {
    String? question,
    String? agentName,
  }) async {
    _checkPictureSize(jpeg);
    return await _callTyped(
      WireRequest.lookAtScreen(
        LookAtScreenParams(
          data: jpeg,
          question: question,
          agentName: agentName,
        ),
      ).map((result) => result.text),
      failureMessage: 'Could not look at the screen.',
    );
  }

  @override
  Future<LiveStatus> liveStatus() => _callTyped(
    WireRequest.liveStatus(LiveStatusParams()).map(liveStatusFromWire),
  );

  @override
  Future<bool> checkTelling(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  }) => _callTyped(
    WireRequest.checkTelling(
      CheckTellingParams(
        text: text,
        isSummary: isSummary ? true : null,
        said: [for (final line in said) saidLineToWire(line)],
      ),
    ).map((result) => result.isTold),
    failureMessage: 'Could not check what the user heard.',
  );

  @override
  Future<void> close() async {
    await _peer.close();
    await _ignoreShutdownErrors(_listenFuture);
    await _closeEvents();
  }

  Future<T> _callTyped<T>(
    WireRequest<T> request, {
    String? failureMessage,
    String? invalidResponseMessage,
    bool isUpload = false,
  }) async {
    final method = request.method;
    if (_peer.isClosed) {
      throw const RpcTransportException('RPC connection is closed');
    }
    final Object? rawResult;
    try {
      rawResult = await _whilePending(
        () => _peer.sendRequest(method, request.params),
        isUpload: isUpload,
      );
    } on json_rpc_2.RpcException catch (error) {
      throw mapRpcErrorToDomain(
        code: error.code,
        message: error.message,
        data: error.data,
        failureMessage: failureMessage,
      );
    } on Object catch (error) {
      throw RpcTransportException(
        failureMessage ?? 'RPC request $method failed: $error',
      );
    }

    return await _decodeResult(
      request,
      rawResult,
      invalidMessage: invalidResponseMessage ?? failureMessage,
    );
  }

  Future<T> _whilePending<T>(
    Future<T> Function() reply, {
    bool isUpload = false,
  }) async {
    _pendingRequests++;
    if (isUpload) {
      _pendingUploads++;
      _connectionCheckInterval = null;
    }
    _updateConnectionCheck();
    try {
      return await reply();
    } finally {
      _pendingRequests--;
      if (isUpload) _pendingUploads--;
      _updateConnectionCheck();
    }
  }

  void _handleServerNotification(json_rpc_2.Parameters parameters) {
    if (_eventsController.isClosed) {
      return;
    }
    if (parameters.method == rpcEventSynced) {
      _receiveHelloSync(parameters.value);
      return;
    }
    parseServerEvents(
      method: parameters.method,
      rawParams: parameters.value,
    ).forEach(_emitEvent);
  }

  void _receiveHelloSync(Object? params) {
    if (_helloSync.isCompleted) return;
    _helloSync.complete(syncedFromWire(params));
    if (_helloSyncFrom != null) _eventsAfterHelloSync = [];
  }

  void _emitEvent(RpcServerEvent event) {
    // Whoever merges the answer to the hello has to start watching for newer
    // changes first, or the answer would undo them.
    if (_eventsAfterHelloSync case final laterEvents?) {
      laterEvents.add(event);
      return;
    }
    if (_eventsController.hasListener) {
      _eventsController.add(event);
      return;
    }
    if (!_hasHadListener) {
      _pendingEvents.add(event);
    }
  }

  void _flushPendingEvents() {
    _hasHadListener = true;
    _pendingEvents
      ..forEach(_eventsController.add)
      ..clear();
  }

  Future<void> _finishWithConnection() async {
    try {
      await _listenFuture;
      if (_remoteEnd() case final end?) _logDrop(end);
    } on Object catch (error, stackTrace) {
      if (!_isDroppedConnection(error)) rethrow;
      _logDrop(error, stackTrace);
    } finally {
      await _closeEvents();
    }
  }

  void _logDrop(Object error, [StackTrace? stackTrace]) => _log.warning(
    'The connection to Hermes dropped',
    tag: gatewayLogTag,
    error: error,
    stackTrace: stackTrace,
  );

  Future<void> _closeEvents() async {
    _pendingEvents.clear();
    if (!_helloSync.isCompleted) _helloSync.complete(null);
    if (!_eventsController.isClosed) {
      await _eventsController.close();
    }
  }
}

bool _isDroppedConnection(Object error) =>
    error is TruncatedMessageException || error is RpcTransportException;

void _checkPictureSize(Uint8List jpeg) {
  if (jpeg.length <= maxScreenCaptureBytes) return;
  throw const InvalidRpcParamsException('The screen picture is too large.');
}

Iterable<Uint8List> _chunksOf(OutgoingAttachment file) sync* {
  final bytes = file.bytes;
  for (var start = 0; start < bytes.length; start += rpcAttachmentChunkBytes) {
    final end = (start + rpcAttachmentChunkBytes).clamp(0, bytes.length);
    yield Uint8List.sublistView(bytes, start, end);
  }
}

UploadWire _uploadToWire(OutgoingAttachment file, {String? sha256}) =>
    UploadWire(
      name: file.name,
      mimeType: file.mimeType,
      sizeBytes: file.bytes.length,
      sha256: sha256,
      inlineImage: file.inlineImage,
    );

typedef _DownloadedChunk = ({Uint8List bytes, String? fileSha256});

Future<List<String>> _checksums(List<OutgoingAttachment> files) async => [
  for (final file in files) await sha256OfBytes(file.bytes),
];

T _decodeResult<T>(
  WireRequest<T> request,
  Object? rawResult, {
  String? invalidMessage,
}) {
  final method = request.method;
  final normalized = tryAsStringKeyedMap(rawResult);
  if (normalized == null) {
    throw RpcTransportException('expected JSON object result for $method');
  }
  try {
    return request.decode(normalized);
  } on Object catch (error) {
    throw RpcTransportException(
      invalidMessage ?? 'invalid $method response payload: $error',
    );
  }
}

final class JsonRpcClientFactory implements ApolloRpcClientFactory {
  const new({required this._log});

  final AppLogger _log;

  @override
  ApolloRpcClient create(GatewayChannel channel, {SyncPosition? syncFrom}) =>
      JsonRpcClientAdapter(
        StreamChannel.withCloseGuarantee(channel.messages, channel.sink),
        checkConnectionEvery: channel.checkConnectionEvery,
        checkConnectionNow: channel.checkConnectionNow,
        remoteEnd: () => channel.remoteEnd,
        log: _log,
        helloSyncFrom: syncFrom,
      );
}

Uint8List encodeHello({required int protocolVersion, SyncPosition? syncFrom}) {
  final request = _helloRequest(protocolVersion, syncFrom: syncFrom);
  return encodeRpcMessage({
    'jsonrpc': '2.0',
    'method': request.method,
    'params': request.params,
    'id': 0,
  });
}

HelloInfo decodeHello(Uint8List reply) {
  final Object? decoded;
  try {
    decoded = decodeRpcMessage(reply);
  } on FormatException catch (error) {
    throw RpcTransportException('invalid hello reply: $error');
  }
  return switch (decoded) {
    {
      'error':
          {'code': final int code, 'message': final String message} &&
          final Map<String, dynamic> error,
    } =>
      throw mapRpcErrorToDomain(
        code: code,
        message: message,
        data: error['data'],
      ),
    {'result': final result} => _decodeResult(
      _helloRequest(apolloProtocolVersion),
      result,
    ),
    _ => throw const RpcTransportException('invalid hello reply'),
  };
}

WireRequest<HelloInfo> _helloRequest(
  int protocolVersion, {
  SyncPosition? syncFrom,
}) => WireRequest.hello(
  HelloParams(
    protocolVersion: protocolVersion,
    syncFrom: syncFrom == null
        ? null
        : SyncPositionWire(
            conversationCursor: syncFrom.conversationCursor,
            inboxRevision: syncFrom.inboxRevision,
          ),
  ),
).map(helloInfoFromWire);

Future<void> _ignoreShutdownErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
