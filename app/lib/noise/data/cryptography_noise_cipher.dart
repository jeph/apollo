import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:cryptography/cryptography.dart';

const _maxSafeNonce = 0x1fffffffffffff;

typedef EphemeralKeyPairGenerator = Future<SimpleKeyPair> Function();

final class CryptographyNoiseCipherFactory implements NoiseCipherFactory {
  new({
    this._generateEphemeralKeyPair,
    X25519? keyExchange,
    Chacha20? aeadCipher,
    Sha256? hashAlgorithm,
    Hmac? macAlgorithm,
  }) : _keyExchange = keyExchange ?? X25519(),
       _aeadCipher = aeadCipher ?? Chacha20.poly1305Aead(),
       _hashAlgorithm = hashAlgorithm ?? Sha256(),
       _macAlgorithm = macAlgorithm ?? Hmac.sha256();

  final X25519 _keyExchange;
  final Chacha20 _aeadCipher;
  final Sha256 _hashAlgorithm;
  final Hmac _macAlgorithm;
  final EphemeralKeyPairGenerator? _generateEphemeralKeyPair;

  @override
  Future<NoiseCipherState> create(NoiseHandshakeConfig config) async {
    final primitives = _CryptoPrimitives(
      keyExchange: _keyExchange,
      aeadCipher: _aeadCipher,
      hashAlgorithm: _hashAlgorithm,
      macAlgorithm: _macAlgorithm,
    );
    final symmetric = await _SymmetricState.initialize(
      noiseProtocolName,
      primitives,
    );
    await symmetric.mixHash(config.prologue);

    final keys = await _resolveStaticKeys(config, _keyExchange);
    await symmetric.mixHash(keys.preMessagePublicKeyBytes);

    return CryptographyNoiseCipherState._(
      role: config.role,
      psk: Uint8List.fromList(config.psk),
      symmetric: symmetric,
      primitives: primitives,
      localStaticKeyPair: keys.localStaticKeyPair,
      remoteStaticPublicKey: keys.remoteStaticPublicKey,
      generateEphemeralKeyPair:
          _generateEphemeralKeyPair ?? _keyExchange.newKeyPair,
    );
  }
}

Future<
  ({
    SimpleKeyPair? localStaticKeyPair,
    SimplePublicKey? remoteStaticPublicKey,
    Uint8List preMessagePublicKeyBytes,
  })
>
_resolveStaticKeys(NoiseHandshakeConfig config, X25519 keyExchange) async {
  if (config.role == NoiseRole.initiator) {
    final remoteBytes = Uint8List.fromList(config.remoteStaticPublicKey!);
    return (
      localStaticKeyPair: null,
      remoteStaticPublicKey: SimplePublicKey(
        remoteBytes,
        type: KeyPairType.x25519,
      ),
      preMessagePublicKeyBytes: remoteBytes,
    );
  }

  final localKeyPair = await keyExchange.newKeyPairFromSeed(
    config.localStaticPrivateKey!,
  );
  final localPublic = await localKeyPair.extractPublicKey();
  return (
    localStaticKeyPair: localKeyPair,
    remoteStaticPublicKey: null,
    preMessagePublicKeyBytes: Uint8List.fromList(localPublic.bytes),
  );
}

final class _CryptoPrimitives {
  const new({
    required this.keyExchange,
    required this.aeadCipher,
    required this.hashAlgorithm,
    required this.macAlgorithm,
  });

  final X25519 keyExchange;
  final Chacha20 aeadCipher;
  final Sha256 hashAlgorithm;
  final Hmac macAlgorithm;
}

final class CryptographyNoiseCipherState implements NoiseCipherState {
  new _({
    required this._role,
    required this._psk,
    required this._symmetric,
    required this._primitives,
    required this._localStaticKeyPair,
    required this._remoteStaticPublicKey,
    required this._generateEphemeralKeyPair,
  });

  final NoiseRole _role;
  final Uint8List _psk;
  final _SymmetricState _symmetric;
  final _CryptoPrimitives _primitives;
  final SimpleKeyPair? _localStaticKeyPair;
  final SimplePublicKey? _remoteStaticPublicKey;
  final EphemeralKeyPairGenerator _generateEphemeralKeyPair;

  SimpleKeyPair? _localEphemeralKeyPair;
  SimplePublicKey? _remoteEphemeralPublicKey;
  int _handshakeStep = 0;
  bool _handshakeFinished = false;
  Uint8List? _handshakeHash;
  _CipherState? _sendCipher;
  _CipherState? _receiveCipher;

  @override
  bool get handshakeFinished => _handshakeFinished;

  @override
  Uint8List handshakeHash() {
    _requireHandshakeFinished();
    return Uint8List.fromList(_handshakeHash!);
  }

  @override
  Future<Uint8List> writeHandshakeMessage([Uint8List? payload]) async {
    _requireHandshakeInProgress();
    final messagePayload = payload ?? Uint8List(0);
    if (messagePayload.length > noiseMaxPlaintextBytes) {
      throw MessageTooLargeException(
        'handshake payload size ${messagePayload.length} exceeds maximum '
        '$noiseMaxPlaintextBytes bytes',
      );
    }

    if (_role == NoiseRole.initiator) {
      return await _writeInitiatorMessage1(messagePayload);
    }
    return await _writeResponderMessage2(messagePayload);
  }

  @override
  Future<Uint8List> readHandshakeMessage(Uint8List message) async {
    _requireHandshakeInProgress();
    if (message.length > noiseMaxMessageBytes) {
      throw NoiseHandshakeFailedException(
        'handshake message size ${message.length} exceeds maximum '
        '$noiseMaxMessageBytes bytes',
      );
    }

    if (_role == NoiseRole.responder) {
      return await _readResponderMessage1(message);
    }
    return await _readInitiatorMessage2(message);
  }

  @override
  Future<Uint8List> encrypt(Uint8List plaintext) async {
    _requireHandshakeFinished();
    if (plaintext.length > noiseMaxPlaintextBytes) {
      throw MessageTooLargeException(
        'plaintext size ${plaintext.length} exceeds Noise transport limit '
        '$noiseMaxPlaintextBytes bytes',
      );
    }
    return await _sendCipher!.encryptWithAd(Uint8List(0), plaintext);
  }

  @override
  Future<Uint8List> decrypt(Uint8List ciphertext) async {
    _requireHandshakeFinished();
    if (ciphertext.length < noiseAeadTagBytes ||
        ciphertext.length > noiseMaxMessageBytes) {
      throw NoiseAuthenticationException(
        'invalid Noise ciphertext length: ${ciphertext.length}',
      );
    }
    return await _receiveCipher!.decryptWithAd(Uint8List(0), ciphertext);
  }

  Future<Uint8List> _writeInitiatorMessage1(Uint8List payload) async {
    if (_handshakeStep != 0) {
      throw const NoiseHandshakeFailedException(
        'initiator already wrote handshake message 1',
      );
    }

    await _symmetric.mixKeyAndHash(_psk);
    final ephemeral = await _generateAndMixLocalEphemeral();

    final sharedEs = await _dh(ephemeral.keyPair, _remoteStaticPublicKey!);
    await _symmetric.mixKey(sharedEs);

    final encryptedPayload = await _symmetric.encryptAndHash(payload);
    _handshakeStep = 1;
    return _concatBytes(ephemeral.publicKeyBytes, encryptedPayload);
  }

  Future<Uint8List> _readResponderMessage1(Uint8List message) async {
    if (_handshakeStep != 0) {
      throw const NoiseHandshakeFailedException(
        'responder already read handshake message 1',
      );
    }

    await _symmetric.mixKeyAndHash(_psk);
    final parsed = await _readAndMixRemoteEphemeral(message, messageNumber: 1);

    final sharedEs = await _dh(_localStaticKeyPair!, parsed.remoteEphemeral);
    await _symmetric.mixKey(sharedEs);

    final plaintext = await _decryptHandshakePayload(parsed.encryptedPayload);
    _handshakeStep = 1;
    return plaintext;
  }

  Future<Uint8List> _writeResponderMessage2(Uint8List payload) async {
    if (_handshakeStep != 1) {
      throw const NoiseHandshakeFailedException(
        'responder must read message 1 before writing message 2',
      );
    }

    final ephemeral = await _generateAndMixLocalEphemeral();
    final sharedEe = await _dh(ephemeral.keyPair, _remoteEphemeralPublicKey!);
    await _symmetric.mixKey(sharedEe);

    final encryptedPayload = await _symmetric.encryptAndHash(payload);
    await _finalizeHandshake();
    return _concatBytes(ephemeral.publicKeyBytes, encryptedPayload);
  }

  Future<Uint8List> _readInitiatorMessage2(Uint8List message) async {
    if (_handshakeStep != 1) {
      throw const NoiseHandshakeFailedException(
        'initiator must write message 1 before reading message 2',
      );
    }

    final parsed = await _readAndMixRemoteEphemeral(message, messageNumber: 2);
    final sharedEe = await _dh(_localEphemeralKeyPair!, parsed.remoteEphemeral);
    await _symmetric.mixKey(sharedEe);

    final plaintext = await _decryptHandshakePayload(parsed.encryptedPayload);
    await _finalizeHandshake();
    return plaintext;
  }

  Future<({SimpleKeyPair keyPair, Uint8List publicKeyBytes})>
  _generateAndMixLocalEphemeral() async {
    final ephemeral = await _generateEphemeralKeyPair();
    _localEphemeralKeyPair = ephemeral;
    final ephemeralPublicBytes = Uint8List.fromList(
      (await ephemeral.extractPublicKey()).bytes,
    );
    await _symmetric.mixHash(ephemeralPublicBytes);
    await _symmetric.mixKey(ephemeralPublicBytes);
    return (keyPair: ephemeral, publicKeyBytes: ephemeralPublicBytes);
  }

  Future<({SimplePublicKey remoteEphemeral, Uint8List encryptedPayload})>
  _readAndMixRemoteEphemeral(
    Uint8List message, {
    required int messageNumber,
  }) async {
    if (message.length < noiseKeyByteLength + noiseAeadTagBytes) {
      throw NoiseHandshakeFailedException(
        'handshake message $messageNumber too short: ${message.length} bytes',
      );
    }

    final remoteEphemeralBytes = Uint8List.sublistView(
      message,
      0,
      noiseKeyByteLength,
    );
    final remoteEphemeral = SimplePublicKey(
      remoteEphemeralBytes,
      type: KeyPairType.x25519,
    );
    _remoteEphemeralPublicKey = remoteEphemeral;
    await _symmetric.mixHash(remoteEphemeralBytes);
    await _symmetric.mixKey(remoteEphemeralBytes);

    final encryptedPayload = Uint8List.sublistView(message, noiseKeyByteLength);
    return (
      remoteEphemeral: remoteEphemeral,
      encryptedPayload: encryptedPayload,
    );
  }

  Future<Uint8List> _decryptHandshakePayload(Uint8List ciphertext) async {
    try {
      return await _symmetric.decryptAndHash(ciphertext);
    } on NoiseAuthenticationException catch (error) {
      throw NoiseHandshakeFailedException(error.message);
    }
  }

  Future<void> _finalizeHandshake() async {
    final (c1, c2) = await _symmetric.split();
    if (_role == NoiseRole.initiator) {
      _sendCipher = c1;
      _receiveCipher = c2;
    } else {
      _sendCipher = c2;
      _receiveCipher = c1;
    }
    _handshakeHash = _symmetric.copyHandshakeHash();
    _handshakeStep = 2;
    _handshakeFinished = true;
  }

  Future<Uint8List> _dh(
    SimpleKeyPair localKeyPair,
    SimplePublicKey remotePublicKey,
  ) async {
    final sharedSecret = await _primitives.keyExchange.sharedSecretKey(
      keyPair: localKeyPair,
      remotePublicKey: remotePublicKey,
    );
    return Uint8List.fromList(await sharedSecret.extractBytes());
  }

  void _requireHandshakeInProgress() {
    if (_handshakeFinished) {
      throw const NoiseStateException('Noise handshake already finished');
    }
  }

  void _requireHandshakeFinished() {
    if (!_handshakeFinished) {
      throw const NoiseStateException('Noise handshake is not finished');
    }
  }
}

final class _CipherState {
  new(this._aeadCipher);

  final Chacha20 _aeadCipher;
  SecretKey? _key;
  int _nonce = 0;

  void initializeKey(Uint8List? keyBytes) {
    _key = keyBytes == null ? null : SecretKey(Uint8List.fromList(keyBytes));
    _nonce = 0;
  }

  Future<Uint8List> encryptWithAd(Uint8List ad, Uint8List plaintext) async {
    final activeKey = _key;
    if (activeKey == null) {
      return Uint8List.fromList(plaintext);
    }
    _requireNonceAvailable();

    final secretBox = await _aeadCipher.encrypt(
      plaintext,
      secretKey: activeKey,
      nonce: _formatNonce(_nonce),
      aad: ad,
    );
    _nonce += 1;

    return _concatBytes(secretBox.cipherText, secretBox.mac.bytes);
  }

  Future<Uint8List> decryptWithAd(Uint8List ad, Uint8List ciphertext) async {
    final activeKey = _key;
    if (activeKey == null) {
      return Uint8List.fromList(ciphertext);
    }
    _requireNonceAvailable();
    if (ciphertext.length < noiseAeadTagBytes) {
      throw NoiseAuthenticationException(
        'ciphertext shorter than AEAD tag: ${ciphertext.length} bytes',
      );
    }

    final bodyLength = ciphertext.length - noiseAeadTagBytes;
    final secretBox = SecretBox(
      Uint8List.sublistView(ciphertext, 0, bodyLength),
      nonce: _formatNonce(_nonce),
      mac: Mac(Uint8List.sublistView(ciphertext, bodyLength)),
    );

    try {
      final plaintext = await _aeadCipher.decrypt(
        secretBox,
        secretKey: activeKey,
        aad: ad,
      );
      _nonce += 1;
      return Uint8List.fromList(plaintext);
    } on SecretBoxAuthenticationError {
      throw const NoiseAuthenticationException(
        'ChaCha20-Poly1305 authentication failed',
      );
    }
  }

  void _requireNonceAvailable() {
    if (_nonce >= _maxSafeNonce) {
      throw const NoiseStateException('Noise cipher nonce exhausted');
    }
  }
}

final class _SymmetricState {
  new _({
    required this._chainingKey,
    required this._handshakeHash,
    required this._primitives,
  }) : _cipherState = _CipherState(_primitives.aeadCipher);

  final _CryptoPrimitives _primitives;
  final _CipherState _cipherState;
  Uint8List _chainingKey;
  Uint8List _handshakeHash;

  static Future<_SymmetricState> initialize(
    String protocolName,
    _CryptoPrimitives primitives,
  ) async {
    final nameBytes = Uint8List.fromList(ascii.encode(protocolName));
    final Uint8List initialHash;
    if (nameBytes.length <= noiseHashByteLength) {
      initialHash = Uint8List(noiseHashByteLength)
        ..setRange(0, nameBytes.length, nameBytes);
    } else {
      final digest = await primitives.hashAlgorithm.hash(nameBytes);
      initialHash = Uint8List.fromList(digest.bytes);
    }
    return _SymmetricState._(
      chainingKey: Uint8List.fromList(initialHash),
      handshakeHash: initialHash,
      primitives: primitives,
    );
  }

  Uint8List copyHandshakeHash() => Uint8List.fromList(_handshakeHash);

  Future<void> mixKey(Uint8List inputKeyMaterial) async {
    final outputs = await _hkdf(
      _primitives.macAlgorithm,
      _chainingKey,
      inputKeyMaterial,
      2,
    );
    _chainingKey = outputs[0];
    _cipherState.initializeKey(outputs[1]);
  }

  Future<void> mixHash(Uint8List data) async {
    final combined = _concatBytes(_handshakeHash, data);
    final digest = await _primitives.hashAlgorithm.hash(combined);
    _handshakeHash = Uint8List.fromList(digest.bytes);
  }

  Future<void> mixKeyAndHash(Uint8List inputKeyMaterial) async {
    final outputs = await _hkdf(
      _primitives.macAlgorithm,
      _chainingKey,
      inputKeyMaterial,
      3,
    );
    _chainingKey = outputs[0];
    await mixHash(outputs[1]);
    _cipherState.initializeKey(outputs[2]);
  }

  Future<Uint8List> encryptAndHash(Uint8List plaintext) async {
    final ciphertext = await _cipherState.encryptWithAd(
      _handshakeHash,
      plaintext,
    );
    await mixHash(ciphertext);
    return ciphertext;
  }

  Future<Uint8List> decryptAndHash(Uint8List ciphertext) async {
    final plaintext = await _cipherState.decryptWithAd(
      _handshakeHash,
      ciphertext,
    );
    await mixHash(ciphertext);
    return plaintext;
  }

  Future<(_CipherState, _CipherState)> split() async {
    final outputs = await _hkdf(
      _primitives.macAlgorithm,
      _chainingKey,
      Uint8List(0),
      2,
    );
    final first = _CipherState(_primitives.aeadCipher)
      ..initializeKey(outputs[0]);
    final second = _CipherState(_primitives.aeadCipher)
      ..initializeKey(outputs[1]);
    return (first, second);
  }
}

Uint8List _concatBytes(List<int> first, List<int> second) {
  return Uint8List(first.length + second.length)
    ..setRange(0, first.length, first)
    ..setRange(first.length, first.length + second.length, second);
}

Uint8List _formatNonce(int nonce) {
  final bytes = Uint8List(12);
  ByteData.sublistView(bytes)
    ..setUint32(0, 0, Endian.little)
    ..setUint32(4, nonce & 0xffffffff, Endian.little)
    ..setUint32(8, (nonce >> 32) & 0xffffffff, Endian.little);
  return bytes;
}

Future<List<Uint8List>> _hkdf(
  Hmac hmac,
  Uint8List chainingKey,
  Uint8List inputKeyMaterial,
  int outputCount,
) async {
  final tempKeyMac = await hmac.calculateMac(
    inputKeyMaterial,
    secretKey: SecretKey(chainingKey),
  );
  final tempKey = SecretKey(tempKeyMac.bytes);

  final outputs = <Uint8List>[];
  var previous = Uint8List(0);
  for (var counter = 1; counter <= outputCount; counter++) {
    final input = _concatBytes(previous, [counter]);
    final mac = await hmac.calculateMac(input, secretKey: tempKey);
    previous = Uint8List.fromList(mac.bytes);
    outputs.add(previous);
  }
  return outputs;
}
