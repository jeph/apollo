import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/noise/data/cryptography_noise_cipher.dart';
import 'package:apollo/noise/domain/noise_cipher_port.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hex_codec.dart';

const _pythonResponderScript = '''
import json
import sys
from apollo_plugin.credentials import crypto_adapter
from apollo_plugin.noise import domain, noiseprotocol_adapter

mode = sys.argv[1]
psk = bytes.fromhex(sys.argv[2])
kp = crypto_adapter.X25519KeyPairGenerator().generate()
print(json.dumps({"public_key": kp.public_key.hex()}), flush=True)

factory = noiseprotocol_adapter.NoiseProtocolCipherFactory()
cipher = factory.create(
    domain.NoiseHandshakeConfig(
        role=domain.NoiseRole.RESPONDER,
        psk=psk,
        local_static_private_key=kp.private_key,
    )
)
session = domain.NoiseSession(cipher)

line = sys.stdin.readline()
if not line:
    sys.exit(0)
hs1 = bytes.fromhex(line.strip())
try:
    hs1_payload = session.read_handshake_message(hs1)
except domain.NoiseHandshakeFailedError as exc:
    print(json.dumps({"handshake_error": str(exc)}), flush=True)
    sys.exit(0)

hs2 = session.write_handshake_message(b"python-responder:" + hs1_payload)
print(
    json.dumps({
        "hs2": hs2.hex(),
        "handshake_hash": session.handshake_hash().hex(),
    }),
    flush=True,
)

for raw_line in sys.stdin:
    stripped = raw_line.strip()
    if not stripped:
        continue
    frame = bytes.fromhex(stripped)
    try:
        assembled = session.decrypt_frame(frame)
    except domain.NoiseAuthenticationError as exc:
        print(json.dumps({"auth_error": str(exc)}), flush=True)
        continue
    if assembled is None:
        continue
    reply_payload = b"py-echo:" + assembled
    reply_frames = session.encrypt_message(reply_payload)
    if mode == "tamper_reply":
        corrupted = bytearray(reply_frames[0])
        corrupted[0] ^= 0x80
        reply_frames[0] = bytes(corrupted)
    print(
        json.dumps({"frames": [f.hex() for f in reply_frames]}),
        flush=True,
    )
''';

final class _PythonNoisePeer {
  new _({required this.process, required this.lines, required this.publicKey});

  final Process process;
  final StreamIterator<String> lines;
  final Uint8List publicKey;

  static Future<_PythonNoisePeer> start({
    required String mode,
    required Uint8List psk,
  }) async {
    final process = await Process.start('uv', [
      'run',
      '--project',
      '../plugin',
      'python',
      '-c',
      _pythonResponderScript,
      mode,
      bytesToHex(psk),
    ]);

    final lines = StreamIterator<String>(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    final hasReady = await lines.moveNext();
    if (!hasReady) {
      final stderrText = await process.stderr.transform(utf8.decoder).join();
      throw StateError('Python responder exited early: $stderrText');
    }

    final ready = jsonDecode(lines.current) as Map<String, Object?>;
    final publicKey = hexToBytes(ready['public_key']! as String);
    return _PythonNoisePeer._(
      process: process,
      lines: lines,
      publicKey: publicKey,
    );
  }

  Future<Map<String, Object?>> sendFramesAndReadReply(
    List<Uint8List> frames,
  ) async {
    for (final frame in frames) {
      process.stdin.writeln(bytesToHex(frame));
    }
    await process.stdin.flush();
    expect(await lines.moveNext(), isTrue);
    return jsonDecode(lines.current) as Map<String, Object?>;
  }

  Future<void> close() async {
    await process.stdin.close();
    await lines.cancel();
    await process.exitCode;
  }
}

Future<({NoiseSession session, Uint8List hs2Payload, Uint8List pythonHash})>
_completeHandshakeWithPeer(
  _PythonNoisePeer peer, {
  required Uint8List psk,
  Uint8List? initialPayload,
}) async {
  final factory = CryptographyNoiseCipherFactory();
  final session = NoiseSession(
    cipher: await factory.create(
      NoiseHandshakeConfig(
        role: NoiseRole.initiator,
        psk: psk,
        remoteStaticPublicKey: peer.publicKey,
      ),
    ),
  );
  final hs1 = await session.writeHandshakeMessage(initialPayload);
  final hsResponse = await peer.sendFramesAndReadReply([hs1]);
  final hs2 = hexToBytes(hsResponse['hs2']! as String);
  final pythonHash = hexToBytes(hsResponse['handshake_hash']! as String);
  final hs2Payload = await session.readHandshakeMessage(hs2);
  return (session: session, hs2Payload: hs2Payload, pythonHash: pythonHash);
}

Future<Uint8List> _roundTripPayload(
  NoiseSession session,
  _PythonNoisePeer peer,
  Uint8List payload,
) async {
  final outboundFrames = await session.encryptMessage(payload);
  for (final frame in outboundFrames) {
    expect(frame.length, lessThanOrEqualTo(noiseMaxMessageBytes));
  }
  final replyJson = await peer.sendFramesAndReadReply(outboundFrames);
  final replyHexFrames = (replyJson['frames']! as List<Object?>).cast<String>();

  Uint8List? assembled;
  for (final hexFrame in replyHexFrames) {
    assembled = await session.decryptFrame(hexToBytes(hexFrame));
  }
  return assembled!;
}

void main() {
  group('Cross-language Noise handshake (Dart app <-> Python plugin)', () {
    test(
      'should complete handshake with matching handshake hash and payloads',
      () async {
        final psk = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
        final peer = await _PythonNoisePeer.start(mode: 'echo', psk: psk);

        try {
          final result = await _completeHandshakeWithPeer(
            peer,
            psk: psk,
            initialPayload: Uint8List.fromList(utf8.encode('dart-app')),
          );

          expect(
            utf8.decode(result.hs2Payload),
            equals('python-responder:dart-app'),
          );
          expect(result.session.handshakeHash(), equals(result.pythonHash));
        } finally {
          await peer.close();
        }
      },
    );

    test(
      'should exchange empty and Unicode payloads with Python plugin',
      () async {
        final psk = Uint8List.fromList(List<int>.generate(32, (i) => i + 2));
        final peer = await _PythonNoisePeer.start(mode: 'echo', psk: psk);

        try {
          final result = await _completeHandshakeWithPeer(peer, psk: psk);
          final emptyReply = await _roundTripPayload(
            result.session,
            peer,
            Uint8List(0),
          );
          expect(
            emptyReply,
            equals(Uint8List.fromList(utf8.encode('py-echo:'))),
          );

          final unicodePayload = Uint8List.fromList(
            utf8.encode('Hello Apollo 🚀 日本語 café'),
          );
          final unicodeReply = await _roundTripPayload(
            result.session,
            peer,
            unicodePayload,
          );
          expect(
            unicodeReply,
            equals(
              Uint8List.fromList([
                ...utf8.encode('py-echo:'),
                ...unicodePayload,
              ]),
            ),
          );
        } finally {
          await peer.close();
        }
      },
    );

    test(
      'should exchange chunk-boundary and 250KB payloads with Python plugin',
      () async {
        final psk = Uint8List.fromList(List<int>.generate(32, (i) => i + 3));
        final peer = await _PythonNoisePeer.start(mode: 'echo', psk: psk);

        try {
          final result = await _completeHandshakeWithPeer(peer, psk: psk);
          for (final payload in [
            Uint8List.fromList(
              List<int>.generate(noiseMaxChunkPayloadBytes, (i) => i & 0xff),
            ),
            Uint8List.fromList(
              List<int>.generate(
                noiseMaxChunkPayloadBytes + 1,
                (i) => i & 0xff,
              ),
            ),
            Uint8List.fromList(
              List<int>.generate(250000, (i) => (i * 31) & 0xff),
            ),
          ]) {
            final reply = await _roundTripPayload(
              result.session,
              peer,
              payload,
            );
            expect(
              reply,
              equals(
                Uint8List.fromList([...utf8.encode('py-echo:'), ...payload]),
              ),
            );
          }
        } finally {
          await peer.close();
        }
      },
    );

    test(
      'should be refused by Python plugin when Dart uses the wrong PSK',
      () async {
        final serverPsk = Uint8List.fromList(List<int>.filled(32, 0xaa));
        final wrongClientPsk = Uint8List.fromList(List<int>.filled(32, 0xbb));
        final peer = await _PythonNoisePeer.start(mode: 'echo', psk: serverPsk);

        try {
          final factory = CryptographyNoiseCipherFactory();
          final session = NoiseSession(
            cipher: await factory.create(
              NoiseHandshakeConfig(
                role: NoiseRole.initiator,
                psk: wrongClientPsk,
                remoteStaticPublicKey: peer.publicKey,
              ),
            ),
          );

          final hs1 = await session.writeHandshakeMessage();
          final response = await peer.sendFramesAndReadReply([hs1]);
          expect(response['handshake_error'], isA<String>());
        } finally {
          await peer.close();
        }
      },
    );

    test(
      'should refuse a tampered reply ciphertext sent by Python plugin',
      () async {
        final psk = Uint8List.fromList(List<int>.filled(32, 0xcc));
        final peer = await _PythonNoisePeer.start(
          mode: 'tamper_reply',
          psk: psk,
        );

        try {
          final result = await _completeHandshakeWithPeer(peer, psk: psk);
          final frames = await result.session.encryptMessage(
            Uint8List.fromList(utf8.encode('check tamper')),
          );
          final replyJson = await peer.sendFramesAndReadReply(frames);
          final tamperedFrame = hexToBytes(
            (replyJson['frames']! as List<Object?>).cast<String>().first,
          );

          await expectLater(
            result.session.decryptFrame(tamperedFrame),
            throwsA(isA<NoiseAuthenticationException>()),
          );
        } finally {
          await peer.close();
        }
      },
    );
  });
}
