import 'dart:async';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/data/pilot_line.dart';
import 'package:apollo/pilot/data/skydive_commands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/screen_share.dart';

/// Shows Skydive the display with the pointer, for as long as a call lasts.
final class DesktopPilotDevice({
  required final Displays _displays,
  required final ScreenShare _share,

  /// Sends the video track called `screen`.
  required final Future<PilotLine> Function(String screen, PictureSize picture)
  _openLine,

  /// Returns a new UUID each time.
  required final String Function() _newId,
}) implements PilotDevice {
  this {
    _share.ends.listen(_onShareEnded);
  }

  final _events = StreamController<PilotEvent>.broadcast(sync: true);
  PilotLine? _line;
  final _listening = <StreamSubscription<Object?>>[];

  /// Goes up with every call and with the end of it.
  int _turn = 0;

  @override
  Stream<PilotEvent> get events => _events.stream;

  /// The system asks first, so there is no connection before Skydive may see
  /// the screen.
  @override
  Future<PilotOffer> open() async {
    final turn = ++_turn;
    try {
      final display = (await _displays.pointer()).display;
      final picture = pictureFor(await _share.sizeOf(display));
      _expect(turn);
      final screen = await _share.start(display, picture);
      _expect(turn);
      _events.add(const PilotShared());
      final line = await _openLine(screen, picture);
      if (turn != _turn) await line.close();
      _expect(turn);
      _follow(line);
      final sdp = await line.offer();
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

  void _follow(PilotLine line) {
    _line = line;
    _listening
      ..add(line.events.listen(_events.add))
      ..add(
        line.microphoneLevel.listen((level) => _events.add(PilotLevel(level))),
      );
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
  Future<void> close() async {
    _turn++;
    final line = _line;
    _line = null;
    for (final subscription in _listening) {
      unawaited(subscription.cancel());
    }
    _listening.clear();
    try {
      // Its encoder still reads the pictures.
      await line?.close();
    } finally {
      await _share.stop();
    }
  }
}
