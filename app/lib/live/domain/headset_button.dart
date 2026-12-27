/// `worksLocked` lets anyone who has the headset talk to Hermes while the
/// phone is locked.
typedef HeadsetSettings = ({bool isOn, bool worksLocked});

const HeadsetSettings defaultHeadsetSettings = (
  isOn: false,
  worksLocked: false,
);

/// Nobody looks at the phone, so a forgotten call must not go on for long.
const headsetQuietTime = Duration(seconds: 30);

enum HeadsetEvent {
  /// Start a call, or [HeadsetButton.close] it with `hasFailed`.
  pressed,

  /// Pressed again, disconnected or taken by a phone call. The sound is gone.
  released,
}

enum HeadsetFailure implements Exception { failed }

/// The assistant button of a Bluetooth headset.
abstract interface class HeadsetButton {
  /// Also reports an earlier press that nobody listened to.
  Stream<HeadsetEvent> get events;

  /// Tells the user that the call hears them.
  Future<void> playListening();

  /// Gives the headset back and plays how the call ended. Does nothing after
  /// [HeadsetEvent.released].
  Future<void> close({required bool hasFailed});
}

abstract interface class HeadsetSetup {
  Future<HeadsetSettings> load();

  /// Asks for what Android needs first. It stays off when that is refused.
  Future<HeadsetSettings> turnOn();

  Future<HeadsetSettings> turnOff();

  Future<HeadsetSettings> setWorksLocked({required bool worksLocked});
}
