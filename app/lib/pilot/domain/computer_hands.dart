import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum MouseButton { left, right, middle }

@immutable
sealed class const ComputerKey();

/// The key that types [character] in the keyboard layout in use. Shift or Alt
/// come with it if the layout needs them.
final class const CharacterKey(final String character)
    extends ComputerKey
    with ValueEquality {
  @override
  List<Object?> get fields => [character];
}

enum SpecialKey implements ComputerKey {
  /// Option on a Mac.
  alt,
  control,

  /// Command on a Mac, and the Windows key on a PC.
  meta,
  shift,

  /// Only a Mac has it.
  function,
  backspace,
  delete,
  down,
  end,
  enter,
  escape,
  home,
  left,
  pageDown,
  pageUp,
  right,
  space,
  tab,
  up,
  f1,
  f2,
  f3,
  f4,
  f5,
  f6,
  f7,
  f8,
  f9,
  f10,
  f11,
  f12,
}

/// Something of the system that the user can have put on any shortcut.
enum SystemShortcut {
  /// Spotlight on a Mac, and the Start menu on a PC.
  search,

  /// Mission Control on a Mac, and Task View on a PC.
  allWindows,
  showDesktop,
  previousDesktop,
  nextDesktop,
}

enum HandsFailure implements Exception {
  /// The user has to allow it in the system's settings first.
  notAllowed,

  /// The system protects the keyboard, as it can for a password.
  protectedInput,

  /// The place or the app in front is off limits, as the locked screen is.
  blocked,

  /// This computer has no such key or shortcut, or the user has changed it.
  unsupported,
  failed,
}

/// Moves the mouse and presses keys as if the user did. What to do, in which
/// order and how fast is decided elsewhere.
///
/// Every command ends, also when the permission goes away meanwhile, and throws
/// a [HandsFailure] if it can't be carried out. They don't wait for each other,
/// so wait for one before the next. Only [releaseAll] may come at any time.
abstract interface class ComputerHands() {
  Future<bool> get areAllowed;

  /// Shows the system's own question, or nothing if the user has already said
  /// no. They answer in the system's settings, maybe much later.
  Future<void> askForPermission();

  /// Drags if a button is down.
  Future<void> moveTo(DisplayPlace place);

  /// Presses [button] where the pointer is, and keeps it down. The second click
  /// of a double click has a [clickCount] of 2.
  Future<void> pressButton(MouseButton button, {int clickCount = 1});

  /// Needs the same [clickCount] as [pressButton].
  Future<void> releaseButton(MouseButton button, {int clickCount = 1});

  /// Shows what is about so many logical pixels further [right] and [down] in
  /// whatever is under the pointer. Negative ones go the other way. The app
  /// there can decide to go further or less far.
  Future<void> scroll({double right = 0, double down = 0});

  /// Keeps [key] down. It counts for clicks and scrolling too.
  Future<void> pressKey(ComputerKey key);

  Future<void> releaseKey(ComputerKey key);

  Future<void> useShortcut(SystemShortcut shortcut);

  /// Writes [text] into the focused field, whatever the keyboard layout and the
  /// input method are. Keys that are down don't change it. Fails as soon as
  /// another app comes to the front, so that the rest doesn't land there.
  Future<void> type(String text);

  /// Lets go of every button and key that these hands hold. A command that is
  /// still running fails. Does nothing the second time.
  Future<void> releaseAll();
}
