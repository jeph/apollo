/// How the system under the assistant calls things, and what the user does
/// there. Every `help` is a sentence of its own.
typedef AssistantSystem = ({
  String name,

  /// What Apollo runs on, such as “device”.
  String device,

  /// The assistant gesture, such as holding a button or pressing a shortcut.
  /// The text goes on with what it does.
  String gesture,

  /// Whether the user has to choose Apollo in the system's settings before the
  /// gesture opens it.
  bool hasDefaultAssistant,

  /// What Pilot does with things on the screen, such as “taps” or “clicks”.
  String pointing,
  String microphoneHelp,

  /// Null where the bubble may always float over other apps.
  String? bubbleHelp,

  /// What lets Pilot use the device, or null where it needs no permission. No
  /// call ends with `DeviceControlOff` there.
  ({String name, String help})? deviceControl,

  /// Where the system remembers whether Apollo may see the screen, instead of
  /// asking for each Pilot call. `question` prepares the
  /// user for how it asks, and `help` stands where the user may not have
  /// answered yet.
  ({String question, String help})? screenAccess,
});
