import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:cryptography/cryptography.dart';

final class AsyncQueue<T> {
  final Queue<T> _items = Queue<T>();
  final Queue<Completer<T>> _waiters = Queue<Completer<T>>();

  void add(T item) {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(item);
      return;
    }
    _items.addLast(item);
  }

  Future<T> take() {
    if (_items.isNotEmpty) {
      return Future<T>.syncValue(_items.removeFirst());
    }
    final completer = Completer<T>();
    _waiters.addLast(completer);
    return completer.future;
  }
}

final class MemoryTransportChannel implements BinaryTransportChannel {
  new({required this._inbound, required this._outbound, this.closeCode});

  @override
  int? closeCode;

  final AsyncQueue<Uint8List?> _inbound;
  final AsyncQueue<Uint8List?> _outbound;
  final List<Uint8List> sentFrames = [];
  final List<Duration> checkIntervals = [];
  final List<Duration> urgentChecks = [];
  bool closed = false;

  @override
  Future<Uint8List?> receiveBytes() => _inbound.take();

  @override
  Future<void> sendBytes(Uint8List payload) async {
    sentFrames.add(payload);
    _outbound.add(payload);
  }

  @override
  void checkConnectionEvery(Duration interval) => checkIntervals.add(interval);

  @override
  void checkConnectionNow(Duration patience) => urgentChecks.add(patience);

  @override
  Future<void> close() async {
    if (!closed) {
      closed = true;
      _outbound.add(null);
    }
  }
}

(MemoryTransportChannel, MemoryTransportChannel) makeChannelPair() {
  final aToB = AsyncQueue<Uint8List?>();
  final bToA = AsyncQueue<Uint8List?>();
  return (
    MemoryTransportChannel(inbound: bToA, outbound: aToB),
    MemoryTransportChannel(inbound: aToB, outbound: bToA),
  );
}

Future<({Uint8List privateKey, Uint8List publicKey})>
generateX25519KeyPair() async {
  final keyPair = await X25519().newKeyPair();
  final privateKey = Uint8List.fromList(await keyPair.extractPrivateKeyBytes());
  final publicKey = Uint8List.fromList(
    (await keyPair.extractPublicKey()).bytes,
  );
  return (privateKey: privateKey, publicKey: publicKey);
}
