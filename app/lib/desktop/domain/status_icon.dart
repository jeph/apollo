import 'package:apollo/live/domain/call_kind.dart';

enum StatusIconChoice { hangUp, openAssistant, openApp, quit }

/// Apollo's icon among those of the system, as in a Mac's menu bar or the
/// notification area of Windows, with a menu.
abstract interface class StatusIcon() {
  Stream<StatusIconChoice> get choices;

  /// With a [call], the icon says that it is on, and the menu can end it. Also
  /// changes an icon that is there already.
  Future<void> show({required CallKind? call});

  Future<void> hide();
}
