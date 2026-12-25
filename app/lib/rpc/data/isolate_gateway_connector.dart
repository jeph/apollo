import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class IsolateGatewayConnector implements GatewayConnector {
  const new(this._createConnector);

  final GatewayConnector Function() _createConnector;

  @override
  Future<GatewayChannel> connect({
    required RelayConnectionTarget target,
    required Uint8List psk,
    required Uint8List remoteStaticPublicKey,
    required int protocolVersion,
    SyncPosition? syncFrom,
  }) async {
    final channel = _IsolateGatewayChannel();
    await Isolate.spawn(
      _runConnection,
      (
        owner: Isolate.current,
        events: channel.events,
        createConnector: _createConnector,
        target: target,
        psk: psk,
        remoteStaticPublicKey: remoteStaticPublicKey,
        protocolVersion: protocolVersion,
        syncFrom: syncFrom,
      ),
      onExit: channel.events,
      debugName: 'gateway connection',
    );
    await channel.opened;
    return channel;
  }
}

typedef _ConnectionRequest = ({
  Isolate owner,
  SendPort events,
  GatewayConnector Function() createConnector,
  RelayConnectionTarget target,
  Uint8List psk,
  Uint8List remoteStaticPublicKey,
  int protocolVersion,
  SyncPosition? syncFrom,
});

sealed class _Command {
  const new();
}

final class _Send extends _Command {
  const new(this.message);

  final Object? message;
}

final class _CheckConnection extends _Command {
  const new(this.interval);

  final Duration interval;
}

final class _CheckConnectionNow extends _Command {
  const new(this.patience);

  final Duration patience;
}

final class _Close extends _Command {
  const new();
}

sealed class _Event {
  const new();
}

final class _Opened extends _Event {
  const new({
    required this.commands,
    required this.helloInfo,
    required this.handshakeHash,
  });

  final SendPort commands;
  final HelloInfo helloInfo;
  final Uint8List handshakeHash;
}

final class _Received extends _Event {
  const new(this.message);

  final Object? message;
}

final class _Failed extends _Event {
  const new(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

final class _Closed extends _Event {
  const new(this.remoteEnd);

  final RpcTransportException? remoteEnd;
}

final class _IsolateGatewayChannel implements GatewayChannel {
  new() {
    _events.listen((event) => _handle(event as _Event?));
  }

  final ReceivePort _events = ReceivePort();
  final Completer<void> _opened = Completer<void>();
  final StreamController<Object?> _inbound = StreamController(sync: true);
  final StreamController<Object?> _outbound = StreamController(sync: true);
  late final SendPort _commands;

  SendPort get events => _events.sendPort;

  Future<void> get opened => _opened.future;

  @override
  late final HelloInfo helloInfo;

  @override
  late final Uint8List handshakeHash;

  @override
  RpcTransportException? remoteEnd;

  @override
  Stream<Object?> get messages => _inbound.stream;

  @override
  StreamSink<Object?> get sink => _outbound.sink;

  @override
  void checkConnectionEvery(Duration interval) =>
      _commands.send(_CheckConnection(interval));

  @override
  void checkConnectionNow(Duration patience) =>
      _commands.send(_CheckConnectionNow(patience));

  void _handle(_Event? event) {
    switch (event) {
      case _Opened():
        _open(event);
      case _Received(:final message):
        _inbound.add(message);
      case _Failed(:final error, :final stackTrace):
        _fail(error, stackTrace);
      case _Closed():
        remoteEnd = event.remoteEnd;
        _close();
      case null:
        _fail(
          const RpcTransportException(
            'The gateway connection stopped',
            logDetail: 'its isolate stopped',
          ),
          StackTrace.empty,
        );
    }
  }

  void _open(_Opened event) {
    _commands = event.commands;
    helloInfo = event.helloInfo;
    handshakeHash = event.handshakeHash;
    _outbound.stream.listen(
      (message) => _commands.send(_Send(message)),
      onDone: () => _commands.send(const _Close()),
    );
    _opened.complete();
  }

  void _fail(Object error, StackTrace stackTrace) {
    if (_opened.isCompleted) {
      _inbound.addError(error, stackTrace);
    } else {
      _opened.completeError(error, stackTrace);
    }
    _close();
  }

  void _close() {
    _events.close();
    unawaited(_inbound.close());
  }
}

void _runConnection(_ConnectionRequest request) {
  final commands = ReceivePort();
  runZonedGuarded(() => unawaited(_relay(request, commands)), (
    error,
    stackTrace,
  ) {
    request.events.send(
      _Failed(
        RpcTransportException(
          'The gateway connection crashed: ${error.runtimeType}',
          logDetail: 'its isolate crashed with ${error.runtimeType}',
        ),
        stackTrace,
      ),
    );
    commands.sendPort.send(const _Close());
  });
}

Future<void> _relay(_ConnectionRequest request, ReceivePort commands) async {
  final owner = request.owner;
  final events = request.events;
  // Sends null when the owner ends. This isolate would outlive it otherwise.
  owner.addOnExitListener(commands.sendPort);
  void release() {
    owner.removeOnExitListener(commands.sendPort);
    commands.close();
  }

  final GatewayChannel channel;
  try {
    channel = await request.createConnector().connect(
      target: request.target,
      psk: request.psk,
      remoteStaticPublicKey: request.remoteStaticPublicKey,
      protocolVersion: request.protocolVersion,
      syncFrom: request.syncFrom,
    );
  } on Object catch (error, stackTrace) {
    release();
    events.send(_Failed(error, stackTrace));
    return;
  }

  events.send(
    _Opened(
      commands: commands.sendPort,
      helloInfo: channel.helloInfo,
      handshakeHash: channel.handshakeHash,
    ),
  );
  commands.listen((command) {
    switch (command as _Command?) {
      case _Send(:final message):
        channel.sink.add(message);
      case _CheckConnection(:final interval):
        channel.checkConnectionEvery(interval);
      case _CheckConnectionNow(:final patience):
        channel.checkConnectionNow(patience);
      case _Close() || null:
        unawaited(channel.sink.close());
    }
  });
  channel.messages.listen(
    (message) => events.send(_Received(message)),
    onError: (Object error, StackTrace stackTrace) =>
        events.send(_Failed(error, stackTrace)),
    onDone: () {
      release();
      events.send(_Closed(channel.remoteEnd));
    },
  );
}
