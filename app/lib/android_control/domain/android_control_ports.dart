import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/android_control/domain/android_control_preferences.dart';

/// What Hermes needs to operate the device itself, which it only can on
/// Android.
typedef AndroidControlPorts = ({
  AndroidControlPlatform platform,
  AndroidControlPreferencesRepository preferences,
});
