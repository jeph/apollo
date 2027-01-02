import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:flutter/services.dart';

final class MacUserActivity(final EventChannel _channel)
    implements UserActivity {
  @override
  late final Stream<UserAction> actions = _channel
      .receiveBroadcastStream()
      .map(_decode)
      .handleError(
        (Object error) =>
            throw error is PlatformException &&
                    error.code == UserActivityFailure.notAllowed.name
                ? UserActivityFailure.notAllowed
                : UserActivityFailure.failed,
      );

  static UserAction _decode(Object? event) => switch (event) {
    {'input': final String input, 'seconds': final double seconds} => (
      input: UserInput.values.byName(input),
      at: Duration(
        microseconds: (seconds * Duration.microsecondsPerSecond).round(),
      ),
    ),
    _ => throw FormatException('Unexpected user action', event),
  };
}
