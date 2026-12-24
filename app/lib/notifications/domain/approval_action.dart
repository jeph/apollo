import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';

enum ApprovalDecision { once, deny }

enum ApprovalOutcome { answered, closed, unconfirmed }

typedef ApprovalAction = ({
  String pairing,
  String conversationId,
  String promptId,
  ApprovalDecision decision,
});

final class ApprovalActionHandler {
  const new({
    required this._sha256,
    required this._enabledPairing,
    required this._gateway,
    required this._isLocked,
    required this._respond,
    required this._onClosed,
    required this._post,
  });

  final Sha256Digest _sha256;
  final Future<String?> Function() _enabledPairing;
  final Future<PairedGateway?> Function() _gateway;
  final bool Function() _isLocked;
  final Future<ApprovalOutcome> Function(PairedGateway, ApprovalAction)
  _respond;
  final Future<void> Function(String conversationId) _onClosed;
  final Future<void> Function(SystemNotice, String) _post;

  Future<void> handle(ApprovalAction action) async {
    if (action.pairing != await _enabledPairing()) return;
    if (action.decision == ApprovalDecision.once && _isLocked()) {
      return await _notify(
        action,
        title: 'Unlock to approve',
        body: 'Nothing was approved. Tap to answer in Apollo.',
        waiting: true,
      );
    }
    final gateway = await _gateway();
    if (gateway == null ||
        action.pairing !=
            await PushBinding(_sha256)
                .pairing(gateway.mailboxId, gateway.deviceId)) {
      return;
    }
    final outcome = await _respond(gateway, action);
    if (outcome != ApprovalOutcome.unconfirmed) {
      await _onClosed(action.conversationId);
    }
    switch (outcome) {
      case ApprovalOutcome.answered:
        return;
      case ApprovalOutcome.closed:
        await _notify(
          action,
          title: 'Approval already closed',
          body: 'It was answered elsewhere or timed out.',
          waiting: false,
        );
      case ApprovalOutcome.unconfirmed:
        await _notify(
          action,
          title: "Couldn't confirm your answer",
          body: 'Tap to check in Apollo whether Hermes is still waiting.',
          waiting: true,
        );
    }
  }

  Future<void> _notify(
    ApprovalAction action, {
    required String title,
    required String body,
    required bool waiting,
  }) async {
    final identity = await noticeIdentity(_sha256, action.conversationId);
    await _post(
      SystemNotice(
        destination: action.conversationId,
        id: identity.id,
        title: title,
        body: body,
        waiting: waiting,
      ),
      action.pairing,
    );
  }
}
