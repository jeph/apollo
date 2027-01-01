import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/pilot/domain/pilot_platform.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

abstract interface class ApolloRpcClient() {
  void setAwaitingReply({required bool awaiting});

  void checkConnection();

  void setVisibility(VisibleChats visible);

  Future<void> shareScreen(String requestId, SharedScreen screen);

  Future<void> refuseScreen(String requestId, ScreenCaptureFailure reason);

  Future<void> reportAndroidAction(
    String requestId,
    AndroidActionResult result,
  );

  Future<void> reportAndroidFailure(
    String requestId,
    AndroidControlFailure failure,
  );

  Future<PairCredentials> pair({required String deviceName});

  Future<bool> beginPush({required String fid, required String requestId});

  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  });

  Future<void> clearPush();

  Future<SendReceipt> send(OutboxMessage message);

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

  Future<int?> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
    String? clientMessageId,
  });

  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  });

  Future<bool> stop({required String conversationId});

  Future<void> respond({
    required String promptId,
    required String conversationId,
    required ChatPromptResponse response,
  });

  Future<SyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  });

  Future<List<RpcSlashCommand>> commands();

  Future<String> rename({
    required String conversationId,
    required String title,
  });

  Future<void> delete({required String conversationId});

  Future<RpcHistoryPage> history({
    required String conversationId,
    required int limit,
    int? afterId,
    int? beforeId,
    String? fingerprint,
  });

  Future<MessageMatchPage> search(String query, {int? beforeId});

  Future<String> startLive({
    required String offerSdp,
    required String language,
    required String agentName,
    String? voice,
    String? timeZone,
    String? conversationId,
  });

  Future<String> startPilot({
    required String offerSdp,
    required PilotPlatform platform,
    required int width,
    required int height,
    required String language,
    required String agentName,
    String? timeZone,
    String? conversationId,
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

abstract interface class ApolloRpcClientFactory() {
  ApolloRpcClient create(GatewayChannel channel, {SyncPosition? syncFrom});
}

abstract interface class GatewayChannel() {
  Stream<Object?> get messages;

  StreamSink<Object?> get sink;

  void checkConnectionEvery(Duration interval);

  void checkConnectionNow(Duration patience);

  /// Null while the connection lasts and when the app ended it. This isn't an
  /// error on [messages] because work that already succeeded would then fail.
  RpcTransportException? get remoteEnd;
}

abstract interface class GatewayConnector() {
  Future<GatewayChannel> connect({
    required RelayConnectionTarget target,
    SyncPosition? syncFrom,
  });
}

abstract interface class WebSocketTransportConnector() {
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  });
}
