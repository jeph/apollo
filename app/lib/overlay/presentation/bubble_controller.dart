import 'dart:async';

import 'package:apollo/overlay/domain/bubble_platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

final class BubbleController extends ChangeNotifier
    with WidgetsBindingObserver {
  new(this._platform);

  final BubblePlatform _platform;
  final _selections = StreamController<String?>.broadcast();
  final _closures = StreamController<String>.broadcast();
  BubbleState _state = (enabled: false, expanded: false);
  BubbleFailure? _failure;
  ({BubbleUnread unread, Map<String, BubbleThread> threads, BubblePanel panel})?
  _lastRender;

  bool get enabled => _state.enabled;
  bool get expanded => _state.expanded;
  Stream<String?> get selections => _selections.stream;
  Stream<String> get closures => _closures.stream;
  String? get error => switch (_failure) {
    BubbleFailure.unavailable =>
      'Bubble settings are unavailable on this phone.',
    BubbleFailure.failed => 'Couldn’t update bubbles. Try again.',
    null => null,
  };

  Future<void> initialize() {
    WidgetsBinding.instance.addObserver(this);
    _platform.listen(
      onVisibility: (visible) =>
          _apply((enabled: visible || enabled, expanded: visible)),
      onDisabled: () => _apply((enabled: false, expanded: false)),
      onSelect: _selections.add,
      onClose: _closures.add,
    );
    return _sync(_platform.state());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_sync(_platform.state()));
  }

  Future<void> enable() => _sync(_platform.enable());
  Future<void> disable() => _sync(_platform.disable());
  Future<void> dismiss() => _sync(_platform.dismiss());

  Future<void> render({
    required Map<String, BubbleThread> threads,
    required String? selected,
    required String? collapseTarget,
    required BubbleUnread unread,
    required bool dark,
    required int scrim,
    required PanelBounds? bounds,
  }) async {
    if (!enabled) return;
    final panel = (
      selected: selected,
      collapseTarget: collapseTarget,
      dark: dark,
      scrim: scrim,
      bounds: expanded ? bounds : null,
    );
    final previous = _lastRender?.unread.chats;
    final chats = listEquals(previous, unread.chats)
        ? previous!
        : List<String>.unmodifiable(unread.chats);
    final frame = (
      unread: (
        inbox: unread.inbox,
        chats: chats,
        reading: unread.reading,
        synced: unread.synced,
      ),
      panel: panel,
      threads: _snapshot(threads),
    );
    if (_lastRender == frame) return;
    _lastRender = frame;
    await _sync(
      _platform.render(unread: unread, panel: panel, threads: frame.threads),
    );
  }

  Map<String, BubbleThread> _snapshot(Map<String, BubbleThread> threads) {
    final previous = _lastRender?.threads;
    if (previous == null || previous.length != threads.length) {
      return Map.of(threads);
    }
    final keys = previous.keys.iterator;
    for (final id in threads.keys) {
      if (!keys.moveNext() ||
          keys.current != id ||
          previous[id] != threads[id]) {
        return Map.of(threads);
      }
    }
    return previous;
  }

  Future<void> _sync(Future<BubbleState> request) async {
    try {
      _apply(await request);
    } on BubbleFailure catch (failure) {
      _lastRender = null;
      _apply(_state, failure: failure);
    }
  }

  void _apply(BubbleState state, {BubbleFailure? failure}) {
    if (_selections.isClosed || (_state == state && _failure == failure)) {
      return;
    }
    if (_state != state) _lastRender = null;
    _state = state;
    _failure = failure;
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _platform.stopListening();
    unawaited(_selections.close());
    unawaited(_closures.close());
    super.dispose();
  }
}
