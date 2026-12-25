import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

abstract interface class ApolloRpcClient {
  void setAwaitingReply({required bool awaiting});

  void checkConnection();

  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  });

  Future<bool> shareScreen(String requestId, SharedScreen screen);

  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason);

  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result);

  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  );

  Future<PairCredentials> pair({required String deviceName});

  Future<bool> beginPush({required String fid, required String requestId});

  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  });

  Future<void> clearPush();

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
  });

  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  });

  Future<void> readInbox({required int throughId});

  Future<void> readConversation({
    required String conversationId,
    required int throughId,
  });

  Future<void> ack({required String eventId, bool isSeen = true});

  Future<bool> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
  });

  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  });

  Future<StopReceipt> stop({required String conversationId});

  Future<RespondReceipt> respond({
    required String promptId,
    required String conversationId,
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  });

  Future<SyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  });

  Future<List<RpcSlashCommand>> commands();

  Future<RenameReceipt> rename({
    required String conversationId,
    required String title,
  });

  Future<DeleteReceipt> delete({required String conversationId});

  Future<RpcHistoryPage> history({
    required String conversationId,
    int? afterId,
    int? beforeId,
    int? limit,
    String? fingerprint,
  });

  Future<MessageMatchPage> search(String query, {int? beforeId});

  Future<StartedLiveCall> startLive({
    required String conversationId,
    required String offerSdp,
    String? voice,
    String? language,
    String? timeZone,
    String? agentName,
  });

  /// Describes the picture, or answers [question] about it. Null when it has
  /// nothing to tell, or when the question isn't one for the picture. Text in
  /// it that gives orders to [agentName] is left out.
  Future<String?> lookAtScreen(
    Uint8List jpeg, {
    String? question,
    String? agentName,
  });

  Future<LiveStatus> liveStatus();

  /// Whether the user has heard all of [text], given what was [said] since.
  Future<bool> checkTelling(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  });

  Stream<RpcServerEvent> get events;

  Future<void> close();
}

abstract interface class ApolloRpcClientFactory {
  ApolloRpcClient create(GatewayChannel channel, {SyncPosition? syncFrom});
}

abstract interface class GatewayChannel {
  HelloInfo get helloInfo;

  Uint8List get handshakeHash;

  Stream<Object?> get messages;

  StreamSink<Object?> get sink;

  void checkConnectionEvery(Duration interval);

  void checkConnectionNow(Duration patience);

  /// Null while the connection lasts and when the app ended it. This isn't an
  /// error on [messages] because work that already succeeded would then fail.
  RpcTransportException? get remoteEnd;
}

abstract interface class GatewayConnector {
  Future<GatewayChannel> connect({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    required int protocolVersion,
    SyncPosition? syncFrom,
  });
}

abstract interface class WebSocketTransportConnector {
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  });
}
