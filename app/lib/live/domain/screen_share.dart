import 'dart:typed_data';

import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum ScreenShareRefusal {
  /// The user said no to Android's question, or closed it.
  declined,
  unavailable,
}

/// Android doesn't tell whether the user stopped it or closed the one shared
/// app. Both are [stopped]. A [screenshot] for the chat takes the screen away
/// from the call.
enum ScreenShareEnding { stopped, locked, screenshot }

/// Why there is nothing to see although the screen is shared: the app on it
/// doesn't let itself be captured, or the one shared app isn't in front.
enum ScreenObstacle { blocked, hidden }

@immutable
sealed class const ScreenShareEvent();

final class const ScreenShareStarted() extends ScreenShareEvent;

final class const ScreenShareRefused(final ScreenShareRefusal reason)
    extends ScreenShareEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}

/// The last [ScreenLook] is out of date. The next one follows once the screen
/// is still.
final class const ScreenChanged() extends ScreenShareEvent;

final class const ScreenShareEnded(final ScreenShareEnding ending)
    extends ScreenShareEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [ending];
}

/// What the screen shows, without Apollo's own bubble and cards.
sealed class const ScreenLook() extends ScreenShareEvent;

/// Upright, at most 720 pixels on the short side and 1600 on the long one.
final class const ScreenPicture(final Uint8List jpeg) extends ScreenLook;

final class const ScreenUnseen(final ScreenObstacle obstacle)
    extends ScreenLook
    with ValueEquality {
  @override
  List<Object?> get fields => [obstacle];
}

abstract interface class ScreenShare() {
  /// Asks for Android's permission when subscribed, and shares until the
  /// subscription is cancelled. A refusal or an ending closes the stream.
  Stream<ScreenShareEvent> share();

  /// What the screen shows right now, even if it is moving. Null once nothing
  /// is shared any more.
  Future<ScreenLook?> look();
}
