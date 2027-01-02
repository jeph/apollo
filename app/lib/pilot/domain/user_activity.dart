enum UserInput { pointer, button, scroll, key }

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
  /// does. Says nothing about which key it was. Watches while somebody listens,
  /// and ends with a [UserActivityFailure] if it can't.
  Stream<UserAction> get actions;
}
