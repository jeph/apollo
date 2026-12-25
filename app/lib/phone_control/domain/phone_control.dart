import 'package:meta/meta.dart';

enum TapGesture { tap, doubleTap, longPress }

enum ScrollDirection { up, down, left, right }

enum PhoneKey { back, home, recents, enter, notifications, quickSettings }

/// Pixels in the picture that Hermes sees.
typedef PicturePoint = ({int x, int y});

@immutable
sealed class const PhoneAction();

final class const OpenAppAction(final String app) extends PhoneAction;

final class const OpenLinkAction(final String link) extends PhoneAction;

final class const TapElementAction(final int element, final TapGesture gesture)
    extends PhoneAction;

final class const TapPointAction(
  final PicturePoint point,
  final TapGesture gesture,
) extends PhoneAction;

final class const TypeTextAction(
  final String text, {

  /// Null for the field that has the focus.
  required final int? element,
  required final bool replace,
  required final bool submit,
}) extends PhoneAction;

final class const ScrollAction(
  final ScrollDirection direction, {
  required final int? element,
}) extends PhoneAction;

final class const SwipeAction({
  required final PicturePoint from,
  required final PicturePoint to,
  required final bool hold,
}) extends PhoneAction;

final class const PressKeyAction(final PhoneKey key) extends PhoneAction;

final class const PerformElementAction(
  final int element,
  final String name, {
  required final String? value,
}) extends PhoneAction;

typedef ScreenDescription = ({String? app, String elements});

typedef PhoneActionResult = ({String? app, String? target, String elements});

enum PhoneControlError {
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
final class const PhoneControlFailure(
  final PhoneControlError error, {
  final String? detail,
  final String? app,
  final String? elements,
}) implements Exception;

/// `enabled` is whether the user turned on Apollo's accessibility service.
typedef PhoneControlState = ({bool enabled});

abstract interface class PhoneControlPlatform() {
  /// Fires when the user turned the accessibility service on or off.
  Stream<void> get changes;

  Future<PhoneControlState> state();
  Future<void> openAccessibilitySettings();
  Future<void> openAppInfo();

  /// Throws a [PhoneControlFailure]. The [task] is the question the action is
  /// for. Once the user taps Stop, nothing more is done for it.
  Future<PhoneActionResult> perform(PhoneAction action, {required String task});

  /// Null when there is nothing to read.
  Future<ScreenDescription?> describe({required String task});

  Future<void> end();
}
