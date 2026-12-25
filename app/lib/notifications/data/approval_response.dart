import 'dart:async';
import 'dart:ui';

import 'package:apollo/assistant/data/shared_preferences_assistant_bubble.dart';
import 'package:apollo/config/data/developer_log_sink.dart';
import 'package:apollo/config/data/file_log.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/notifications/data/android_device_lock.dart';
import 'package:apollo/notifications/data/android_notifications.dart';
import 'package:apollo/notifications/data/push_consent.dart';
import 'package:apollo/notifications/domain/approval_action.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/pairing/data/secure_storage_credential_repository.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/rpc/data/isolate_gateway_connector.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/noise_gateway_connector.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

@pragma('vm:entry-point')
Future<void> receiveApprovalAction(NotificationResponse response) async {
  final action = approvalAction(response);
  if (action == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final preferences = SharedPreferencesAsync();
  final notifications = AndroidNotifications(
    FlutterLocalNotificationsPlugin(),
    preferences,
    onAction: receiveApprovalAction,
  );
  final log = FilteringAppLogger(
    minimumLevel: LogLevel.warning,
    sink: FanOutLogSink([const DeveloperLogSink(), openDeviceLog()]),
  );
  final handler = ApprovalActionHandler(
    sha256: CryptographySha256Digest(),
    enabledPairing: () async =>
        (await PushConsent(preferences).load()).enabledPairing,
    gateway: const SecureStorageCredentialRepository(
      storage: FlutterSecureStorage(),
    ).load,
    isLocked: androidDeviceLocked,
    respond: RpcApprovalResponse(
      connectionService: GatewayConnectionService(
        connector: const IsolateGatewayConnector(webSocketGatewayConnector),
        rpcClientFactory: JsonRpcClientFactory(log: log),
        log: log,
      ),
    ).respond,
    onClosed: SharedPreferencesAssistantBubble().markAnswered,
    post: notifications.show,
  );
  try {
    await notifications.initialize();
    await handler.handle(action);
  } on PlatformException {
    return;
  } on MessagingUnavailable {
    return;
  }
}

final class RpcApprovalResponse {
  const new({
    required this._connectionService,
    this._timeout = const Duration(seconds: 8),
  });

  final GatewayConnectionService _connectionService;
  final Duration _timeout;

  Future<ApprovalOutcome> respond(
    PairedGateway gateway,
    ApprovalAction action,
  ) async {
    try {
      await _send(gateway, action).timeout(_timeout);
      return ApprovalOutcome.answered;
    } on NotFoundRpcException {
      return ApprovalOutcome.closed;
    } on ConflictRpcException {
      return ApprovalOutcome.closed;
    } on ApolloRpcException {
      return ApprovalOutcome.unconfirmed;
    } on NoiseSessionException {
      return ApprovalOutcome.unconfirmed;
    } on TimeoutException {
      return ApprovalOutcome.unconfirmed;
    }
  }

  Future<void> _send(PairedGateway gateway, ApprovalAction action) async {
    final connected = await _connectionService.connectAndNegotiate(
      target: gateway.toConnectionTarget(),
      psk: gateway.deviceSecret,
      remoteStaticPublicKey: gateway.pluginPublicKey,
    );
    try {
      await connected.client.respond(
        promptId: action.promptId,
        conversationId: action.conversationId,
        choice: action.decision.name,
      );
    } finally {
      await connected.close();
    }
  }
}
