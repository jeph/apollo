import 'dart:async';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/pilot/data/ink_window.dart';
import 'package:apollo/pilot/data/ordered_hands.dart';
import 'package:apollo/pilot/data/pilot_rules.dart';
import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';

/// The computer that Skydive works on.
typedef PilotParts = ({
  ComputerHands hands,
  ComputerApps apps,
  ScreenReader reader,
  PilotScreen screen,
  InkWindow ink,
});

/// Where a session tells what happened.
abstract interface class ComputerPilotListener() {
  /// Has to reach Skydive.
  void send(String message);

  /// Skydive waits for a picture, even if nothing changes on the screen.
  void sendPicture();

  void tell(PilotEvent event);
}

/// One session of Skydive on a computer. Brings Pilot's rules together with the
/// real mouse, keyboard and screen. Close it in the end, which lets go of every
/// button and key.
final class ComputerPilot({
  required PictureSize picture,
  required Display display,
  required final PilotParts _parts,
  required final ComputerPilotListener _listener,

  /// Never goes back, and may start anywhere.
  required final Duration Function() _now,
  required final Timer Function(Duration, void Function()) _startTimer,
}) {
  Display _display = display;
  final _rules = PilotRules(_sizes(picture, display));
  final _inkChanges = _InkChanges();
  Map<String, ComputerApp> _apps = const {};
  Duration? _due;
  Timer? _timer;
  bool _isClosed = false;

  /// What came before the banner was there, and when. Null from then on.
  /// Without one, nobody could stop Skydive, so nothing of this ever happens.
  List<({Duration at, Map<String, Object?> event})>? _early = [];

  /// Skydive's ink. There is none any more after [close].
  late final ink = KotlinPlayer(drawing: _rules, shaders: DrawingShaders());

  Listenable get inkChanges => _inkChanges;

  /// In the display's own pixels. A logical one has [pixelRatio] of them.
  void drawInk(double pixelRatio) {
    if (_isClosed) return;
    ink.measure();
    _rules.drawInk(pixelRatio);
  }

  /// Skydive may begin, if the user can see what it does and stop it.
  Future<void> start() async {
    try {
      await _parts.ink.cover(_display);
    } on FloatingWindowFailure {
      return _tell(const PilotClosed());
    }
    if (_isClosed) return;
    final isShown = await _parts.screen.showBanner(
      _display.id,
      onStop: () => _tell(const PilotStopped()),
    );
    if (_isClosed) return;
    if (!isShown) return _tell(const PilotClosed());
    final early = _early!;
    _early = null;
    _take({'event': 'started'}, early.firstOrNull?.at);
    for (final (:at, :event) in early) {
      _take(event, at);
    }
  }

  void receive(String message) =>
      _take({'event': 'received', 'message': message});

  /// The clock that dates the pictures for Skydive has just shown [time].
  void clockShowed(Duration time) =>
      _take({'event': 'clockShowed', 'time': time.inMilliseconds});

  /// The user did something, and not in Apollo's own floating windows.
  void userActed(UserInput input) =>
      _take({'event': 'userActed', 'input': input.name});

  void allow(PilotFreedom freedom) =>
      _take({'event': 'freedom', 'freedom': freedom.name});

  /// Does nothing if only the system's bars have changed.
  void displayChanged(Display display) {
    final before = _display;
    _display = display;
    if (display.width == before.width && display.height == before.height) {
      return;
    }
    _take({
      'event': 'display',
      'width': display.width.round(),
      'height': display.height.round(),
    });
    unawaited(_follow(display));
  }

  Future<void> _follow(Display display) async {
    if (_isClosed) return;
    try {
      await _parts.ink.cover(display);
    } on FloatingWindowFailure {
      _tell(const PilotClosed());
    }
  }

  void _tell(PilotEvent event) {
    if (!_isClosed) _listener.tell(event);
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    final releasing = _parts.hands.releaseAll();
    _timer?.cancel();
    ink.dispose();
    _rules.close();
    _inkChanges.dispose();
    await Future.wait([releasing, _parts.ink.close(), _parts.screen.close()]);
  }

  void _take([Map<String, Object?>? event, Duration? at]) {
    if (_isClosed) return;
    if (_early case final early?) {
      if (event != null) early.add((at: _now(), event: event));
      return;
    }
    _due = _rules.advance(at ?? _now(), event: event);
    // A step can end in another event, or close this.
    while (!_isClosed) {
      final step = _rules.takeStep();
      if (step == null) break;
      _carryOut(step);
    }
    _timer?.cancel();
    if (_isClosed) return;
    if (_due case final due?) {
      final wait = due - _now();
      _timer = _startTimer(wait.isNegative ? .zero : wait, _take);
    }
  }

  void _carryOut(Map<String, Object?> step) {
    switch (step) {
      case {'do': 'send', 'message': final String message}:
        _listener.send(message);
      case {'do': 'sendPicture'}:
        _listener.sendPicture();
      case {'do': 'acted'}:
        _listener.tell(const PilotActed());
      case {'do': 'wrote', 'text': final String text}:
        _listener.tell(PilotSaid(text));
      case {'do': 'passOn', 'message': final String message}:
        _listener.tell(PilotMessage(message));
      case {'do': 'hungUp'}:
        _listener.tell(const PilotStopped());
      case {'do': 'redrawInk'}:
        _inkChanges.tell();
      case {'do': 'castMagic'}:
        _parts.screen.castMagic();
      case {'step': final int number}:
        unawaited(_answer(number, step));
      case {'do': 'sayOnQuestion', 'text': final String text}:
        _parts.screen.sayOnQuestion(text);
      case {'do': 'cancelConfirm'}:
        unawaited(_parts.screen.cancelConfirm());
      default:
        unawaited(_hands.carryOut(step));
    }
  }

  Future<void> _answer(int number, Map<String, Object?> step) async {
    final answer = await _resultOf(step);
    _take({'event': 'answered', 'step': number, 'answer': answer});
  }

  Future<Object?> _resultOf(Map<String, Object?> step) => switch (step) {
    {
      'do': 'showQuestion',
      'title': final String title,
      'isAtTop': final bool isAtTop,
    } =>
      _showQuestion((title: title, isAtTop: isAtTop)),
    {'do': 'awaitAnswer'} => _parts.screen.awaitAnswer(),
    {'do': 'removeQuestion'} => _parts.screen.cancelConfirm().then((_) => null),
    {'do': 'listApps'} => _listApps(),
    {'do': 'openApp', 'app': final String id} => _open(
      () => _parts.apps.open(_apps[id]!),
    ),
    {'do': 'openLink', 'link': final String link} => _open(
      () => _parts.apps.openLink(link),
    ),
    {'do': 'readScreen'} => _readScreen(),
    _ => _hands.carryOut(step),
  };

  Future<int> _showQuestion(PilotQuestion question) async =>
      (await _parts.screen.showQuestion(question)).index;

  OrderedHands get _hands => OrderedHands(_parts.hands, _display.id);

  Future<Object?> _listApps() async {
    try {
      final apps = await _parts.apps.installed();
      _apps = {for (final app in apps) app.id: app};
      return [
        for (final app in apps)
          {'id': app.id, 'names': app.names, 'isApollo': app.isApollo},
      ];
    } on AppsFailure {
      return null;
    }
  }

  Future<String?> _open(Future<void> Function() open) async {
    try {
      await open();
      return null;
    } on AppsFailure catch (failure) {
      return failure.name;
    }
  }

  Future<Object> _readScreen() async {
    try {
      final (:frontApp, :lines) = await _parts.reader.read(_display.id);
      return {
        'frontApp': frontApp,
        'lines': [for (final line in lines) line.text],
      };
    } on ScreenReaderFailure catch (failure) {
      return failure.name;
    }
  }
}

PilotSizes _sizes(PictureSize picture, Display display) => (
  pictureWidth: picture.width,
  pictureHeight: picture.height,
  width: display.width.round(),
  height: display.height.round(),
);

final class _InkChanges() extends ChangeNotifier {
  void tell() => notifyListeners();
}
