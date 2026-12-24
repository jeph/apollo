import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/spoken_question.dart';
import 'package:flutter_test/flutter_test.dart';

ChatQuestionPrompt _stations({bool multiSelect = false}) => ChatQuestionPrompt(
  question: 'Which station?',
  choices: const [
    ChatPromptChoice(label: 'Oriente'),
    ChatPromptChoice(label: 'Santa Apolónia'),
  ],
  multiSelect: multiSelect,
  allowFreeText: false,
);

void main() {
  group('A question with choices', () {
    test('should be asked with all of them', () {
      expect(
        [
          spokenQuestion(_stations()),
          spokenQuestion(_stations(multiSelect: true)),
        ],
        [
          'Which station?\nThe choices are: Oriente; Santa Apolónia.',
          '''
Which station?
They can pick more than one of these: Oriente; Santa Apolónia.''',
        ],
      );
    });

    test('should accept a choice in the words of the user', () {
      expect(
        answerTo(_stations(), ['From santa apolónia, please']),
        const ChatSingleChoiceResponse('Santa Apolónia'),
      );
      expect(
        answerTo(_stations(multiSelect: true), ['Oriente and Santa Apolónia']),
        ChatMultiChoiceResponse(const ['Oriente', 'Santa Apolónia']),
      );
    });

    test('should accept a choice that the user confirmed or changed', () {
      const oriente = ChatSingleChoiceResponse('Oriente');
      expect(answerTo(_stations(), ['Oriente.', 'Yes.']), oriente);
      expect(
        answerTo(_stations(), ['Santa Apolónia.', 'No, Oriente.']),
        oriente,
      );
    });

    test('should not find a choice inside another word', () {
      final prompt = ChatQuestionPrompt(
        question: 'What to buy?',
        choices: const [
          ChatPromptChoice(label: 'Tea'),
          ChatPromptChoice(label: 'All'),
        ],
        multiSelect: true,
      );

      expect(answerTo(prompt, ['Call Ana instead.']), null);
      expect(
        answerTo(prompt, ['Just tea.']),
        ChatMultiChoiceResponse(const ['Tea']),
      );
    });

    test('should accept nothing that leaves the choice open', () {
      expect(answerTo(_stations(), ['Oriente or Santa Apolónia']), null);
      expect(answerTo(_stations(), ['What do they cost?']), null);
    });
  });
}
