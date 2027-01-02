import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  BubbleLook look(
    LiveLook look, {
    bool isMuted = false,
    bool isOnHold = false,
    bool isHermesWorking = false,
  }) => (
    look: look,
    isMuted: isMuted,
    isOnHold: isOnHold,
    isHermesWorking: isHermesWorking,
  );

  for (final (live, description) in [
    (look(LiveLook.resting), 'Live'),
    (look(LiveLook.listening), 'Live, listening'),
    (look(LiveLook.resultNext), 'Live, has a result'),
    (look(LiveLook.talking, isMuted: true), 'Live, talking, muted'),
    (
      look(LiveLook.resting, isMuted: true, isHermesWorking: true),
      'Live, muted, Hermes is working',
    ),
    (
      look(LiveLook.resting, isMuted: true, isOnHold: true),
      'Live, muted, on hold',
    ),
  ]) {
    test('should say "$description" of the bubble', () {
      expect(callDescription(live), description);
    });
  }

  test('should name what each button does next, the chat first', () {
    List<String> labels({required bool isOn}) => [
      for (final button in callButtons(isChatOn: isOn, isMuted: isOn))
        button.label,
    ];

    expect(labels(isOn: false), ['Chat', 'Mute', 'Hang up']);
    expect(labels(isOn: true), ['Turn chat off', 'Unmute', 'Hang up']);
  });
}
