import 'dart:async';

import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:flutter/foundation.dart';

enum GatewayConnectionStatus { connecting, connected, unreachable }

sealed class PairingFlowState {
  const new();
}

final class PairingWelcome extends PairingFlowState {
  const new();
}

final class PairingScanner extends PairingFlowState {
  const new({this.inlineError, this.isPairing = false, this.returnState});

  final String? inlineError;
  final bool isPairing;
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
  const new({
    required this.gateway,
    required this.connectionStatus,
    this.statusDetail,
  });

  final PairedGateway gateway;
  final GatewayConnectionStatus connectionStatus;
  final String? statusDetail;
}

final class PairingRevoked extends PairingFlowState {
  const new(this.gateway);

  final PairedGateway gateway;
}

final class PairingVersionMismatchState extends PairingFlowState {
  const new({required this.mismatch, this.pairedGateway});

  final ProtocolMismatch mismatch;
  final PairedGateway? pairedGateway;
}

final class PairingController extends ChangeNotifier {
  new({
    required this._service,
    PairingFlowState initialState = const PairingWelcome(),
  }) : _state = initialState;

  final PairingService _service;
  PairingFlowState _state;
  bool _isSubmitting = false;

  PairingFlowState get state => _state;

  PairingFlowState? get _returnState => switch (_state) {
    PairingReady() => _state,
    PairingRevoked() => _state,
    PairingScanner(:final returnState) => returnState,
    PairingExpired(:final returnState) => returnState,
    _ => null,
  };

  PairedGateway? get _returnGateway => switch (_returnState) {
    PairingReady(:final gateway) => gateway,
    PairingRevoked(:final gateway) => gateway,
    _ => null,
  };

  PairedGateway? get currentGateway => switch (_state) {
    PairingReady(:final gateway) => gateway,
    PairingSuccess(:final gateway) => gateway,
    PairingRevoked(:final gateway) => gateway,
    PairingVersionMismatchState(:final pairedGateway) => pairedGateway,
    PairingScanner() || PairingExpired() => _returnGateway,
    PairingWelcome() => null,
  };

  Future<void> load({bool verifyOnLoad = true}) async {
    final stored = await _service.loadPairedGateway();
    if (stored == null) {
      _setState(const PairingWelcome());
      return;
    }

    final initialStatus = verifyOnLoad
        ? GatewayConnectionStatus.connecting
        : GatewayConnectionStatus.connected;
    _setState(PairingReady(gateway: stored, connectionStatus: initialStatus));
    if (verifyOnLoad) {
      unawaited(recheckConnection());
    }
  }

  void openScanner() {
    _setState(PairingScanner(returnState: _returnState));
  }

  void cancelScanner() {
    final previous = _returnState;
    if (previous != null) {
      _setState(previous);
      return;
    }
    _setState(const PairingWelcome());
  }

  Future<PairedGateway?> submitPairingCode(
    String rawCode, {
    String? customDeviceName,
  }) async {
    if (_isSubmitting) {
      return null;
    }
    final previousState = _returnState;
    final previousGateway = _returnGateway;

    _isSubmitting = true;
    _setState(PairingScanner(isPairing: true, returnState: previousState));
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
            PairingScanner(inlineError: message, returnState: previousState),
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
            ),
          );
          return null;
        case PairingConnectionFailed(:final message):
          _setState(
            PairingScanner(inlineError: message, returnState: previousState),
          );
          return null;
      }
    } finally {
      _isSubmitting = false;
    }
  }

  void continueAfterPairing() {
    final current = _state;
    if (current is! PairingSuccess) {
      return;
    }
    _setState(
      PairingReady(
        gateway: current.gateway,
        connectionStatus: GatewayConnectionStatus.connected,
      ),
    );
  }

  Future<void> recheckConnection() async {
    final gateway = switch (_state) {
      PairingReady(:final gateway) => gateway,
      PairingVersionMismatchState(:final pairedGateway) => pairedGateway,
      _ => null,
    };
    if (gateway == null) {
      return;
    }

    _setState(
      PairingReady(
        gateway: gateway,
        connectionStatus: GatewayConnectionStatus.connecting,
      ),
    );
    final check = await _service.verifyConnection(gateway);
    if (_isDifferentGatewayActive(gateway)) {
      return;
    }

    switch (check) {
      case GatewayConnected():
        _setState(
          PairingReady(
            gateway: gateway,
            connectionStatus: GatewayConnectionStatus.connected,
          ),
        );
      case GatewayRevoked():
        _setState(PairingRevoked(gateway));
      case GatewayVersionMismatch(:final mismatch):
        _setState(
          PairingVersionMismatchState(
            mismatch: mismatch,
            pairedGateway: gateway,
          ),
        );
      case GatewayUnreachable(:final message):
        _setState(
          PairingReady(
            gateway: gateway,
            connectionStatus: GatewayConnectionStatus.unreachable,
            statusDetail: message,
          ),
        );
    }
  }

  Future<void> unpairAndReset() async {
    await _service.unpair();
    _setState(const PairingWelcome());
  }

  bool _isDifferentGatewayActive(PairedGateway expected) {
    return switch (_state) {
      PairingReady(:final gateway) => gateway.deviceId != expected.deviceId,
      PairingVersionMismatchState(:final pairedGateway) =>
        pairedGateway?.deviceId != expected.deviceId,
      _ => true,
    };
  }

  void _setState(PairingFlowState next) {
    _state = next;
    notifyListeners();
  }
}
