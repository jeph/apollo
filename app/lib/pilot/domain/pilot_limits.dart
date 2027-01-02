/// What Skydive may do with what is in front.
enum PilotFreedom {
  use,

  /// Apollo itself, which only the user may use. Skydive may open other apps.
  leave,

  /// Apollo's sheet or the locked screen.
  nothing,
}
