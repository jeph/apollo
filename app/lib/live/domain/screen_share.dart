import 'dart:typed_data';

import 'package:meta/meta.dart';

enum ScreenShareRefusal {
  /// The user said no to Android's question, or closed it.
  declined,
  background,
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
sealed class ScreenShareEvent {
  const new();
}

final class ScreenShareStarted extends ScreenShareEvent {
  const new();
}

final class ScreenShareRefused extends ScreenShareEvent {
  const new(this.reason);

  final ScreenShareRefusal reason;

  @override
  bool operator ==(Object other) =>
      other is ScreenShareRefused && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

/// The last [ScreenLook] is out of date. The next one follows once the screen
/// is still.
final class ScreenChanged extends ScreenShareEvent {
  const new();
}

final class ScreenShareEnded extends ScreenShareEvent {
  const new(this.ending);

  final ScreenShareEnding ending;

  @override
  bool operator ==(Object other) =>
      other is ScreenShareEnded && ending == other.ending;

  @override
  int get hashCode => ending.hashCode;
}

/// What the screen shows, without Apollo's own bubble and cards.
sealed class ScreenLook extends ScreenShareEvent {
  const new();
}

/// Upright, at most 720 pixels on the short side and 1600 on the long one.
final class ScreenPicture extends ScreenLook {
  const new(this.jpeg);

  final Uint8List jpeg;
}

final class ScreenUnseen extends ScreenLook {
  const new(this.obstacle);

  final ScreenObstacle obstacle;

  @override
  bool operator ==(Object other) =>
      other is ScreenUnseen && obstacle == other.obstacle;

  @override
  int get hashCode => obstacle.hashCode;
}

abstract interface class ScreenShare {
  /// Asks for Android's permission when subscribed, and shares until the
  /// subscription is cancelled. A refusal or an ending closes the stream.
  Stream<ScreenShareEvent> share();

  /// What the screen shows right now, even if it is moving. Null once nothing
  /// is shared any more.
  Future<ScreenLook?> look();
}
