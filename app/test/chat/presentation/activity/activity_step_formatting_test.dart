import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:flutter_test/flutter_test.dart';

ActivityStep _step({
  String stepId = 'step-1',
  ActivityStepKind kind = ActivityStepKind.tool,
  ActivityStepStatus status = ActivityStepStatus.completed,
  int? durationMs,
  String? text,
  String? toolName,
  String? arguments,
  String? result,
  String? error,
}) {
  return ActivityStep(
    stepId: stepId,
    kind: kind,
    status: status,
    durationMs: durationMs,
    text: text,
    toolName: toolName,
    arguments: arguments,
    result: result,
    error: error,
  );
}

void main() {
  group('activity step labels and icons', () {
    test(
      'should format live and completed labels for known and custom tools',
      () {
        final search = _step(
          toolName: 'web_search',
          status: ActivityStepStatus.running,
          arguments: '{"query":"pasta near home"}',
        );
        expect(
          resolveActivityStepIconKind(search),
          equals(ActivityStepIconKind.search),
        );
        expect(
          formatLiveActivityLabel(search),
          equals('Searching the web for pasta near home'),
        );
        expect(formatCompletedStepTitle(search), equals('Searched the web'));
        expect(extractStepSummaryDetail(search), equals('pasta near home'));

        final multiRead = _step(
          toolName: 'web_extract',
          arguments:
              '{"urls":["https://www.viatessa.example/menu",'
              '"https://osterialume.example","https://pastafiore.example"]}',
        );
        expect(
          resolveActivityStepIconKind(multiRead),
          equals(ActivityStepIconKind.web),
        );
        expect(
          formatLiveActivityLabel(multiRead),
          equals('Reading viatessa.example and 2 more'),
        );
        expect(formatCompletedStepTitle(multiRead), equals('Read 3 pages'));
        expect(
          extractStepSummaryDetail(multiRead),
          equals('viatessa.example and 2 more'),
        );

        final calendar = _step(
          toolName: 'mcp__google__check_calendar',
          arguments: '{"date":"Sat 12 Dec"}',
        );
        expect(
          resolveActivityStepIconKind(calendar),
          equals(ActivityStepIconKind.calendar),
        );
        expect(
          formatLiveActivityLabel(calendar),
          equals('Checking your calendar'),
        );
        expect(
          formatCompletedStepTitle(calendar),
          equals('Checked your calendar'),
        );
        expect(extractStepSummaryDetail(calendar), equals('Sat 12 Dec'));

        final terminal = _step(
          toolName: 'terminal',
          arguments: '{"command":"pytest -q"}',
        );
        expect(
          resolveActivityStepIconKind(terminal),
          equals(ActivityStepIconKind.terminal),
        );
        expect(formatLiveActivityLabel(terminal), equals('Running pytest -q'));
        expect(formatCompletedStepTitle(terminal), equals('Ran command'));

        final custom = _step(
          toolName: 'mcp__home__toggle_lamp',
          arguments: '{"name":"Desk lamp 💡"}',
        );
        expect(
          resolveActivityStepIconKind(custom),
          equals(ActivityStepIconKind.tool),
        );
        expect(
          formatLiveActivityLabel(custom),
          equals('Running toggle lamp · Desk lamp 💡'),
        );
        expect(formatCompletedStepTitle(custom), equals('Toggle lamp'));
      },
    );

    test(
      'should format thought labels, summaries, and failed step details',
      () {
        final runningThought = _step(
          kind: ActivityStepKind.thought,
          status: ActivityStepStatus.running,
          text: 'Checking options\n\nSecond paragraph',
        );
        expect(
          resolveActivityStepIconKind(runningThought),
          equals(ActivityStepIconKind.thought),
        );
        expect(formatLiveActivityLabel(runningThought), equals('Thinking'));
        expect(formatCompletedStepTitle(runningThought), equals('Thinking'));
        expect(
          extractStepSummaryDetail(runningThought),
          equals('Checking options Second paragraph'),
        );

        final interimThought = _step(
          kind: ActivityStepKind.thought,
          text: '  Checking Italian spots…  ',
        );
        expect(
          formatLiveActivityLabel(interimThought),
          equals('Checking Italian spots…'),
        );

        final failedTool = _step(
          toolName: 'terminal',
          status: ActivityStepStatus.failed,
          arguments: '{"command":"rm -rf /nope"}',
          error: 'Permission denied\nexit code 1',
        );
        expect(
          extractStepSummaryDetail(failedTool),
          equals('Permission denied exit code 1'),
        );
        expect(formatCompletedActivitySummary(1), equals('Done · 1 step'));
        expect(formatCompletedActivitySummary(2), equals('Done · 2 steps'));
      },
    );

    test(
      'should format durations across millisecond, second, and minute ranges',
      () {
        expect(formatStepDuration(null), isNull);
        expect(formatStepDuration(-10), isNull);
        expect(formatStepDuration(0), equals('0ms'));
        expect(formatStepDuration(42), equals('42ms'));
        expect(formatStepDuration(600), equals('0.6s'));
        expect(formatStepDuration(1800), equals('1.8s'));
        expect(formatStepDuration(60000), equals('1m 0s'));
        expect(formatStepDuration(75200), equals('1m 15s'));
      },
    );

    test('should pick latest running step before completed steps', () {
      final completed = _step(stepId: 's1');
      final running = _step(stepId: 's2', status: ActivityStepStatus.running);
      final laterCompleted = _step(stepId: 's3');

      expect(resolveCurrentLiveActivityStep(const []), isNull);
      expect(
        resolveCurrentLiveActivityStep([completed, running, laterCompleted]),
        equals(running),
      );
      expect(
        resolveCurrentLiveActivityStep([completed, laterCompleted]),
        equals(laterCompleted),
      );
    });
  });

  group('activity step detail extraction', () {
    test(
      'should extract typed input sections and structured search results',
      () {
        final search = _step(
          toolName: 'web_search',
          durationMs: 1800,
          arguments: '{"query":"pasta restaurant table for four"}',
          result: jsonEncode({
            'total': 8,
            'results': [
              {
                'title': 'Osteria Lume',
                'url': 'https://www.osterialume.example/book',
              },
              {'title': 'Via Tessa', 'url': 'https://viatessa.example/menu'},
              {'title': 'Pasta Fiore', 'domain': 'pastafiore.example'},
            ],
          }),
        );

        expect(formatStepDetailSubtitle(search), equals('web_search · 1.8s'));
        expect(
          extractStepInputSection(search),
          equals(
            const ActivityStepInputSection(
              label: 'Query',
              content: 'pasta restaurant table for four',
            ),
          ),
        );

        final structured = extractStructuredResults(search.result);
        expect(structured, isNotNull);
        expect(structured!.totalCount, equals(8));
        expect(
          structured.items,
          equals([
            ActivityStepResultItem(
              title: 'Osteria Lume',
              subtitle: 'osterialume.example',
              destination: Uri.parse('https://www.osterialume.example/book'),
            ),
            ActivityStepResultItem(
              title: 'Via Tessa',
              subtitle: 'viatessa.example',
              destination: Uri.parse('https://viatessa.example/menu'),
            ),
            const ActivityStepResultItem(
              title: 'Pasta Fiore',
              subtitle: 'pastafiore.example',
            ),
          ]),
        );

        expect(
          buildStepCopyPayload(search),
          'Searched the web\nweb_search · 1.8s\n\n'
          'Query:\npasta restaurant table for four\n\n'
          'Result (8):\n'
          '- Osteria Lume (osterialume.example)\n'
          '- Via Tessa (viatessa.example)\n'
          '- Pasta Fiore (pastafiore.example)',
        );
      },
    );

    test(
      'should handle plain-text payloads, invalid JSON, and thought paragraphs',
      () {
        final plainTool = _step(
          toolName: 'terminal',
          status: ActivityStepStatus.failed,
          durationMs: 450,
          arguments: 'ls -la /tmp',
          result: 'not valid { json',
          error: 'exit status 2',
        );
        expect(
          formatStepDetailSubtitle(plainTool),
          equals('terminal · failed · 0.5s'),
        );
        expect(
          extractStepInputSection(plainTool),
          equals(
            const ActivityStepInputSection(
              label: 'Input',
              content: 'ls -la /tmp',
            ),
          ),
        );
        expect(extractStructuredResults(plainTool.result), isNull);

        expect(
          splitThoughtParagraphs('First paragraph.\n\nSecond paragraph.\n\n  '),
          equals(const ['First paragraph.', 'Second paragraph.']),
        );
        expect(splitThoughtParagraphs('   '), isEmpty);
      },
    );

    test('should format answered clarify and approval steps and live prompt '
        'waiting labels', () {
      final questionPrompt = ChatActivePrompt(
        promptId: 'clarify:q-1',
        conversationId: 'conv-1',
        kind: ChatPromptKind.question,
        timestamp: DateTime.utc(2026, 12, 12, 10),
        question: ChatQuestionPrompt(question: 'Which time should I book?'),
      );
      expect(
        resolveActivePromptIconKind(questionPrompt),
        equals(ActivityStepIconKind.question),
      );
      expect(
        formatActivePromptLiveLabel(questionPrompt),
        equals('Waiting for your answer'),
      );

      final approvalPrompt = ChatActivePrompt(
        promptId: 'approval:req-1',
        conversationId: 'conv-1',
        kind: ChatPromptKind.approval,
        timestamp: DateTime.utc(2026, 12, 12, 10),
        approval: ChatApprovalPrompt(
          command: 'rm -rf /volume1/backups/2025-11-*',
          actions: const [],
        ),
      );
      expect(
        resolveActivePromptIconKind(approvalPrompt),
        equals(ActivityStepIconKind.terminal),
      );
      expect(
        formatActivePromptLiveLabel(approvalPrompt),
        equals('Waiting for your OK'),
      );

      final clarifyStep = _step(
        stepId: 'clarify:q-1',
        toolName: 'clarify',
        durationMs: 4000,
        arguments: jsonEncode({'question': 'Which time?'}),
        result: jsonEncode({'answer': '7:30 PM'}),
      );
      expect(
        resolveActivityStepIconKind(clarifyStep),
        equals(ActivityStepIconKind.question),
      );
      expect(formatCompletedStepTitle(clarifyStep), equals('Asked you'));
      expect(
        extractStepSummaryDetail(clarifyStep),
        equals('Which time? 7:30 PM'),
      );
      expect(
        extractStepInputSection(clarifyStep),
        equals(
          const ActivityStepInputSection(
            label: 'Question',
            content: 'Which time?',
          ),
        ),
      );
      expect(
        extractStepPromptOutcomeSection(clarifyStep),
        equals(
          const ActivityStepInputSection(label: 'Answer', content: '7:30 PM'),
        ),
      );

      final approvedStep = _step(
        stepId: 'approval:req-1',
        toolName: 'approval',
        durationMs: 3200,
        arguments: jsonEncode({
          'command': 'rm -rf /volume1/backups/2025-11-*',
          'reason': 'recursive delete',
        }),
        result: jsonEncode({'decision': 'Allow Once', 'choice': 'once'}),
      );
      expect(
        resolveActivityStepIconKind(approvedStep),
        equals(ActivityStepIconKind.terminal),
      );
      expect(
        formatCompletedStepTitle(approvedStep),
        equals('Approved command'),
      );
      expect(
        extractStepSummaryDetail(approvedStep),
        equals('Allow Once · rm -rf /volume1/backups/2025-11-*'),
      );
      expect(
        extractStepApprovalReason(approvedStep),
        equals('recursive delete'),
      );
      expect(
        extractStepPromptOutcomeSection(approvedStep),
        equals(
          const ActivityStepInputSection(
            label: 'Decision',
            content: 'Allow Once',
          ),
        ),
      );

      final deniedStep = _step(
        stepId: 'approval:req-2',
        toolName: 'approval',
        arguments: jsonEncode({'command': 'docker system prune --force'}),
        result: jsonEncode({'decision': 'Deny', 'choice': 'deny'}),
      );
      expect(formatCompletedStepTitle(deniedStep), equals('Denied command'));
    });
  });

  group('Questions Hermes asked', () {
    ActivityStep asked(
      List<String> questions, {
      List<Map<String, Object?>>? responses,
      String outcome = 'submitted',
      String? notice,
    }) => _step(
      toolName: 'clarify',
      status: responses == null
          ? ActivityStepStatus.running
          : ActivityStepStatus.completed,
      arguments: jsonEncode({
        'questions': [
          for (final question in questions)
            {
              'question': question,
              'choices': ['Two', 'Four'],
            },
        ],
      }),
      result: responses == null
          ? null
          : jsonEncode({
              'responses': [
                for (final (index, response) in responses.indexed)
                  {
                    'question': questions[index],
                    'choices_offered': ['Two', 'Four'],
                    ...response,
                  },
              ],
              'outcome': outcome,
              'notice': ?notice,
            }),
    );

    Map<String, Object?> answered(Object answer) => {
      'status': 'answered',
      'user_response': answer,
    };
    const skipped = {'status': 'skipped', 'user_response': null};
    const unanswered = {'status': 'unanswered', 'user_response': null};

    for (final (name, response, answer) in [
      ('an answer', answered('Four'), 'Four'),
      ('several picks', answered(['Two', 'Four']), 'Two, Four'),
      ('a skipped question', skipped, 'Skipped'),
      ('a question left open', unanswered, 'No answer'),
    ]) {
      test('should show $name', () {
        final step = asked(['How many people?'], responses: [response]);
        expect(extractStepSummaryDetail(step), 'How many people? $answer');
        expect(
          buildStepCopyPayload(step),
          'Asked you\nclarify\n\n'
          'Question:\nHow many people?\n\n'
          'Answer:\n$answer',
        );
      });
    }

    test('should match each answer to its question when time runs out', () {
      final step = asked(
        ['How many people?', 'Which day?', 'Which time?'],
        responses: [answered('Four'), skipped, unanswered],
        outcome: 'timed_out',
        notice: '[user did not respond within 1m]',
      );
      expect(
        extractStepSummaryDetail(step),
        'How many people? Four · Which day? Skipped · Which time? No answer',
      );
      expect(
        buildStepCopyPayload(step),
        'Asked you\nclarify\n\n'
        'Questions:\nHow many people?\nWhich day?\nWhich time?\n\n'
        'Answers:\nFour\nSkipped\nNo answer',
      );
    });

    test('should show only the question until Hermes has the answer', () {
      final step = asked(['How many people?']);
      expect(extractStepSummaryDetail(step), 'How many people?');
      expect(extractStepPromptOutcomeSection(step), isNull);
    });

    test('should not pass off a cancelled call as an answer', () {
      const result = '[Tool execution cancelled — clarify was skipped.]';
      final step = _step(
        toolName: 'clarify',
        arguments: '{"questions":[{"question":"How many people?"}]}',
        result: result,
      );
      expect(extractStepSummaryDetail(step), 'How many people?');
      expect(extractStepPromptOutcomeSection(step), isNull);
      expect(extractStepResult(step), result);
    });
  });

  group('Looks at the screen', () {
    const attachmentId = 'd39bf9ce67dd4a5ca8a35c6ab346ea15';

    ActivityStep look({
      String? result,
      String? error,
      ActivityStepStatus status = ActivityStepStatus.completed,
    }) => _step(
      toolName: 'look_at_screen',
      arguments: '{}',
      status: status,
      result: result,
      error: error,
    );

    void expectTitle(ActivityStep step, String title) {
      expect(formatCompletedStepTitle(step), title);
      expect(formatLiveActivityLabel(step), title);
      expect(resolveActivityStepIconKind(step), ActivityStepIconKind.screen);
      expect(extractStepSummaryDetail(step), isNull);
      expect(extractStepInputSection(step), isNull);
    }

    test('should say what Hermes is looking at', () {
      expectTitle(
        look(status: ActivityStepStatus.running),
        'Looking at your screen',
      );
      for (final (app, title) in [
        ('Chrome', 'Looked at Chrome'),
        ('Karten 🗺', 'Looked at Karten 🗺'),
        (' ', 'Looked at your screen'),
        (null, 'Looked at your screen'),
      ]) {
        final step = look(
          result: jsonEncode({
            'app': app,
            'attachment_id': attachmentId,
            'size_bytes': 2048,
          }),
        );
        expectTitle(step, title);
        expect(
          resolveScreenLook(step)?.picture,
          const ChatAttachment(
            id: attachmentId,
            name: 'Screenshot.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 2048,
          ),
        );
      }
    });

    test('should name the app without a picture that cannot be opened', () {
      for (final size in [null, 0, -1, '2048', 2.5]) {
        final step = look(
          result: jsonEncode({
            'app': 'Chrome',
            'attachment_id': attachmentId,
            'size_bytes': size,
          }),
        );
        expectTitle(step, 'Looked at Chrome');
        expect(resolveScreenLook(step)?.picture, isNull);
        expect(buildStepCopyPayload(step), 'Looked at Chrome\nlook_at_screen');
      }
    });

    test('should name the app when Hermes took no picture', () {
      for (final (result, title) in [
        ('{"app": "Chrome"}', 'Looked at Chrome'),
        ('{"app": "Chrome", "attachment_id": null}', 'Looked at Chrome'),
        ('{"app": null}', 'Looked at your screen'),
      ]) {
        final step = look(result: result);
        expectTitle(step, title);
        expect(resolveActivityStepStatus(step), ActivityStepStatus.completed);
        expect(resolveScreenLook(step)?.picture, isNull);
        expect(buildStepCopyPayload(step), '$title\nlook_at_screen');
      }
    });

    const advice = 'Tell the user to describe what they see.';
    const unknown = 'Hermes didn’t get to see your screen.';
    for (final (reason, explanation) in [
      (
        'closed',
        'Hermes can only look while the assistant is open, or while its '
            'bubble is working on something you asked there. It can’t look at '
            'Apollo itself or a locked phone, or if you turned this off in '
            'Settings.',
      ),
      (
        'unavailable',
        'Hermes can only look while the assistant is open, or while its '
            'bubble is working on something you asked there. It can’t look at '
            'Apollo itself or a locked phone, or if you turned this off in '
            'Settings.',
      ),
      (
        'denied',
        'Apollo isn’t allowed to see your screen. You can change that in '
            'Settings, under Assistant.',
      ),
      ('blocked', 'This app hides its contents from screenshots.'),
      (
        'failed',
        'Your phone couldn’t take the picture. Ask Hermes to try again.',
      ),
      (
        'timed_out',
        'Your phone couldn’t take the picture. Ask Hermes to try again.',
      ),
      ('future_reason', unknown),
      (7, unknown),
      (null, unknown),
    ]) {
      test('should explain a look that failed with $reason to the user', () {
        for (final status in [
          ActivityStepStatus.completed,
          ActivityStepStatus.failed,
        ]) {
          final step = look(
            status: status,
            result: jsonEncode({'error': advice, 'reason': reason}),
            error: advice,
          );
          expectTitle(step, 'Couldn’t see your screen');
          expect(resolveActivityStepStatus(step), ActivityStepStatus.failed);
          expect(extractStepError(step), explanation);
          expect(
            buildStepCopyPayload(step),
            'Couldn’t see your screen\nlook_at_screen · failed\n\n'
            'Error:\n$explanation',
          );
        }
      });
    }

    test('should keep advice for the model out of a failure without a '
        'result', () {
      final step = look(status: ActivityStepStatus.failed, error: advice);
      expectTitle(step, 'Couldn’t see your screen');
      expect(extractStepError(step), unknown);
    });

    test('should be a plain step when the result makes no sense', () {
      for (final result in [
        null,
        'not json',
        '[]',
        '{"app": 7, "attachment_id": "$attachmentId", "size_bytes": 2048}',
        '{"app": "Chrome", "attachment_id": 7}',
      ]) {
        final step = look(result: result);
        expect(formatCompletedStepTitle(step), 'Look at screen');
        expect(resolveActivityStepIconKind(step), ActivityStepIconKind.tool);
        expect(buildStepCopyPayload(step), 'Look at screen\nlook_at_screen');
      }
    });
  });
}
