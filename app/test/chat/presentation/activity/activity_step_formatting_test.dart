import 'dart:convert';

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
    timestamp: DateTime.utc(2026, 12, 10, 19, 26),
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
        expect(formatCompletedStepTitle(runningThought), equals('Thought'));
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
        expect(
          formatCompletedActivitySummary([failedTool]),
          equals('Done · 1 step'),
        );
        expect(
          formatCompletedActivitySummary([failedTool, runningThought]),
          equals('Done · 2 steps'),
        );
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
        expect(structured!.displayCount, equals(8));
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

        final copyFormatted = buildStepCopyPayload(search, raw: false);
        expect(copyFormatted, contains('Searched the web'));
        expect(copyFormatted, contains('pasta restaurant table for four'));
        expect(copyFormatted, contains('Osteria Lume (osterialume.example)'));

        final copyRaw = buildStepCopyPayload(search, raw: true);
        expect(
          copyRaw,
          contains('{"query":"pasta restaurant table for four"}'),
        );
        expect(copyRaw, contains('"total":8'));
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

      final hermesHistoryClarify = _step(
        stepId: 'call_clarify',
        toolName: 'clarify',
        arguments: jsonEncode({
          'question': 'How many people?',
          'choices': ['Two', 'Four'],
        }),
        result: jsonEncode({'user_response': 'Four'}),
      );
      expect(
        extractStepSummaryDetail(hermesHistoryClarify),
        equals('How many people? Four'),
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
}
