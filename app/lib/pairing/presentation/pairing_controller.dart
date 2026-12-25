import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:flutter/foundation.dart';

sealed class PairingFlowState {
  const new();
}

final class PairingWelcome extends PairingFlowState {
  const new();
}

final class PairingEntry extends PairingFlowState {
  const new({
    this.inlineError,
    this.isPairing = false,
    this.canRetry = false,
    this.returnState,
  });

  final String? inlineError;
  final bool isPairing;
  final bool canRetry;
  final PairingFlowState? returnState;
}

final class PairingExpired extends PairingFlowState {
  const new({this.returnState});

  final PairingFlowState? returnState;
}

final class PairingSuccess extends PairingFlowState {
  const new(this.gateway);

  final PairedGateway gateway;
}

final class PairingReady extends PairingFlowState {
  const new(this.gateway);

  final PairedGateway gateway;
}

final class PairingRevoked extends PairingFlowState {
  const new(this.gateway);

  final PairedGateway gateway;
}

final class PairingVersionMismatchState extends PairingFlowState {
  const new({required this.mismatch, this.pairedGateway, this.returnState});

  final ProtocolMismatch mismatch;
  final PairedGateway? pairedGateway;
  final PairingFlowState? returnState;
}

final class PairingController extends ChangeNotifier {
  new({
    required this._service,
    PairingFlowState initialState = const PairingWelcome(),
  }) : _state = initialState;

  final PairingService _service;
  PairingFlowState _state;
  PairingReady? _checking;
  bool _isSubmitting = false;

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

  Future<PairedGateway?> submitPairingCode(
    String rawCode, {
    String? customDeviceName,
  }) async {
    if (_isSubmitting) {
      return null;
    }
    final previousState = returnState;
    final previousGateway = _returnGateway;

    _isSubmitting = true;
    _setState(PairingEntry(isPairing: true, returnState: previousState));
    try {
      final result = await _service.pairWithCode(
        rawCode,
        customDeviceName: customDeviceName,
      );
      switch (result) {
        case PairingSucceeded(:final gateway):
          _setState(PairingSuccess(gateway));
          return gateway;
        case PairingCodeInvalid(:final message):
          _setState(
            PairingEntry(inlineError: message, returnState: previousState),
          );
          return null;
        case PairingCodeExpired():
          _setState(PairingExpired(returnState: previousState));
          return null;
        case PairingVersionMismatch(:final mismatch):
          _setState(
            PairingVersionMismatchState(
              mismatch: mismatch,
              pairedGateway: previousGateway,
              returnState: previousState,
            ),
          );
          return null;
        case PairingConnectionFailed(:final message):
          _setState(
            PairingEntry(
              inlineError: message,
              canRetry: true,
              returnState: previousState,
            ),
          );
          return null;
      }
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
