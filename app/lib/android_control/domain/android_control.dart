import 'package:meta/meta.dart';

enum TapGesture { tap, doubleTap, longPress }

enum ScrollDirection { up, down, left, right }

enum AndroidKey { back, home, recents, enter, notifications, quickSettings }

/// Pixels in the picture that Hermes sees.
typedef PicturePoint = ({int x, int y});

@immutable
sealed class const AndroidAction();

final class const OpenAppAction(final String app) extends AndroidAction;

final class const OpenLinkAction(final String link) extends AndroidAction;

final class const TapElementAction(final int element, final TapGesture gesture)
    extends AndroidAction;

final class const TapPointAction(
  final PicturePoint point,
  final TapGesture gesture,
) extends AndroidAction;

final class const TypeTextAction(
  final String text, {

  /// Null for the field that has the focus.
  required final int? element,
  required final bool replace,
  required final bool submit,
}) extends AndroidAction;

final class const ScrollAction(
  final ScrollDirection direction, {
  required final int? element,
}) extends AndroidAction;

final class const SwipeAction({
  required final PicturePoint from,
  required final PicturePoint to,
  required final bool hold,
}) extends AndroidAction;

/// Without an element or a point, it is in the middle of the screen.
final class const PinchAction({
  required final int? element,
  required final PicturePoint? point,
  required final int scalePercent,
  required final int rotation,
}) extends AndroidAction;

final class const PressKeyAction(final AndroidKey key) extends AndroidAction;

final class const PerformElementAction(
  final int element,
  final String name, {
  required final String? value,
}) extends AndroidAction;

typedef ScreenDescription = ({String? app, String elements});

typedef AndroidActionResult = ({String? app, String? target, String elements});

enum AndroidControlError {
  closed,
  stopped,
  off,
  expired,
  forbidden,
  stale,
  notFound,
  failed,
  interrupted,
}

@immutable
final class const AndroidControlFailure(
  final AndroidControlError error, {
  final String? detail,
  final String? app,
  final String? elements,
}) implements Exception;

/// `enabled` is whether the user turned on Apollo's accessibility service.
typedef AndroidControlState = ({bool enabled});

abstract interface class AndroidControlPlatform() {
  /// Fires when the user turned the accessibility service on or off.
  Stream<void> get changes;

  Future<AndroidControlState> state();
  Future<void> openAccessibilitySettings();
  Future<void> openAppInfo();

  /// Throws a [AndroidControlFailure]. The [task] is the question the action is
  /// for. Once the user taps Stop, nothing more is done for it.
  Future<AndroidActionResult> perform(
    AndroidAction action, {
    required String task,
  });

  /// Null when there is nothing to read.
  Future<ScreenDescription?> describe({required String task});

  Future<void> end();
}
