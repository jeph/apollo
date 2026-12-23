import 'dart:convert';
import 'dart:typed_data';

const noiseProtocolName = 'Noise_NKpsk0_25519_ChaChaPoly_SHA256';
final apolloNoisePrologue = Uint8List.fromList(utf8.encode('apollo-noise-v1'));

const noiseKeyByteLength = 32;
const noiseMaxMessageBytes = 65535;
const noiseAeadTagBytes = 16;
const int noiseMaxPlaintextBytes = noiseMaxMessageBytes - noiseAeadTagBytes;

const frameHeaderBytes = 1;
const frameFlagFinal = 0x00;
const frameFlagMore = 0x01;
const frameFlagFinalCompressed = 0x02;
const noiseMinCompressibleBytes = 512;
const int noiseMaxChunkPayloadBytes = noiseMaxPlaintextBytes - frameHeaderBytes;
const int defaultMaxMessageBytes = 16 * 1024 * 1024;
