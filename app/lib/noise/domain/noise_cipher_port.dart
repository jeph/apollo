import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:meta/meta.dart';

@immutable
sealed class NoiseHandshakeConfig({
  required Uint8List psk,
  Uint8List? prologue,
}) {
  this {
    _requireKeyLength(this.psk, 'psk');
  }

  final Uint8List psk = Uint8List.fromList(psk);
  final Uint8List prologue = Uint8List.fromList(
    prologue ?? apolloNoisePrologue,
  );
}

final class NoiseInitiatorConfig({
  required super.psk,
  required Uint8List remoteStaticPublicKey,
  super.prologue,
}) extends NoiseHandshakeConfig {
  this {
    _requireKeyLength(this.remoteStaticPublicKey, 'remoteStaticPublicKey');
  }

  final Uint8List remoteStaticPublicKey = Uint8List.fromList(
    remoteStaticPublicKey,
  );
}

final class NoiseResponderConfig({
  required super.psk,
  required Uint8List localStaticPrivateKey,
  super.prologue,
}) extends NoiseHandshakeConfig {
  this {
    _requireKeyLength(this.localStaticPrivateKey, 'localStaticPrivateKey');
  }

  final Uint8List localStaticPrivateKey = Uint8List.fromList(
    localStaticPrivateKey,
  );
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

abstract interface class NoiseCipherState() {
  bool get handshakeFinished;

  Future<Uint8List> writeHandshakeMessage(Uint8List payload);

  Future<Uint8List> readHandshakeMessage(Uint8List message);

  Future<Uint8List> encrypt(Uint8List plaintext);

  Future<Uint8List> decrypt(Uint8List ciphertext);

  Uint8List handshakeHash();
}

abstract interface class NoiseCipherFactory() {
  Future<NoiseCipherState> create(NoiseHandshakeConfig config);
}
