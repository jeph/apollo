/// What Skydive may do with what is in front.
enum PilotFreedom {
  use,

  /// Apollo itself, which only the user may use. Skydive may open other apps.
  leave,

  /// The screen is locked, or one of Apollo's floating windows has the
  /// keyboard, as its sheet does.
  nothing,
}

abstract interface class PilotLimits() {
  /// What holds now, and each change after that.
  Stream<PilotFreedom> get freedom;
}
