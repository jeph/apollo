import 'dart:async';

import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/data/computer_pilot.dart';
import 'package:apollo/pilot/data/pilot_line.dart';
import 'package:apollo/pilot/data/skydive_commands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:flutter/foundation.dart';

/// Lets Skydive work on the display with the pointer, for as long as a call
/// lasts.
final class DesktopPilotDevice({
  required final Displays _displays,
  required final ComputerStateSource _computer,
  required final ScreenShare _share,
  required final PilotParts _parts,
  required final UserActivity _activity,
  required final PilotLimits _limits,

  /// The sheet is still open at the start. Skydive would ask the user to close
  /// it if it saw that.
  required final Future<void> Function() _hideSheet,

  /// Sends the video track called `screen`.
  required final Future<PilotLine> Function(String screen, PictureSize picture)
  _openLine,

  /// Returns a new UUID each time.
  required final String Function() _newId,

  /// Never goes back, and may start anywhere.
  required final Duration Function() _now,
  required final Timer Function(Duration, void Function()) _startTimer,
}) implements PilotDevice {
  this {
    _share.ends.listen(_onShareEnded);
  }

  final _events = StreamController<PilotEvent>.broadcast(sync: true);
  final _pilot = ValueNotifier<ComputerPilot?>(null);
  PilotLine? _line;
  final _listening = <StreamSubscription<Object?>>[];

  /// Goes up with every call and with the end of it.
  int _turn = 0;
  Future<void> _closed = Future.value();

  @override
  Stream<PilotEvent> get events => _events.stream;

  /// Skydive's work in the call that is on.
  ValueListenable<ComputerPilot?> get pilot => _pilot;

  /// The system asks first, so there is no connection before Skydive may see
  /// the screen.
  @override
  Future<PilotOffer> open() async {
    final turn = ++_turn;
    await _closed;
    _expect(turn);
    try {
      if (!await _parts.hands.areAllowed) {
        await _parts.hands.askForPermission();
        throw PilotDeviceFailure.controlOff;
      }
      final pointer = await _displays.pointer();
      final display = (await _displays.layout()).find(pointer.display);
      final picture = pictureFor(await _share.sizeOf(display.id));
      await _hideSheet();
      _expect(turn);
      final screen = await _share.start(display.id, picture);
      _expect(turn);
      _events.add(const PilotShared());
      final line = await _openLine(screen, picture);
      if (turn != _turn) await line.close();
      _expect(turn);
      _follow(line, display, picture);
      final sdp = await line.offer();
      _endIfLeft(await _computer.state());
      _endIfChanged(display, await _displays.layout());
      _expect(turn);
      return (sdp: sdp, width: picture.width, height: picture.height);
    } on ScreenShareFailure catch (failure) {
      if (turn == _turn) _onShareEnded(failure);
      throw PilotDeviceFailure.unavailable;
    } on PilotDeviceFailure {
      rethrow;
    } on Exception {
      throw PilotDeviceFailure.unavailable;
    }
  }

  void _expect(int turn) {
    if (turn != _turn) throw PilotDeviceFailure.unavailable;
  }

  void _follow(PilotLine line, Display display, PictureSize picture) {
    _line = line;
    final pilot = _pilot.value = ComputerPilot(
      picture: picture,
      display: display,
      parts: _parts,
      listener: _Listener(line, _share, _events.add),
      now: _now,
      startTimer: _startTimer,
    );
    var hasStarted = false;
    _listening
      ..add(
        line.events.listen((event) {
          switch (event) {
            case PilotMessage(:final text):
              pilot.receive(text);
            case PilotConnected() when !hasStarted:
              hasStarted = true;
              _events.add(event);
              unawaited(pilot.start());
            case _:
              _events.add(event);
          }
        }),
      )
      ..add(line.clock.listen(pilot.clockShowed))
      ..add(
        line.microphoneLevel.listen((level) => _events.add(PilotLevel(level))),
      )
      ..add(_limits.freedom.listen(pilot.allow))
      ..add(
        _activity.actions.listen(
          (action) => pilot.userActed(action.input),
          // Nobody could take over any more.
          onError: (Object failure) => _events.add(
            failure == UserActivityFailure.notAllowed
                ? const PilotControlLost()
                : const PilotClosed(),
          ),
        ),
      )
      ..add(_computer.changes.listen(_endIfLeft))
      ..add(
        _displays.changes.listen((layout) => _endIfChanged(display, layout)),
      );
  }

  /// Skydive would click in the wrong place by its picture.
  void _endIfChanged(Display before, DisplayLayout layout) {
    final now = layout.find(before.id);
    if (now.id != before.id ||
        now.width != before.width ||
        now.height != before.height ||
        now.scale != before.scale) {
      _events.add(const PilotDisplayChanged());
    }
  }

  /// Nobody can see or stop Skydive then.
  void _endIfLeft(ComputerState computer) {
    if (computer.isLocked || computer.isScreenOff) {
      _events.add(const PilotStopped());
    }
  }

  void _onShareEnded(ScreenShareFailure failure) =>
      _events.add(switch (failure) {
        ScreenShareFailure.refused => const PilotRefused(),
        ScreenShareFailure.stopped => const PilotUnshared(),
        ScreenShareFailure.failed => const PilotClosed(),
      });

  @override
  Future<void> accept(String answer) async => await _open.accept(answer);

  @override
  Future<void> send(String message) async => await _open.send(message);

  @override
  Future<void> setMuted({required bool muted}) async {
    final line = _open;
    await line.setMicrophoneOn(isOn: !muted);
    if (muted) await line.send(audioClearMessage(eventId: _newId()));
  }

  PilotLine get _open => _line ?? (throw PilotDeviceFailure.unavailable);

  @override
  Future<void> close() {
    final closing = Future.wait([_closed, _close()]);
    _closed = closing.then((_) {}, onError: (_) {});
    return closing;
  }

  Future<void> _close() async {
    _turn++;
    final (line, pilot) = (_line, _pilot.value);
    _line = null;
    _pilot.value = null;
    for (final subscription in _listening) {
      unawaited(subscription.cancel());
    }
    _listening.clear();
    await Future.wait([?pilot?.close(), _stopSending(line)]);
  }

  Future<void> _stopSending(PilotLine? line) async {
    try {
      // Its encoder still reads the pictures.
      await line?.close();
    } finally {
      await _share.stop();
    }
  }
}

final class _Listener(
  final PilotLine _line,
  final ScreenShare _share,
  final void Function(PilotEvent event) _tell,
) implements ComputerPilotListener {
  // The line says by itself when it is lost.
  @override
  void send(String message) =>
      unawaited(_line.send(message).onError<PilotDeviceFailure>((_, _) {}));

  @override
  void sendPicture() =>
      unawaited(_share.sendSoon().onError<ScreenShareFailure>((_, _) {}));

  @override
  void tell(PilotEvent event) => _tell(event);
}
