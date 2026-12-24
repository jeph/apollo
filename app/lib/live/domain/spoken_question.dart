import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/spoken_text.dart';

String spokenQuestion(ChatQuestionPrompt prompt) {
  final question = spokenText(prompt.question, mentionsHidden: true);
  if (prompt.choices.isEmpty) return question;
  final choices = prompt.choices.map((choice) => choice.label).join('; ');
  final amount = prompt.isMultipleChoice
      ? 'They can pick more than one of these'
      : 'The choices are';
  return '$question\n$amount: ${withoutAddresses(choices)}.';
}

/// Null when the words don't answer the question in a way that Hermes accepts.
ChatPromptResponse? answerTo(ChatQuestionPrompt prompt, String words) {
  final text = words.trim().toLowerCase();
  final labels = [for (final choice in prompt.choices) choice.label];
  for (final label in labels) {
    if (label.toLowerCase() != text) continue;
    return prompt.isMultipleChoice
        ? ChatMultiChoiceResponse([label])
        : ChatSingleChoiceResponse(label);
  }
  if (prompt.acceptsText) return ChatFreeTextResponse(words);
  final named = [
    for (final label in labels)
      if (text.contains(label.toLowerCase())) label,
  ];
  if (named.isEmpty) return null;
  if (prompt.isMultipleChoice) return ChatMultiChoiceResponse(named);
  return named.length == 1 ? ChatSingleChoiceResponse(named.single) : null;
}
