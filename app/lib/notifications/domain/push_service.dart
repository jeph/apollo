import 'dart:async';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_installation.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';

final class PushService {
  new({
    required this._installation,
    required this._client,
    required this._chat,
    required this._unregister,
    required this._newRequestId,
    required this._now,
  });

  static const _challengeLifetime = Duration(seconds: 60);
  static const _cooldown = Duration(minutes: 20);
  static const _registrationRetry = Duration(seconds: 10);
  static const _cleanupRetry = Duration(minutes: 1);
  static const _clearTimeout = Duration(seconds: 5);

  final PushInstallation _installation;
  final ChatGatewayClient _client;
  final ChatService _chat;
  final Future<void> Function(PairedGateway) _unregister;
  final String Function() _newRequestId;
  final DateTime Function() _now;
  PushMessaging get _messaging => _installation.messaging;

  PairedGateway? _requesting;
  bool _disposed = false;
  PairedGateway? _approved;
  PairedGateway? _attached;
  StreamSubscription<String>? _registered;
  StreamSubscription<String>? _unregistered;
  StreamSubscription<PushChallenge>? _challenges;
  StreamSubscription<PushTap>? _opened;
  StreamSubscription<PushRead>? _remoteReads;
  StreamSubscription<Map<String, int>>? _reads;
  StreamSubscription<void>? _prompts;
  StreamSubscription<void>? _syncs;
  StreamSubscription<ChatGatewayConnectionState>? _connections;
  int _revision = 0;
  int _tap = 0;
  int _consentRevision = 0;
  bool _foreground = true;
  String? _fid;
  _Authorization? _pending;
  ({String fid, DateTime until})? _cooldownUntil;
  Timer? _retry;
  Timer? _cleanup;

  PushChannel? _channel(PairedGateway gateway) => _client.pushChannel(
    mailboxId: gateway.mailboxId,
    deviceId: gateway.deviceId,
  );

  Future<String> _pairing(PairedGateway gateway) =>
      _installation.binding.pairing(gateway.mailboxId, gateway.deviceId);

  Future<void> restore(PairedGateway? gateway) async {
    final consent = _installation.pairing;
    if (gateway != null &&
        consent != null &&
        consent == await _pairing(gateway)) {
      _approved = gateway;
    } else if (consent != null || _installation.needsRetirement) {
      await _retire(forget: true);
      return;
    }
    if (_installation.cleanupPending) await _retire(forget: _approved == null);
  }

  Future<bool> allow(PairedGateway gateway) async {
    final revision = ++_consentRevision;
    _requesting = gateway;
    try {
      if (!await _messaging.requestPermission()) return false;
      final pairing = await _pairing(gateway);
      if (revision != _consentRevision) return false;
      await _installation.allow(pairing);
      if (revision != _consentRevision) return false;
      _approved = gateway;
      return true;
    } on MessagingUnavailable {
      return false;
    } finally {
      if (revision == _consentRevision) _requesting = null;
    }
  }

  void attach(PairedGateway gateway, void Function(String) navigate) {
    if (_attached == gateway) return;
    if (_attached != null) detach();
    if (_approved != gateway) return;
    _attached = gateway;
    _reads = _chat.readPositions.listen((reads) {
      unawaited(_dismissRead(gateway, reads));
    });
    _remoteReads = _messaging.reads.listen((read) {
      if (read.pairing == _installation.enabledPairing) {
        unawaited(_dismissRead(gateway, {read.conversationId: read.throughId}));
      }
    });
    unawaited(_dismissCachedReads(gateway));
    _prompts = _chat.watchOpenPrompts().listen(
      (_) => unawaited(_dismissAnswered(gateway)),
    );
    _syncs = _chat.conversationSyncChanges.listen(
      (_) => unawaited(_dismissAnswered(gateway)),
    );
    unawaited(_dismissAnswered(gateway));
    _opened = _messaging.opened.listen((tap) {
      if (tap.pairing == _installation.enabledPairing) {
        unawaited(_open(gateway, tap, ++_tap, navigate));
      }
    });
    unawaited(_openInitial(gateway, _tap, navigate));
    _challenges = _messaging.challenges.listen(_challenge);
    _registered = _messaging.registered.listen((fid) {
      if (_fid != null && _fid != fid) unawaited(_rotated(fid));
    });
    _unregistered = _messaging.unregistered.listen((fid) {
      if (_fid == fid) unawaited(_lostRegistration(gateway, fid));
    });
    _connections = _client.connectionStates.distinct().listen((state) {
      if (state == ChatGatewayConnectionState.connected) {
        unawaited(refresh());
      } else {
        _invalidate();
      }
    });
    unawaited(refresh());
  }

  Future<void> _dismissCachedReads(PairedGateway gateway) async {
    if (_installation.enabledPairing == null) return;
    final (conversations, inboxRead) = await (
      _chat.watchConversations().first,
      _chat.inboxReadThrough(),
    ).wait;
    await _dismissRead(gateway, {
      inboxConversationId: ?inboxRead,
      for (final conversation in conversations)
        conversation.id: ?conversation.lastReadMessageId,
    });
  }

  Future<void> _dismissRead(
    PairedGateway gateway,
    Map<String, int> reads,
  ) async {
    final pairing = _installation.enabledPairing;
    if (pairing == null || _attached != gateway || reads.isEmpty) return;
    try {
      await _messaging.dismissRead(pairing, reads);
    } on MessagingUnavailable {
      return;
    }
  }

  Future<void> _dismissAnswered(PairedGateway gateway) async {
    final pairing = _installation.enabledPairing;
    if (pairing == null || _attached != gateway || !_chat.conversationsSynced) {
      return;
    }
    try {
      await _messaging.dismissAnswered(pairing, {
        for (final MapEntry(key: id, value: prompts)
            in _chat.openPrompts.entries)
          if (prompts.any((prompt) => prompt.kind.isHermesWaiting)) id,
      });
    } on MessagingUnavailable {
      return;
    }
  }

  Future<void> _openInitial(
    PairedGateway gateway,
    int tap,
    void Function(String) navigate,
  ) async {
    try {
      final initial = await _messaging.initialDestination();
      if (initial != null) await _open(gateway, initial, tap, navigate);
    } on MessagingUnavailable {
      return;
    }
  }

  Future<void> _open(
    PairedGateway gateway,
    PushTap tap,
    int sequence,
    void Function(String) navigate,
  ) async {
    try {
      if (await _messaging.isEnabled() &&
          sequence == _tap &&
          _attached == gateway &&
          tap.pairing == _installation.enabledPairing) {
        navigate(tap.destination);
      }
    } on MessagingUnavailable {
      return;
    }
  }

  void setForeground({required bool active}) {
    if (active == _foreground) return;
    _foreground = active;
    if (active) {
      if (_attached case final gateway?) {
        unawaited(_dismissCachedReads(gateway));
        unawaited(_dismissAnswered(gateway));
      }
      unawaited(refresh());
    } else {
      _invalidate();
    }
  }

  Future<void> _lostRegistration(PairedGateway gateway, String fid) async {
    _invalidate();
    final revision = _revision;
    try {
      final current = await _installation.matches(fid);
      if (revision != _revision) return;
      if (!current) {
        await refresh();
        return;
      }
      await _disabled(gateway);
      if (_attached == gateway) _schedule(_registrationRetry);
    } on MessagingUnavailable {
      if (revision == _revision) _schedule(_registrationRetry);
    }
  }

  Future<void> _rotated(String fid) async {
    final revision = _revision;
    try {
      if (!await _installation.matches(fid) || revision != _revision) return;
      _invalidate();
      await refresh();
    } on MessagingUnavailable {
      if (revision == _revision) _schedule(_registrationRetry);
    }
  }

  Future<void> refresh() async {
    if (!_foreground) return;
    final revision = ++_revision;
    final cleaning = _installation.cleanupPending ? _clean() : null;
    final gateway = _attached;
    if (gateway == null) {
      await cleaning;
      return;
    }
    try {
      final allowed = await _messaging.isEnabled();
      if (revision != _revision) return;
      if (!allowed) {
        await _disabled(gateway);
        return;
      }
      await cleaning;
      if (revision != _revision || _installation.cleanupPending) return;
      final channel = _channel(gateway);
      if (channel == null || _pending != null) return;
      final fid = await _installation.register(_installation.pairing!);
      if (revision != _revision ||
          fid == null ||
          channel != _channel(gateway)) {
        return;
      }
      _fid = fid;
      if (_cooldownUntil case final cooldown? when cooldown.fid == fid) {
        final remaining = cooldown.until.difference(_now());
        if (remaining > Duration.zero) {
          _schedule(remaining);
          return;
        }
      }
      final id = _newRequestId();
      final binding = await _installation.binding.request(gateway, fid, id);
      if (revision != _revision || channel != _channel(gateway)) return;
      _begin(gateway, channel, fid, id, binding);
    } on MessagingUnavailable {
      if (revision == _revision) _schedule(_registrationRetry);
    }
  }

  void _begin(
    PairedGateway gateway,
    PushChannel channel,
    String fid,
    String id,
    String binding,
  ) {
    _retry?.cancel();
    final now = _now();
    final request = _Authorization(
      gateway,
      channel,
      fid,
      id,
      binding,
      now.add(_challengeLifetime),
    );
    _pending = request;
    _cooldownUntil = (fid: fid, until: now.add(_cooldown));
    request.timeout = Timer(
      _challengeLifetime,
      () => _finish(request, authorized: false),
    );
    unawaited(_authorize(request));
  }

  bool _current(_Authorization request) =>
      _pending == request &&
      _attached == request.gateway &&
      _foreground &&
      _fid == request.fid &&
      _channel(request.gateway) == request.channel &&
      _now().isBefore(request.deadline);

  void _challenge(PushChallenge value) {
    final request = _pending;
    if (request == null ||
        !_current(request) ||
        request.id != value.requestId ||
        request.binding != value.binding ||
        !validPushNonce(value.challenge) ||
        request.challenge.isCompleted) {
      return;
    }
    request.challenge.complete(value.challenge);
  }

  Future<void> _authorize(_Authorization request) async {
    try {
      final authorized = await request.channel.beginPush(
        fid: request.fid,
        requestId: request.id,
      );
      if (!_current(request)) return;
      if (authorized) {
        _finish(request, authorized: true);
        return;
      }
      final challenge = await request.challenge.future;
      if (challenge == null || !_current(request)) return;
      final allowed = await _messaging.isEnabled();
      if (!_current(request)) return;
      if (!allowed) {
        await _disabled(request.gateway);
        return;
      }
      final matches = await _installation.matches(request.fid);
      if (!_current(request)) return;
      if (!matches) {
        _invalidate();
        await refresh();
        return;
      }
      await request.channel.confirmPush(
        fid: request.fid,
        requestId: request.id,
        challenge: challenge,
      );
      _finish(request, authorized: true);
    } on ChatUnauthorizedException {
      if (_current(request)) await _revoke(request.gateway);
    } on ChatException {
      _finish(request, authorized: false);
    } on MessagingUnavailable {
      _finish(request, authorized: false);
    }
  }

  void _finish(_Authorization request, {required bool authorized}) {
    if (_pending != request) return;
    _pending = null;
    request.cancel();
    if (authorized) {
      _cooldownUntil = null;
    } else {
      _schedule(_cooldownUntil!.until.difference(_now()));
    }
  }

  void _schedule(Duration delay) {
    _retry?.cancel();
    _retry = Timer(delay, () => unawaited(refresh()));
  }

  void _invalidate() {
    _revision++;
    _retry?.cancel();
    _pending?.cancel();
    _pending = null;
    _fid = null;
  }

  void detach() {
    _invalidate();
    _consentRevision++;
    _requesting = null;
    _tap++;
    _attached = null;
    unawaited(_opened?.cancel());
    unawaited(_reads?.cancel());
    unawaited(_prompts?.cancel());
    unawaited(_syncs?.cancel());
    unawaited(_remoteReads?.cancel());
    unawaited(_registered?.cancel());
    unawaited(_unregistered?.cancel());
    unawaited(_challenges?.cancel());
    unawaited(_connections?.cancel());
  }

  void dispose() {
    detach();
    _disposed = true;
    _cleanup?.cancel();
  }

  Future<void> _disabled(PairedGateway gateway) async {
    _invalidate();
    _tap++;
    if (_channel(gateway) case final channel?) {
      unawaited(_clearRemote(gateway, channel));
    }
    if (!_installation.cleanupPending && _installation.needsRetirement) {
      await _retire(forget: false);
    }
  }

  Future<void> forget(PairedGateway gateway) async {
    if (_requesting == gateway && _approved == null) {
      detach();
      if (_installation.pairing != null) await _retire(forget: true);
      return;
    }
    if (_approved != gateway) return;
    unawaited(_clearRemote(gateway, _channel(gateway)));
    await _revoke(gateway);
  }

  Future<void> _revoke(PairedGateway gateway) async {
    if (_approved != gateway) return;
    detach();
    _approved = null;
    _cooldownUntil = null;
    await _retire(forget: true);
  }

  Future<void> _clearRemote(PairedGateway gateway, PushChannel? channel) async {
    try {
      await (channel?.clearPush() ?? _unregister(gateway)).timeout(
        _clearTimeout,
      );
    } on TimeoutException {
      return;
    } on ChatException {
      return;
    }
  }

  Future<void> _retire({required bool forget}) async {
    try {
      await _installation.retire(forget: forget);
    } on MessagingUnavailable {
      _retryCleanup();
      return;
    }
    unawaited(_clean());
  }

  Future<void> _clean() async {
    _cleanup?.cancel();
    try {
      await _installation.cleanup();
      _cleanup?.cancel();
    } on MessagingUnavailable {
      _retryCleanup();
    }
  }

  void _retryCleanup() {
    if (_disposed) return;
    _cleanup?.cancel();
    _cleanup = Timer(_cleanupRetry, () => unawaited(refresh()));
  }
}

final class _Authorization {
  new(
    this.gateway,
    this.channel,
    this.fid,
    this.id,
    this.binding,
    this.deadline,
  );

  final PairedGateway gateway;
  final PushChannel channel;
  final String fid;
  final String id;
  final String binding;
  final DateTime deadline;
  final challenge = Completer<String?>();
  late final Timer timeout;

  void cancel() {
    timeout.cancel();
    if (!challenge.isCompleted) challenge.complete(null);
  }
}
