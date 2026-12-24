import 'package:meta/meta.dart';

const int maxScreenElementsLength = 24000;

enum TapGesture { tap, doubleTap, longPress }

enum ScrollDirection { up, down, left, right }

enum PhoneKey { back, home, recents, enter, notifications, quickSettings }

/// Pixels in the picture that Hermes sees.
typedef PicturePoint = ({int x, int y});

@immutable
sealed class PhoneAction {
  const new();
}

final class OpenAppAction extends PhoneAction {
  const new(this.app);

  final String app;
}

final class OpenLinkAction extends PhoneAction {
  const new(this.link);

  final String link;
}

final class TapElementAction extends PhoneAction {
  const new(this.element, this.gesture);

  final int element;
  final TapGesture gesture;
}

final class TapPointAction extends PhoneAction {
  const new(this.point, this.gesture);

  final PicturePoint point;
  final TapGesture gesture;
}

final class TypeTextAction extends PhoneAction {
  const new(
    this.text, {
    required this.element,
    required this.replace,
    required this.submit,
  });

  final String text;

  /// Null for the field that has the focus.
  final int? element;
  final bool replace;
  final bool submit;
}

final class ScrollAction extends PhoneAction {
  const new(this.direction, {required this.element});

  final ScrollDirection direction;
  final int? element;
}

final class SwipeAction extends PhoneAction {
  const new({required this.from, required this.to, required this.hold});

  final PicturePoint from;
  final PicturePoint to;
  final bool hold;
}

final class PressKeyAction extends PhoneAction {
  const new(this.key);

  final PhoneKey key;
}

final class PerformElementAction extends PhoneAction {
  const new(this.element, this.name, {required this.value});

  final int element;
  final String name;
  final String? value;
}

typedef ScreenDescription = ({String? app, String elements});

typedef PhoneActionResult = ({String? app, String? target, String? elements});

enum PhoneControlError {
  closed,
  stopped,
  off,
  declined,
  expired,
  forbidden,
  stale,
  notFound,
  failed,
  interrupted,
}

@immutable
final class PhoneControlFailure implements Exception {
  const new(this.error, {this.detail, this.app, this.elements});

  final PhoneControlError error;
  final String? detail;
  final String? app;
  final String? elements;
}

/// `enabled` is whether the user turned on Apollo's accessibility service.
typedef PhoneControlState = ({bool supported, bool enabled});

typedef AllowedApp = ({String package, String label});

abstract interface class PhoneControlPlatform {
  /// Fires when the user turned the accessibility service on or off.
  Stream<void> get changes;

  Future<PhoneControlState> state();
  Future<void> openAccessibilitySettings();
  Future<void> openAppInfo();

  /// Throws a [PhoneControlFailure]. The [task] is the question the action is
  /// for, which some approvals last for.
  Future<PhoneActionResult> perform(
    PhoneAction action, {
    required String task,
    required bool confirmSensitive,
  });

  /// Null when there is nothing to read.
  Future<ScreenDescription?> describe({required String task});

  Future<void> end();
  Future<List<AllowedApp>> allowedApps();
  Future<void> forgetApp(String package);
}
