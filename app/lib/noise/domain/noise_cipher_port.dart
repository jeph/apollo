import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:meta/meta.dart';

enum NoiseRole { initiator, responder }

@immutable
final class NoiseHandshakeConfig {
  new({
    required this.role,
    required Uint8List psk,
    Uint8List? localStaticPrivateKey,
    Uint8List? remoteStaticPublicKey,
    Uint8List? prologue,
  }) : psk = Uint8List.fromList(psk),
       localStaticPrivateKey = localStaticPrivateKey == null
           ? null
           : Uint8List.fromList(localStaticPrivateKey),
       remoteStaticPublicKey = remoteStaticPublicKey == null
           ? null
           : Uint8List.fromList(remoteStaticPublicKey),
       prologue = Uint8List.fromList(prologue ?? apolloNoisePrologue) {
    _requireKeyLength(this.psk, 'psk');
    switch (role) {
      case NoiseRole.initiator:
        _validateInitiatorKeys();
      case NoiseRole.responder:
        _validateResponderKeys();
    }
  }

  final NoiseRole role;
  final Uint8List psk;
  final Uint8List? localStaticPrivateKey;
  final Uint8List? remoteStaticPublicKey;
  final Uint8List prologue;

  void _validateInitiatorKeys() {
    if (remoteStaticPublicKey == null) {
      throw ArgumentError(
        'initiator requires remoteStaticPublicKey for NKpsk0',
      );
    }
    _requireKeyLength(remoteStaticPublicKey!, 'remoteStaticPublicKey');
    if (localStaticPrivateKey != null) {
      throw ArgumentError(
        'initiator must not set localStaticPrivateKey for NKpsk0',
      );
    }
  }

  void _validateResponderKeys() {
    if (localStaticPrivateKey == null) {
      throw ArgumentError(
        'responder requires localStaticPrivateKey for NKpsk0',
      );
    }
    _requireKeyLength(localStaticPrivateKey!, 'localStaticPrivateKey');
    if (remoteStaticPublicKey != null) {
      throw ArgumentError(
        'responder must not set remoteStaticPublicKey for NKpsk0',
      );
    }
  }
}

void _requireKeyLength(Uint8List bytes, String fieldName) {
  if (bytes.length != noiseKeyByteLength) {
    throw ArgumentError.value(
      bytes.length,
      fieldName,
      'must be $noiseKeyByteLength bytes',
    );
  }
}

abstract interface class NoiseCipherState {
  bool get handshakeFinished;

  Future<Uint8List> writeHandshakeMessage([Uint8List? payload]);

  Future<Uint8List> readHandshakeMessage(Uint8List message);

  Future<Uint8List> encrypt(Uint8List plaintext);

  Future<Uint8List> decrypt(Uint8List ciphertext);

  Uint8List handshakeHash();
}

abstract interface class NoiseCipherFactory {
  Future<NoiseCipherState> create(NoiseHandshakeConfig config);
}
