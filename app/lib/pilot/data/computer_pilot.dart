import 'dart:async';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/data/ordered_hands.dart';
import 'package:apollo/pilot/data/pilot_rules.dart';
import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/foundation.dart';

/// The computer that Skydive works on.
typedef PilotParts = ({
  ComputerHands hands,
  ComputerApps apps,
  ScreenReader reader,
  PilotScreen screen,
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
  String _display = display.id;
  final _rules = PilotRules(_sizes(picture, display));
  final _inkChanges = _InkChanges();
  Map<String, ComputerApp> _apps = const {};
  Duration? _due;
  Timer? _timer;
  bool _isClosed = false;

  /// Skydive's ink. It can't be shown any more after [close].
  late final ink = KotlinPlayer(drawing: _rules, shaders: DrawingShaders());

  Listenable get inkChanges => _inkChanges;

  /// In the display's own pixels. A logical one has [pixelRatio] of them.
  void drawInk(double pixelRatio) {
    ink.measure();
    _rules.drawInk(pixelRatio);
  }

  /// Skydive may begin.
  void start() => _take({'event': 'started'});

  void receive(String message) =>
      _take({'event': 'received', 'message': message});

  /// The clock that dates the pictures for Skydive has just shown [time].
  void clockShowed(Duration time) =>
      _take({'event': 'clockShowed', 'time': time.inMilliseconds});

  void userActed() => _take({'event': 'userActed'});

  void allow(PilotFreedom freedom) =>
      _take({'event': 'freedom', 'freedom': freedom.name});

  void displayChanged(Display display) {
    _display = display.id;
    _take({
      'event': 'display',
      'width': display.width.round(),
      'height': display.height.round(),
    });
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _timer?.cancel();
    _parts.screen.cancelConfirm();
    ink.dispose();
    _rules.close();
    _inkChanges.dispose();
    await _parts.hands.releaseAll();
  }

  void _take([Map<String, Object?>? event]) {
    if (_isClosed) return;
    _due = _rules.advance(_now(), event: event);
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
      case {'do': 'cancelConfirm'}:
        _parts.screen.cancelConfirm();
      case {'step': final int number}:
        unawaited(_answer(number, step));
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
      'do': 'confirm',
      'what': final String what,
      'ms': final int ms,
      'x': final num x,
      'y': final num y,
    } =>
      _parts.screen.confirm((
        what: what,
        place: (display: _display, point: (x: x.toDouble(), y: y.toDouble())),
        time: Duration(milliseconds: ms),
      )),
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

  OrderedHands get _hands => OrderedHands(_parts.hands, _display);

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
      final (:frontApp, :lines) = await _parts.reader.read(_display);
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
