import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Bubble', () {
    test('should rest when no call is running', () {
      const resting = (
        look: LiveLook.resting,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      );

      expect(const LiveIdle().bubble, resting);
      expect(const LiveEnded(HungUp()).bubble, resting);
    });

    test('should rest until the call can hear the user', () {
      const state = LiveOngoing();

      expect(state.bubble, (
        look: LiveLook.resting,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should listen when nothing else goes on', () {
      const state = LiveOngoing(phase: LivePhase.listening);

      expect(state.bubble, (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should listen while Hermes works', () {
      const state = LiveOngoing(phase: LivePhase.listening, openRequests: 2);

      expect(state.bubble, (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));
    });

    test('should talk while Hermes works', () {
      const state = LiveOngoing(phase: LivePhase.talking, openRequests: 1);

      expect(state.bubble, (
        look: LiveLook.talking,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: true,
      ));
    });

    test('should be muted while Hermes works', () {
      const state = LiveOngoing(
        phase: LivePhase.listening,
        isMuted: true,
        openRequests: 1,
      );

      expect(state.bubble, (
        look: LiveLook.resting,
        isMuted: true,
        isOnHold: false,
        isHermesWorking: true,
      ));
    });

    test('should show only the coming result while other work goes on', () {
      const state = LiveOngoing(
        phase: LivePhase.listening,
        openRequests: 1,
        isResultNext: true,
      );

      expect(state.bubble, (
        look: LiveLook.resultNext,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test(
      'should keep Hermes at work for a result that waits for the voice',
      () {
        const state = LiveOngoing(phase: LivePhase.talking, isResultNext: true);

        expect(state.bubble, (
          look: LiveLook.talking,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: true,
        ));
      },
    );

    test('should keep Hermes at work for a result that comes while muted', () {
      const state = LiveOngoing(
        phase: LivePhase.listening,
        isMuted: true,
        isResultNext: true,
      );

      expect(state.bubble, (
        look: LiveLook.resting,
        isMuted: true,
        isOnHold: false,
        isHermesWorking: true,
      ));
    });

    test('should talk on while the user is muted', () {
      const state = LiveOngoing(phase: LivePhase.talking, isMuted: true);

      expect(state.bubble, (
        look: LiveLook.talking,
        isMuted: true,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should not talk on hold, where nobody hears it', () {
      const state = LiveOngoing(phase: LivePhase.talking, isOnHold: true);

      expect(state.bubble, (
        look: LiveLook.resting,
        isMuted: false,
        isOnHold: true,
        isHermesWorking: false,
      ));
    });

    test('should show that the microphone is off while starting', () {
      const state = LiveOngoing(isMuted: true);

      expect(state.bubble, (
        look: LiveLook.resting,
        isMuted: true,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });
  });
}
