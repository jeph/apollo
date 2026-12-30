import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:flutter/foundation.dart';

sealed class const PairingFlowState();

final class const PairingWelcome() extends PairingFlowState;

final class const PairingEntry({
  final String? inlineError,
  final bool isPairing = false,
  final bool canRetry = false,

  /// The code to go on with once the user allows the local network.
  final String? blockedCode,
  final PairingFlowState? returnState,
}) extends PairingFlowState;

final class const PairingExpired({final PairingFlowState? returnState})
    extends PairingFlowState;

final class const PairingSuccess(final PairedGateway gateway)
    extends PairingFlowState;

final class const PairingReady(final PairedGateway gateway)
    extends PairingFlowState;

final class const PairingRevoked(final PairedGateway gateway)
    extends PairingFlowState;

final class const PairingVersionMismatchState({
  required final ProtocolMismatch mismatch,
  final PairedGateway? pairedGateway,
  final PairingFlowState? returnState,
}) extends PairingFlowState;

final class PairingController({
  required final PairingService _service,
  PairingFlowState initialState = const PairingWelcome(),
}) extends ChangeNotifier {
  PairingFlowState _state = initialState;
  PairingReady? _checking;
  bool _isSubmitting = false;
  bool _requestedLocalNetwork = false;

  PairingFlowState get state => _state;

  PairingFlowState? get returnState => switch (_state) {
    PairingReady() || PairingRevoked() => _state,
    PairingEntry(:final returnState) ||
    PairingExpired(:final returnState) => returnState,
    PairingVersionMismatchState(:final returnState, :final pairedGateway) =>
      returnState ?? (pairedGateway == null ? null : _state),
    _ => null,
  };

  PairedGateway? get _returnGateway => switch (returnState) {
    PairingReady(:final gateway) || PairingRevoked(:final gateway) => gateway,
    PairingVersionMismatchState(:final pairedGateway) => pairedGateway,
    _ => null,
  };

  PairedGateway? get currentGateway => switch (_state) {
    PairingReady(:final gateway) ||
    PairingSuccess(:final gateway) ||
    PairingRevoked(:final gateway) => gateway,
    PairingVersionMismatchState(:final pairedGateway) => pairedGateway,
    PairingEntry() || PairingExpired() => _returnGateway,
    PairingWelcome() => null,
  };

  Future<void> load() async {
    final stored = await _service.loadPairedGateway();
    _setState(stored == null ? const PairingWelcome() : PairingReady(stored));
  }

  void startPairing() {
    _setState(PairingEntry(returnState: returnState));
  }

  void cancelPairing() {
    _setState(returnState ?? const PairingWelcome());
  }

  Future<PairedGateway?> submitPairingCode(String rawCode) async {
    if (_isSubmitting) {
      return null;
    }
    final previousState = returnState;
    final previousGateway = _returnGateway;

    _isSubmitting = true;
    _setState(PairingEntry(isPairing: true, returnState: previousState));
    try {
      final result = await _service.pairWithCode(rawCode);
      _setState(switch (result) {
        PairingSucceeded(:final gateway) => PairingSuccess(gateway),
        PairingCodeInvalid(:final message) => PairingEntry(
          inlineError: message,
          returnState: previousState,
        ),
        PairingCodeExpired() => PairingExpired(returnState: previousState),
        PairingVersionMismatch(:final mismatch) => PairingVersionMismatchState(
          mismatch: mismatch,
          pairedGateway: previousGateway,
          returnState: previousState,
        ),
        PairingLocalNetworkBlocked() => PairingEntry(
          inlineError:
              'Android keeps Apollo from reaching a relay on your own network. '
              'Allow “Nearby devices” under Permissions in Android’s settings.',
          blockedCode: rawCode,
          returnState: previousState,
        ),
        PairingConnectionFailed(:final message) => PairingEntry(
          inlineError: message,
          canRetry: true,
          returnState: previousState,
        ),
      });
      return result is PairingSucceeded ? result.gateway : null;
    } on CredentialStorageException {
      _setState(
        PairingEntry(
          inlineError:
              'Could not save credentials. Check access to secure '
              'storage and get a new pairing code.',
          returnState: previousState,
        ),
      );
      return null;
    } finally {
      _isSubmitting = false;
    }
  }

  Future<bool> openLocalNetworkSettings() =>
      _service.openLocalNetworkSettings();

  /// Does nothing until the next start of Apollo once the user refused.
  Future<void> requestLocalNetwork() async {
    final current = _state;
    if (current is! PairingReady || _requestedLocalNetwork) return;
    _requestedLocalNetwork = true;
    _requestedLocalNetwork = !await _service.requestLocalNetwork(
      current.gateway,
    );
  }

  void continueAfterPairing() {
    final current = _state;
    if (current is! PairingSuccess) {
      return;
    }
    _setState(PairingReady(current.gateway));
  }

  void markRevoked({required String deviceId}) {
    if (_state case PairingReady(:final gateway)
        when gateway.deviceId == deviceId) {
      _setState(PairingRevoked(gateway));
    }
  }

  void markVersionMismatch({
    required String deviceId,
    required ProtocolMismatch mismatch,
  }) {
    if (_state case PairingReady(:final gateway)
        when gateway.deviceId == deviceId) {
      _setState(
        PairingVersionMismatchState(mismatch: mismatch, pairedGateway: gateway),
      );
    }
  }

  void retryAfterMismatch() {
    if (_state case PairingVersionMismatchState(
      pairedGateway: final gateway?,
    )) {
      _setState(PairingReady(gateway));
    }
  }

  Future<void> recheckConnection() async {
    final current = _state;
    if (current is! PairingReady || current == _checking) return;

    final gateway = current.gateway;
    _checking = current;
    final GatewaySessionCheck check;
    try {
      check = await _service.verifyConnection(gateway);
    } finally {
      if (_checking == current) _checking = null;
    }
    if (_state != current) return;

    switch (check) {
      case GatewayConnected() || GatewayUnreachable():
        return;
      case GatewayRevoked():
        _setState(PairingRevoked(gateway));
      case GatewayVersionMismatch(:final mismatch):
        markVersionMismatch(deviceId: gateway.deviceId, mismatch: mismatch);
    }
  }

  Future<void> unpairAndReset() async {
    await _service.unpair();
    _setState(const PairingWelcome());
  }

  void _setState(PairingFlowState next) {
    _state = next;
    notifyListeners();
  }
}
