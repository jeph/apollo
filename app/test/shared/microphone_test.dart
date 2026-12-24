import 'package:apollo/shared/microphone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Microphone', () {
    for (final (first, second) in [
      (MicrophoneUse.live, MicrophoneUse.voiceMessage),
      (MicrophoneUse.voiceMessage, MicrophoneUse.live),
      (MicrophoneUse.live, MicrophoneUse.live),
    ]) {
      test('should refuse $second until $first lets go', () {
        final microphone = Microphone();
        final claim = microphone.claim(first);

        expect(microphone.claim(second), isNull);
        claim!.release();
        expect(microphone.claim(second), isNotNull);
      });
    }

    test('should let voice messages overlap but keep Live out until the last '
        'one ends', () {
      final microphone = Microphone();
      final closing = microphone.claim(MicrophoneUse.voiceMessage);
      final next = microphone.claim(MicrophoneUse.voiceMessage);

      closing!.release();
      expect(microphone.claim(MicrophoneUse.live), isNull);
      next!.release();
      expect(microphone.claim(MicrophoneUse.live), isNotNull);
    });
  });
}
