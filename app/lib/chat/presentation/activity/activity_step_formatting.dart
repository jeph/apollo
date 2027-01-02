import 'dart:convert';
import 'dart:math' as math;

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/android_action_formatting.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:material_ui/material_ui.dart';

const defaultLiveActivityLabel = 'Thinking';
const IconData thinkingIcon = Icons.auto_awesome_rounded;

enum _ToolCategory(
  final IconData icon, {
  final String? liveLabel,
  final String? liveDetailPrefix,
  final String? completedTitle,
}) {
  webSearch(
    Icons.search_rounded,
    liveLabel: 'Searching the web',
    liveDetailPrefix: 'Searching the web for',
    completedTitle: 'Searched the web',
  ),
  webRead(Icons.language_rounded),
  calendar(
    Icons.calendar_today_rounded,
    liveLabel: 'Checking your calendar',
    completedTitle: 'Checked your calendar',
  ),
  terminal(
    Icons.terminal_rounded,
    liveLabel: 'Running command',
    liveDetailPrefix: 'Running',
    completedTitle: 'Ran command',
  ),
  readFile(
    Icons.description_outlined,
    liveLabel: 'Reading file',
    liveDetailPrefix: 'Reading',
    completedTitle: 'Read file',
  ),
  editFile(
    Icons.description_outlined,
    liveLabel: 'Editing file',
    liveDetailPrefix: 'Editing',
    completedTitle: 'Edited file',
  ),
  searchFiles(
    Icons.search_rounded,
    liveLabel: 'Searching files',
    liveDetailPrefix: 'Searching files for',
    completedTitle: 'Searched files',
  ),
  memory(
    Icons.psychology_alt_outlined,
    liveLabel: 'Checking memory',
    completedTitle: 'Checked memory',
  ),
  sendMessage(
    Icons.build_outlined,
    liveLabel: 'Sending message',
    completedTitle: 'Sent message',
  ),
  schedule(
    Icons.calendar_today_rounded,
    liveLabel: 'Updating schedule',
    completedTitle: 'Updated schedule',
  ),
  clarify(
    Icons.help_outline_rounded,
    liveLabel: waitingForAnswerActivityLabel,
    completedTitle: 'Asked you',
  ),
  approval(Icons.terminal_rounded, liveLabel: waitingForApprovalActivityLabel),
  image(Icons.image_outlined),
  other(Icons.build_outlined),
}

typedef ActivityStepInputSection = ({String label, String content});

typedef ActivityStepResultItem = ({
  String title,
  String? subtitle,
  Uri? destination,
});

typedef ActivityStepStructuredResults = ({
  List<ActivityStepResultItem> items,
  int totalCount,
});

/// `picture` is null when Hermes shared none or its details are unusable.
typedef ScreenLook = ({
  ActivityStepStatus status,
  String? app,
  ChatAttachment? picture,
  String? error,
});

const int _maxDisplayedResultItems = 8;

bool hasNonEmptyText(String? value) => value != null && value.trim().isNotEmpty;

ActivityStep? resolveCurrentLiveActivityStep(List<ActivityStep> steps) {
  final activity = steps.withoutStatuses;
  return activity.reversed
          .where((step) => step.status == ActivityStepStatus.running)
          .firstOrNull ??
      activity.lastOrNull;
}

ScreenLook? resolveScreenLook(ActivityStep step) {
  if (!lookAtScreenToolNames.contains(step.toolName)) return null;
  final result = _tryDecodeJsonMap(step.result);
  if (step.status == ActivityStepStatus.running) {
    return (status: step.status, app: null, picture: null, error: null);
  }
  if (step.status == ActivityStepStatus.failed ||
      (result?.containsKey('error') ?? false)) {
    return (
      status: ActivityStepStatus.failed,
      app: null,
      picture: null,
      error: _describeLookFailure(result?['reason']),
    );
  }
  if (result == null) return null;
  final app = result['app'];
  final id = result['attachment_id'];
  if (id is! String? || app is! String?) return null;
  final size = result['size_bytes'];
  final picture = id == null
      ? null
      : ChatAttachment(
          id: id,
          name: 'Screenshot.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: size is int ? size : 0,
        );
  return (
    status: step.status,
    app: _collapseWhitespace(app),
    picture: picture != null && picture.isValid ? picture : null,
    error: null,
  );
}

AndroidStep? resolveAndroidStep(ActivityStep step) {
  if (!isAndroidControlTool(step.toolName)) return null;
  return describeAndroidStep(
    toolName: step.toolName,
    status: step.status,
    arguments: _tryDecodeJsonMap(step.arguments) ?? const {},
    result: _tryDecodeJsonMap(step.result) ?? const {},
  );
}

bool _usesDevice(ActivityStep step) =>
    lookAtScreenToolNames.contains(step.toolName) ||
    isAndroidControlTool(step.toolName);

ActivityStepStatus resolveActivityStepStatus(ActivityStep step) =>
    resolveScreenLook(step)?.status ??
    resolveAndroidStep(step)?.status ??
    step.status;

IconData activityStepIcon(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) return thinkingIcon;
  if (resolveScreenLook(step) != null || isAndroidControlTool(step.toolName)) {
    return Icons.center_focus_weak_rounded;
  }
  return _classifyTool(step.toolName).icon;
}

IconData activePromptIcon(ChatPromptKind kind) => switch (kind) {
  ChatPromptKind.question => _ToolCategory.clarify.icon,
  ChatPromptKind.approval => _ToolCategory.approval.icon,
  ChatPromptKind.modelPicker ||
  ChatPromptKind.choicePicker ||
  ChatPromptKind.slashConfirm => _ToolCategory.other.icon,
};

String formatCompletedActivitySummary(int count) {
  final unit = count == 1 ? 'step' : 'steps';
  return 'Done · $count $unit';
}

String formatLiveActivityLabel(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    if (step.status == ActivityStepStatus.running) {
      return defaultLiveActivityLabel;
    }
    return _collapseWhitespace(step.text) ?? defaultLiveActivityLabel;
  }
  if (resolveScreenLook(step) case final look?) return _formatScreenLook(look);
  if (resolveAndroidStep(step) case final action?) return action.title;

  final category = _classifyTool(step.toolName);
  if (category == _ToolCategory.webRead) {
    final pages = _extractUrlSummary(_tryDecodeJsonMap(step.arguments));
    return pages == null ? 'Reading web page' : 'Reading $pages';
  }
  final detail = extractStepSummaryDetail(step);
  if (category.liveLabel case final liveLabel?) {
    final liveDetailPrefix = category.liveDetailPrefix;
    return detail == null || liveDetailPrefix == null
        ? liveLabel
        : '$liveDetailPrefix $detail';
  }
  final name = _humanizeToolName(step.toolName);
  if (name == null) return 'Working';
  return detail == null ? 'Running $name' : 'Running $name · $detail';
}

String formatCompletedStepTitle(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return step.status == ActivityStepStatus.running
        ? defaultLiveActivityLabel
        : 'Thought';
  }
  if (resolveScreenLook(step) case final look?) return _formatScreenLook(look);
  if (resolveAndroidStep(step) case final action?) return action.title;

  final category = _classifyTool(step.toolName);
  if (category.completedTitle case final title?) return title;
  if (category == _ToolCategory.webRead) {
    final pages = _argumentUrls(_tryDecodeJsonMap(step.arguments)).length;
    return pages > 1 ? 'Read $pages pages' : 'Read web page';
  }
  if (category == _ToolCategory.approval) {
    return _formatApprovalCompletedTitle(step);
  }
  final name = _humanizeToolName(step.toolName);
  return name == null
      ? 'Used tool'
      : '${name[0].toUpperCase()}${name.substring(1)}';
}

String? extractStepSummaryDetail(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return _collapseWhitespace(step.text);
  }
  if (_usesDevice(step)) return null;
  if (step.status == ActivityStepStatus.failed) {
    final errorSummary = _collapseWhitespace(step.error);
    if (errorSummary != null) {
      return errorSummary;
    }
  }
  final category = _classifyTool(step.toolName);
  if (category == _ToolCategory.clarify) {
    return _extractClarifySummaryDetail(step);
  }
  if (category == _ToolCategory.approval) {
    return _extractApprovalSummaryDetail(step);
  }
  final rawArgs = step.arguments;
  final parsedMap = _tryDecodeJsonMap(rawArgs);
  if (parsedMap == null) {
    return _collapseWhitespace(rawArgs);
  }
  final urlSummary = _extractUrlSummary(parsedMap);
  if (urlSummary != null) {
    return urlSummary;
  }
  const preferred = [
    'query',
    'q',
    'command',
    'cmd',
    'path',
    'file_path',
    'pattern',
    'date',
    'prompt',
    'message',
    'text',
    'name',
    'id',
  ];
  return [
    for (final key in preferred) parsedMap[key],
    ...parsedMap.values,
  ].map(_formatScalarValue).nonNulls.firstOrNull;
}

String? formatStepDuration(int? durationMs) {
  if (durationMs == null || durationMs < 0) {
    return null;
  }
  if (durationMs < 100) {
    return '${durationMs}ms';
  }
  if (durationMs < 60000) {
    return '${(durationMs / 1000).toStringAsFixed(1)}s';
  }
  final totalSeconds = durationMs ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '${minutes}m ${seconds}s';
}

String formatStepDetailSubtitle(ActivityStep step) {
  final status = resolveActivityStepStatus(step);
  return [
    if (step.kind == ActivityStepKind.tool && hasNonEmptyText(step.toolName))
      step.toolName!.trim(),
    if (status == ActivityStepStatus.running) 'running',
    if (status == ActivityStepStatus.failed) 'failed',
    ?formatStepDuration(step.durationMs),
  ].join(' · ');
}

String? extractStepError(ActivityStep step) {
  if (_usesDevice(step)) {
    return resolveScreenLook(step)?.error ?? resolveAndroidStep(step)?.error;
  }
  return hasNonEmptyText(step.error) ? step.error!.trim() : null;
}

/// The result text worth showing. A step on the device has only its title.
String? extractStepResult(ActivityStep step) =>
    !_usesDevice(step) && hasNonEmptyText(step.result) ? step.result : null;

ActivityStepInputSection? _section(String label, String? content) =>
    content == null ? null : (label: label, content: content);

ActivityStepInputSection? extractStepInputSection(ActivityStep step) {
  if (_usesDevice(step)) return null;
  final rawArgs = step.arguments?.trim();
  if (!hasNonEmptyText(rawArgs)) {
    return null;
  }
  final parsedMap = _tryDecodeJsonMap(rawArgs);
  if (parsedMap == null) {
    return (label: 'Input', content: rawArgs!);
  }
  if (parsedMap.length == 1) {
    final single = _singleArgumentInputSection(parsedMap.entries.first);
    if (single != null) {
      return single;
    }
  }
  final categorySection = switch (_classifyTool(step.toolName)) {
    _ToolCategory.webSearch => _section(
      'Query',
      _firstNonEmptyString(parsedMap, const ['query']),
    ),
    _ToolCategory.clarify => switch (_extractClarifyQuestions(parsedMap)) {
      [] => null,
      final questions => (
        label: questions.length == 1 ? 'Question' : 'Questions',
        content: questions.join('\n'),
      ),
    },
    _ToolCategory.approval => _section(
      'Command',
      _firstNonEmptyString(parsedMap, const [stepFieldCommand]),
    ),
    _ => null,
  };
  return categorySection ??
      (label: 'Input', content: formatPrettyJsonOrRaw(rawArgs!));
}

ActivityStepInputSection? extractStepPromptOutcomeSection(ActivityStep step) {
  return switch (_classifyTool(step.toolName)) {
    _ToolCategory.clarify => switch (_extractClarifyAnswers(step.result)) {
      [] => null,
      final answers => (
        label: answers.length == 1 ? 'Answer' : 'Answers',
        content: answers.join('\n'),
      ),
    },
    _ToolCategory.approval => _section(
      'Decision',
      _extractApprovalDecisionLabel(step.result),
    ),
    _ => null,
  };
}

String? extractStepApprovalReason(ActivityStep step) {
  if (_classifyTool(step.toolName) != _ToolCategory.approval) {
    return null;
  }
  return _firstNonEmptyString(
    _tryDecodeJsonMap(step.arguments) ?? const {},
    const [stepFieldReason],
  );
}

ActivityStepStructuredResults? extractStructuredResults(String rawResult) {
  Object? decoded;
  try {
    decoded = jsonDecode(rawResult);
  } on FormatException {
    return null;
  }

  final rawList = _extractResultList(decoded);
  if (rawList == null || rawList.isEmpty) {
    return null;
  }

  final items = <ActivityStepResultItem>[];
  for (final element in rawList) {
    final parsed = _parseResultItem(element);
    if (parsed == null) {
      return null;
    }
    items.add(parsed);
  }

  return (
    items: items.take(_maxDisplayedResultItems).toList(),
    totalCount: math.max(_extractDeclaredTotal(decoded) ?? 0, items.length),
  );
}

List<String> splitThoughtParagraphs(String? text) {
  return (text ?? '')
      .trim()
      .split(RegExp(r'\r?\n\s*\r?\n'))
      .map((paragraph) => paragraph.trim())
      .where((paragraph) => paragraph.isNotEmpty)
      .toList(growable: false);
}

String formatPrettyJsonOrRaw(String raw) {
  try {
    final decoded = jsonDecode(raw.trim());
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } on FormatException {
    return raw;
  }
}

String buildStepCopyPayload(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return step.text?.trim() ?? '';
  }

  final subtitle = formatStepDetailSubtitle(step);
  return [
    formatCompletedStepTitle(step),
    if (subtitle.isNotEmpty) subtitle,
    if (extractStepInputSection(step) case (:final label, :final content))
      '\n$label:\n$content',
    if (extractStepError(step) case final error?) '\nError:\n$error',
    if (extractStepApprovalReason(step) case final reason?)
      '\nWhy it was flagged:\n$reason',
    if (extractStepPromptOutcomeSection(step) case (
      :final label,
      :final content,
    ))
      '\n$label:\n$content'
    else if (extractStepResult(step) case final result?)
      _formatResultForCopy(result),
  ].join('\n');
}

_ToolCategory _classifyTool(String? toolName) {
  final name = _normalizeToolName(toolName);
  bool has(List<String> parts) => parts.any(name.contains);
  return switch (name) {
    'web_search' || 'search_web' => _ToolCategory.webSearch,
    'search_files' => _ToolCategory.searchFiles,
    'fetch_url' || 'read_url' => _ToolCategory.webRead,
    _ when has(const ['browse', 'http', 'web']) => _ToolCategory.webRead,
    _ when has(const ['calendar', 'event']) => _ToolCategory.calendar,
    _ when has(const ['cron', 'schedule']) => _ToolCategory.schedule,
    'terminal' || 'bash' || 'shell' => _ToolCategory.terminal,
    _ when has(const ['exec', 'process', 'run_command']) =>
      _ToolCategory.terminal,
    'read_file' => _ToolCategory.readFile,
    'patch' => _ToolCategory.editFile,
    _ when has(const ['file', 'read_', 'write_', 'edit_']) =>
      _ToolCategory.editFile,
    'session_search' => _ToolCategory.memory,
    _ when has(const ['memory']) => _ToolCategory.memory,
    'send_message' => _ToolCategory.sendMessage,
    clarifyToolName => _ToolCategory.clarify,
    approvalToolName => _ToolCategory.approval,
    _ when has(const ['image', 'vision', 'photo']) => _ToolCategory.image,
    _ when has(const ['search']) => _ToolCategory.webSearch,
    _ => _ToolCategory.other,
  };
}

String _formatScreenLook(ScreenLook look) => switch (look.status) {
  ActivityStepStatus.running => 'Looking at your screen',
  ActivityStepStatus.completed => 'Looked at ${look.app ?? 'your screen'}',
  ActivityStepStatus.failed => 'Couldn’t see your screen',
};

/// A look's own error text is advice for the model, not for the user.
String _describeLookFailure(Object? reason) => switch (reason) {
  'closed' || 'unavailable' =>
    'Hermes can only look while the assistant is open, or while its bubble is '
        'working on something you asked there. It can’t look at Apollo itself '
        'or a locked device, or if you turned this off in Settings.',
  'denied' =>
    'Apollo isn’t allowed to see your screen. You can change that in '
        'Settings, under Assistant.',
  'blocked' => 'This app hides its contents from screenshots.',
  'failed' || 'timed_out' =>
    'Your device couldn’t take the picture. Ask Hermes to try again.',
  _ => 'Hermes didn’t get to see your screen.',
};

ActivityStepInputSection? _singleArgumentInputSection(
  MapEntry<String, Object?> entry,
) {
  final key = entry.key.toLowerCase();
  final value = entry.value;
  if (value is String) {
    final label = switch (key) {
      'query' || 'q' => 'Query',
      'command' || 'cmd' => 'Command',
      'question' => 'Question',
      'url' => 'URL',
      'path' || 'file_path' => 'Path',
      _ => null,
    };
    return label == null ? null : (label: label, content: value.trim());
  }
  if (key != 'urls' || value is! List<Object?>) {
    return null;
  }
  final lines = _nonBlankStrings(value);
  if (lines.isEmpty) {
    return null;
  }
  return (label: 'URLs', content: lines.join('\n'));
}

List<Object?>? _extractResultList(Object? decoded) {
  if (decoded is List<Object?>) {
    return decoded;
  }
  if (decoded is! Map<String, Object?>) {
    return null;
  }
  for (final key in const ['results', 'items', 'entries', 'pages']) {
    if (decoded[key] case final List<Object?> list) {
      return list;
    }
  }
  return null;
}

int? _extractDeclaredTotal(Object? decoded) {
  if (decoded is! Map<String, Object?>) {
    return null;
  }
  for (final key in const ['total', 'total_results', 'count']) {
    if (decoded[key] case final int count when count >= 0) {
      return count;
    }
  }
  return null;
}

ActivityStepResultItem? _parseResultItem(Object? element) {
  if (element is! Map<String, Object?>) {
    return null;
  }
  final title = _firstNonEmptyString(element, const ['title', 'name', 'label']);
  if (title == null) {
    return null;
  }
  final href = _firstNonEmptyString(element, const ['url', 'link']);
  final destination = ExternalLinks.destination(href);
  final subtitle = destination == null
      ? _firstNonEmptyString(element, const [
          'host',
          'domain',
          'url',
          'link',
          'subtitle',
          'source',
        ])
      : href;
  return (
    title: title,
    subtitle: subtitle == null ? null : _extractHost(subtitle) ?? subtitle,
    destination: destination,
  );
}

String _formatResultForCopy(String rawResult) {
  final structured = extractStructuredResults(rawResult);
  if (structured == null) {
    return '\nResult:\n${formatPrettyJsonOrRaw(rawResult)}';
  }
  final resultLines = [
    for (final item in structured.items)
      if (item.subtitle case final subtitle?)
        '- ${item.title} ($subtitle)'
      else
        '- ${item.title}',
  ];
  return '\nResult (${structured.totalCount}):\n${resultLines.join('\n')}';
}

String _normalizeToolName(String? raw) {
  if (raw == null) {
    return '';
  }
  final trimmed = raw.trim().toLowerCase();
  if (trimmed.startsWith('mcp__')) {
    return trimmed.split('__').last;
  }
  return trimmed;
}

String? _humanizeToolName(String? raw) {
  final words = _normalizeToolName(raw)
      .split(RegExp(r'[_\-./]+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) {
    return null;
  }
  return words.join(' ');
}

String? _collapseWhitespace(String? raw) {
  if (raw == null) {
    return null;
  }
  final collapsed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  return collapsed.isEmpty ? null : collapsed;
}

Map<String, Object?>? _tryDecodeJsonMap(String? raw) {
  if (raw == null) {
    return null;
  }
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

String? _firstNonEmptyString(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    if (map[key] case final String value) {
      final collapsed = _collapseWhitespace(value);
      if (collapsed != null) {
        return collapsed;
      }
    }
  }
  return null;
}

String? _formatScalarValue(Object? value) {
  return switch (value) {
    final String text => _collapseWhitespace(text),
    final num number => '$number',
    final bool flag => '$flag',
    _ => null,
  };
}

List<String> _nonBlankStrings(List<Object?> items) => [
  for (final item in items)
    if (item is String && item.trim().isNotEmpty) item.trim(),
];

List<String> _argumentUrls(Map<String, Object?>? args) => switch (args) {
  {'urls': final List<Object?> urls} => _nonBlankStrings(urls),
  {'url': final String url} => _nonBlankStrings([url]),
  _ => const [],
};

String? _extractUrlSummary(Map<String, Object?>? args) {
  final urls = _argumentUrls(args);
  if (urls.isEmpty) {
    return null;
  }
  final first = _extractHost(urls.first) ?? urls.first;
  return urls.length == 1 ? first : '$first and ${urls.length - 1} more';
}

String _formatApprovalCompletedTitle(ActivityStep step) {
  final parsedResult = _tryDecodeJsonMap(step.result);
  final choice = _firstNonEmptyString(parsedResult ?? const {}, const [
    stepFieldChoice,
  ]);
  if (choice?.toLowerCase() == denyApprovalChoice) {
    return 'Denied command';
  }
  return 'Approved command';
}

String? _extractClarifySummaryDetail(ActivityStep step) {
  final questions = _extractClarifyQuestions(_tryDecodeJsonMap(step.arguments));
  final answers = _extractClarifyAnswers(step.result);
  final parts = [
    for (final (index, question) in questions.indexed)
      [question, ?answers.elementAtOrNull(index)].join(' '),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String? _extractApprovalSummaryDetail(ActivityStep step) {
  final command = _firstNonEmptyString(
    _tryDecodeJsonMap(step.arguments) ?? const {},
    const [stepFieldCommand],
  );
  final decision = _extractApprovalDecisionLabel(step.result);
  if (decision != null && command != null) {
    return '$decision · $command';
  }
  return command ?? decision;
}

/// Hermes asks several questions in one step. A step the app records for an
/// answer given here holds one.
List<String> _extractClarifyQuestions(Map<String, Object?>? args) =>
    switch (args) {
      {'questions': final List<Object?> questions} => [
        for (final item in questions)
          if (item case {stepFieldQuestion: final String question})
            ?_collapseWhitespace(question),
      ],
      {stepFieldQuestion: final String question} => [
        ?_collapseWhitespace(question),
      ],
      _ => const [],
    };

/// The answers in the order of [_extractClarifyQuestions].
List<String> _extractClarifyAnswers(String? rawResult) =>
    switch (_tryDecodeJsonMap(rawResult)) {
      {'responses': final List<Object?> responses} => [
        for (final response in responses) _formatClarifyResponse(response),
      ],
      {stepFieldAnswer: final String answer} => [?_collapseWhitespace(answer)],
      _ => const [],
    };

String _formatClarifyResponse(Object? response) =>
    switch (response) {
      {'user_response': final String answer} => _collapseWhitespace(answer),
      {'user_response': final List<Object?> answers} => _collapseWhitespace(
        answers.join(', '),
      ),
      {'status': 'skipped'} => skippedPromptAnswerLabel,
      _ => null,
    } ??
    unansweredPromptLabel;

String? _extractApprovalDecisionLabel(String? rawResult) =>
    _firstNonEmptyString(_tryDecodeJsonMap(rawResult) ?? const {}, const [
      stepFieldDecision,
    ]);

String? _extractHost(String candidate) {
  final uri = Uri.tryParse(candidate);
  if (uri == null || uri.host.isEmpty) {
    return null;
  }
  final host = uri.host;
  return host.startsWith('www.') ? host.substring(4) : host;
}
