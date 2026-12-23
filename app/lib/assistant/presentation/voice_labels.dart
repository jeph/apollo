import 'package:apollo/assistant/domain/speech.dart';

const automaticVoiceLabel = 'Automatic';

/// Numbered per accent, such as "Male 2".
Map<String, String> voiceLabels(List<SpeechVoice> voices) {
  final counts = <(String, VoiceGender?), int>{};
  final labels = <String, String>{};
  for (final SpeechVoice(:id, :accent, :gender) in voices) {
    final number = (counts[(accent, gender)] ?? 0) + 1;
    counts[(accent, gender)] = number;
    labels[id] = '${_kind(gender)} $number';
  }
  return labels;
}

String _kind(VoiceGender? gender) => switch (gender) {
  VoiceGender.female => 'Female',
  VoiceGender.male => 'Male',
  null => 'Voice',
};
