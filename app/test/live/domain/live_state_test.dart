import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Bubble look', () {
    test('should rest when no call is running', () {
      expect(const LiveIdle().look, isNull);
      expect(const LiveEnded(HungUp()).look, isNull);
    });

    test('should rest until the call can hear the user', () {
      expect(const LiveOngoing().look, isNull);
    });

    test('should listen when nothing else goes on', () {
      const state = LiveOngoing(phase: LivePhase.listening);

      expect(state.look, LiveLook.listening);
    });

    test('should show that Hermes works while listening', () {
      const state = LiveOngoing(phase: LivePhase.listening, openRequests: 1);

      expect(state.look, LiveLook.working);
    });

    test('should show the coming result before other work', () {
      const state = LiveOngoing(
        phase: LivePhase.listening,
        openRequests: 1,
        isResultNext: true,
      );

      expect(state.look, LiveLook.resultNext);
    });

    test('should show the voice talking before results and work', () {
      const state = LiveOngoing(
        phase: LivePhase.talking,
        openRequests: 1,
        isResultNext: true,
      );

      expect(state.look, LiveLook.talking);
    });

    test('should always show that the microphone is off', () {
      const state = LiveOngoing(
        phase: LivePhase.talking,
        isMuted: true,
        openRequests: 1,
        isResultNext: true,
      );

      expect(state.look, LiveLook.muted);
    });

    test('should show that the microphone is off while starting', () {
      const state = LiveOngoing(isMuted: true);

      expect(state.look, LiveLook.muted);
    });
  });
}
