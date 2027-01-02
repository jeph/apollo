/// A button is down from [button] to [release]. Kotlin has the same ones.
enum UserInput { pointer, button, release, scroll, key }

/// The time counts from the start of the computer, by the clock that also dates
/// the pictures of the screen.
typedef UserAction = ({UserInput input, Duration at});

enum UserActivityFailure implements Exception {
  /// The user has to allow it in the system's settings first.
  notAllowed,
  failed,
}

abstract interface class UserActivity() {
  /// What the user does with the mouse and the keyboard, and never what Apollo
  /// does. Says nothing about which key it was. Leaves out clicks, scrolling
  /// and keys in Apollo's floating windows, where the user may be answering a
  /// question.
  ///
  /// Watches while somebody listens. Gives a [UserActivityFailure] when it
  /// can't, and goes on once it can.
  Stream<UserAction> get actions;
}
