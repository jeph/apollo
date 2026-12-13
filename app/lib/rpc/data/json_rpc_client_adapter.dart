import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/data/noise_stream_channel.dart';
import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;
import 'package:stream_channel/stream_channel.dart';

final class JsonRpcClientAdapter implements ApolloRpcClient {
  new(StreamChannel<String> channel) : _peer = json_rpc_2.Peer(channel) {
    _eventsController = StreamController<RpcServerEvent>.broadcast(
      onListen: _flushPendingEvents,
    );
    _peer.registerFallback(_handleServerNotification);
    _listenFuture = _peer.listen();
    unawaited(_listenFuture.whenComplete(_closeEvents));
  }

  factory overNoise(NoiseEncryptedChannel channel) {
    return JsonRpcClientAdapter(NoiseStringStreamChannel(channel));
  }

  final json_rpc_2.Peer _peer;
  late final StreamController<RpcServerEvent> _eventsController;
  final List<RpcServerEvent> _pendingEvents = <RpcServerEvent>[];
  bool _hasHadListener = false;
  late final Future<void> _listenFuture;

  @override
  Stream<RpcServerEvent> get events => _eventsController.stream;

  @override
  Future<HelloInfo> hello({int protocolVersion = apolloProtocolVersion}) {
    return _callTyped(
      method: rpcMethodHello,
      params: HelloParams(protocolVersion: protocolVersion).toJson(),
      parse: (json) => helloInfoFromWire(HelloResult.fromJson(json)),
    );
  }

  @override
  Future<PairCredentials> pair({required String deviceName}) {
    return _callTyped(
      method: rpcMethodPair,
      params: PairParams(deviceName: deviceName).toJson(),
      parse: (json) => pairCredentialsFromWire(PairResult.fromJson(json)),
    );
  }

  @override
  Future<bool> beginPush({required String fid, required String requestId}) =>
      _callTyped(
        method: rpcMethodBeginPush,
        params: BeginPushParams(fid: fid, requestId: requestId).toJson(),
        parse: (json) => BeginPushResult.fromJson(json).authorized,
        failureMessage: 'Could not begin push authorization',
      );

  @override
  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  }) => _acknowledgePush(
    rpcMethodConfirmPush,
    ConfirmPushParams(
      fid: fid,
      requestId: requestId,
      challenge: challenge,
    ).toJson(),
  );

  @override
  Future<void> clearPush() =>
      _acknowledgePush(rpcMethodClearPush, ClearPushParams().toJson());

  Future<void> _acknowledgePush(
    String method,
    Map<String, dynamic> params,
  ) async {
    final result = await _sendMapRequest(
      method,
      params,
      'Could not update push authorization',
    );
    if (result.isNotEmpty) {
      throw const RpcTransportException('Invalid push acknowledgement');
    }
  }

  @override
  Future<SendReceipt> send({
    required String conversationId,
    required String clientMessageId,
    required String text,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
  }) async {
    final error = outgoingAttachmentValidationError(attachments);
    if (error != null) throw InvalidRpcParamsException(error);
    final params = SendParams(
      attachments: attachments.isEmpty
          ? null
          : await _encodeUploads(attachments),
      conversationId: conversationId,
      clientMessageId: clientMessageId,
      text: text,
      inboxCardId: inboxCardId,
    ).toJson();
    if (inboxCardId == null) {
      params.remove('inbox_card_id');
    }
    if (attachments.isEmpty) {
      params.remove('attachments');
    }
    return await _callTyped(
      method: rpcMethodSend,
      failureMessage: attachments.isEmpty
          ? null
          : 'Could not send attachments.',
      params: params,
      parse: (json) => sendReceiptFromWire(SendResult.fromJson(json)),
    );
  }

  @override
  Future<Uint8List> downloadAttachment(ChatAttachment attachment) async {
    if (!attachment.isValid) {
      throw const InvalidRpcParamsException('Invalid attachment.');
    }
    final result = await _callTyped(
      method: rpcMethodGetAttachment,
      params: GetAttachmentParams(id: attachment.id).toJson(),
      parse: GetAttachmentResult.fromJson,
      failureMessage: 'Could not retrieve the attachment.',
    );
    return await _decodeDownload(result.dataBase64, attachment.sizeBytes);
  }

  @override
  Future<void> readInbox({required int throughId}) async {
    await _callTyped(
      method: rpcMethodReadInbox,
      params: ReadInboxParams(throughId: throughId).toJson(),
      parse: ReadInboxResult.fromJson,
    );
  }

  @override
  Future<void> ack({required String eventId}) async {
    final result = await _callTyped(
      method: rpcMethodAck,
      params: AckParams(eventId: eventId).toJson(),
      parse: AckResult.fromJson,
    );
    if (!result.ok) {
      throw const GatewayUnavailableRpcException(
        'Hermes did not accept the event acknowledgement',
      );
    }
  }

  @override
  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  }) {
    return _callTyped(
      method: rpcMethodCancelQueued,
      params: CancelQueuedParams(
        conversationId: conversationId,
        clientMessageId: clientMessageId,
      ).toJson(),
      parse: (json) => CancelQueuedResult.fromJson(json).cancelled,
    );
  }

  @override
  Future<StopReceipt> stop({required String conversationId}) {
    return _callTyped(
      method: rpcMethodStop,
      params: StopParams(conversationId: conversationId).toJson(),
      parse: (json) => stopReceiptFromWire(StopResult.fromJson(json)),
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
      method: rpcMethodRespond,
      params: respondParamsToWireJson(
        promptId: promptId,
        conversationId: conversationId,
        choice: choice,
        choices: choices,
        provider: provider,
        text: text,
        skip: skip,
        cancel: cancel,
      ),
      parse: (json) => respondReceiptFromWire(RespondResult.fromJson(json)),
    );
  }

  @override
  Future<SyncSnapshot> sync() {
    return _callTyped(
      method: rpcMethodSync,
      params: const <String, dynamic>{},
      parse: (json) {
        json.putIfAbsent('inbox', () => const <Object?>[]);
        return syncSnapshotFromWire(SyncResult.fromJson(json));
      },
    );
  }

  @override
  Future<List<RpcSlashCommand>> commands() {
    return _callTyped(
      method: rpcMethodCommands,
      params: const <String, dynamic>{},
      parse: (json) => commandsFromWire(CommandsResult.fromJson(json)),
    );
  }

  @override
  Future<RenameReceipt> rename({
    required String conversationId,
    required String title,
  }) {
    return _callTyped(
      method: rpcMethodRename,
      params: RenameParams(
        conversationId: conversationId,
        title: title,
      ).toJson(),
      parse: (json) => renameReceiptFromWire(RenameResult.fromJson(json)),
    );
  }

  @override
  Future<DeleteReceipt> delete({required String conversationId}) {
    return _callTyped(
      method: rpcMethodDelete,
      params: DeleteParams(conversationId: conversationId).toJson(),
      parse: (json) => deleteReceiptFromWire(DeleteResult.fromJson(json)),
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
      method: rpcMethodHistory,
      params: HistoryParams(
        conversationId: conversationId,
        afterId: afterId,
        beforeId: beforeId,
        limit: limit,
        fingerprint: fingerprint,
      ).toJson(),
      parse: (json) => historyPageFromWire(HistoryResult.fromJson(json)),
    );
  }

  @override
  Future<void> close() async {
    await _peer.close();
    await _ignoreShutdownErrors(_listenFuture);
    await _closeEvents();
  }

  Future<T> _callTyped<T>({
    required String method,
    required Map<String, dynamic> params,
    required T Function(Map<String, dynamic> json) parse,
    String? failureMessage,
  }) async {
    final result = await _sendMapRequest(method, params, failureMessage);
    try {
      return parse(result);
    } on Object catch (error) {
      throw RpcTransportException(
        failureMessage ?? 'invalid $method response payload: $error',
      );
    }
  }

  Future<Map<String, dynamic>> _sendMapRequest(
    String method,
    Map<String, dynamic> params,
    String? failureMessage,
  ) async {
    if (_peer.isClosed) {
      throw const RpcTransportException('RPC connection is closed');
    }
    final Object? rawResult;
    try {
      rawResult = await _peer.sendRequest(method, params);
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

    final normalized = tryAsStringKeyedMap(rawResult);
    if (normalized == null) {
      throw RpcTransportException('expected JSON object result for $method');
    }
    return normalized;
  }

  void _handleServerNotification(json_rpc_2.Parameters parameters) {
    if (_eventsController.isClosed) {
      return;
    }
    final event = tryParseServerEvent(
      method: parameters.method,
      rawParams: parameters.value,
    );
    if (event == null) {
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
    if (_pendingEvents.isEmpty || _eventsController.isClosed) {
      _pendingEvents.clear();
      return;
    }
    final buffered = List<RpcServerEvent>.of(_pendingEvents);
    _pendingEvents.clear();
    for (final event in buffered) {
      if (_eventsController.isClosed) {
        return;
      }
      _eventsController.add(event);
    }
  }

  Future<void> _closeEvents() async {
    _pendingEvents.clear();
    if (!_eventsController.isClosed) {
      await _eventsController.close();
    }
  }
}

Future<List<UploadWire>> _encodeUploads(List<OutgoingAttachment> files) =>
    Isolate.run(
      () => [
        for (final file in files)
          UploadWire(
            name: file.name,
            mimeType: file.mimeType,
            dataBase64: base64Encode(file.bytes),
          ),
      ],
    );

Future<Uint8List> _decodeDownload(String encoded, int expectedSize) =>
    Isolate.run(() {
      const invalid = InvalidRpcParamsException('Invalid attachment data.');
      if (encoded.length != ((expectedSize + 2) ~/ 3) * 4) throw invalid;
      try {
        final bytes = base64Decode(encoded);
        if (bytes.length != expectedSize) throw invalid;
        return bytes;
      } on FormatException {
        throw invalid;
      }
    });

final class JsonRpcClientFactory implements ApolloRpcClientFactory {
  const new();

  @override
  ApolloRpcClient create(NoiseEncryptedChannel channel) {
    return JsonRpcClientAdapter.overNoise(channel);
  }
}

Future<void> _ignoreShutdownErrors(Future<void> future) async {
  try {
    await future;
  } on Object {
    return;
  }
}
