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

final class const ApprovalActionHandler({
  required final Sha256Digest _sha256,
  required final Future<String?> Function() _enabledPairing,
  required final Future<PairedGateway?> Function() _gateway,
  required final bool Function() _isLocked,
  required final Future<ApprovalOutcome> Function(PairedGateway, ApprovalAction)
  _respond,
  required final Future<void> Function(String conversationId) _onClosed,
  required final Future<void> Function(SystemNotice, String) _post,
}) {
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
    switch (await _respond(gateway, action)) {
      case ApprovalOutcome.answered:
        await _onClosed(action.conversationId);
      case ApprovalOutcome.closed:
        await _onClosed(action.conversationId);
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
    await _post(
      SystemNotice(
        destination: action.conversationId,
        id: await noticeId(_sha256, action.conversationId),
        title: title,
        body: body,
        waiting: waiting,
      ),
      action.pairing,
    );
  }
}
