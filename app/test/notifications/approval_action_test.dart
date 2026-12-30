import 'dart:typed_data';

import 'package:apollo/notifications/domain/approval_action.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Answering an approval from its notification', () {
    const pairing = 'YdrCrJsz1LoQzrL_7dirNHTGB1cD-XzgWNePbzuaATY';
    const approve = (
      pairing: pairing,
      conversationId: 'abc',
      promptId: 'approval:7',
      decision: ApprovalDecision.once,
    );
    const deny = (
      pairing: pairing,
      conversationId: 'abc',
      promptId: 'approval:7',
      decision: ApprovalDecision.deny,
    );
    final pairedGateway = PairedGateway(
      relayUri: Uri.parse('wss://relay.example.com'),
      mailboxId: 'mailbox',
      pluginPublicKey: Uint8List(32),
      deviceId: 'phone',
      deviceSecret: Uint8List(32),
      previewKey: Uint8List(32),
      gatewayFingerprint: 'fingerprint',
    );
    late List<ApprovalAction> sent;
    late List<SystemNotice> posted;
    late List<String> closed;

    setUp(() {
      sent = [];
      posted = [];
      closed = [];
    });

    Future<void> press(
      ApprovalAction action, {
      bool locked = false,
      String? enabled = pairing,
      PairedGateway? gateway,
      ApprovalOutcome outcome = ApprovalOutcome.answered,
    }) => ApprovalActionHandler(
      sha256: CryptographySha256Digest(),
      enabledPairing: () async => enabled,
      gateway: () async => gateway ?? pairedGateway,
      isLocked: () => locked,
      respond: (_, action) async {
        sent.add(action);
        return outcome;
      },
      onClosed: (id) async => closed.add(id),
      post: (notice, _) async => posted.add(notice),
    ).handle(action);

    test('should send the chosen answer without another alert', () async {
      await press(approve);
      await press(deny);

      expect(sent, [approve, deny]);
      expect(posted, isEmpty);
    });

    test(
      'should refuse to approve on a locked device but still deny',
      () async {
        await press(approve, locked: true);

        expect(sent, isEmpty);
        expect(posted.single.title, 'Unlock to approve');

        await press(deny, locked: true);

        expect(sent, [deny]);
      },
    );

    for (final (outcome, title) in [
      (ApprovalOutcome.closed, 'Approval already closed'),
      (ApprovalOutcome.unconfirmed, "Couldn't confirm your answer"),
    ]) {
      test(
        'should replace the alert when an answer is ${outcome.name}',
        () async {
          await press(approve, outcome: outcome);

          final notice = posted.single;
          expect((notice.title, notice.destination), (title, 'abc'));
          expect(notice.approval, isNull);
        },
      );
    }

    test(
      'should count the approval as done only once Hermes says so',
      () async {
        await press(approve, locked: true);
        await press(approve, outcome: ApprovalOutcome.unconfirmed);
        expect(closed, isEmpty);

        await press(deny);
        await press(approve, outcome: ApprovalOutcome.closed);
        expect(closed, ['abc', 'abc']);
      },
    );

    test('should ignore buttons left over from another pairing', () async {
      final other = PairedGateway(
        relayUri: pairedGateway.relayUri,
        mailboxId: 'other',
        pluginPublicKey: pairedGateway.pluginPublicKey,
        deviceId: pairedGateway.deviceId,
        deviceSecret: pairedGateway.deviceSecret,
        previewKey: pairedGateway.previewKey,
        gatewayFingerprint: pairedGateway.gatewayFingerprint,
      );

      await press(approve, enabled: null);
      await press(approve, gateway: other);

      expect(sent, isEmpty);
      expect(posted, isEmpty);
    });
  });
}
