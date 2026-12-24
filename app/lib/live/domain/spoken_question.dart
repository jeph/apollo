import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/plain_words.dart';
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

/// What the user [said] since the question, one text per turn. They may have
/// had to confirm it, so the last one can be just "Yes".
///
/// Null when that doesn't answer the question in a way that Hermes accepts.
ChatPromptResponse? answerTo(ChatQuestionPrompt prompt, List<String> said) {
  if (said.isEmpty) return null;
  final last = plainWords(said.last);
  final labels = [for (final choice in prompt.choices) choice.label];
  for (final label in labels) {
    if (plainWords(label) != last) continue;
    return prompt.isMultipleChoice
        ? ChatMultiChoiceResponse([label])
        : ChatSingleChoiceResponse(label);
  }
  if (prompt.acceptsText) return ChatFreeTextResponse(said.join(' '));
  final named = [
    for (final text in said.reversed)
      [
        for (final label in labels)
          if (text.toLowerCase().contains(label.toLowerCase())) label,
      ],
  ].where((labels) => labels.isNotEmpty).firstOrNull;
  if (named == null) return null;
  if (prompt.isMultipleChoice) return ChatMultiChoiceResponse(named);
  return named.length == 1 ? ChatSingleChoiceResponse(named.single) : null;
}
