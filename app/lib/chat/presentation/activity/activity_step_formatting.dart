import 'dart:convert';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/phone_action_formatting.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:flutter/foundation.dart';

const defaultLiveActivityLabel = 'Thinking';

enum ActivityStepIconKind {
  thought,
  search,
  web,
  calendar,
  terminal,
  file,
  memory,
  image,
  screen,
  question,
  tool,
}

enum _ToolCategory {
  webSearch,
  webRead,
  calendar,
  terminal,
  readFile,
  editFile,
  searchFiles,
  memory,
  sendMessage,
  schedule,
  clarify,
  approval,
  image,
  other,
}

@immutable
final class ActivityStepInputSection {
  const new({required this.label, required this.content});

  final String label;
  final String content;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ActivityStepInputSection &&
            other.label == label &&
            other.content == content);
  }

  @override
  int get hashCode => Object.hash(label, content);
}

@immutable
final class ActivityStepResultItem {
  const new({required this.title, this.subtitle, this.destination});

  final String title;
  final String? subtitle;
  final Uri? destination;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ActivityStepResultItem &&
            other.title == title &&
            other.subtitle == subtitle &&
            other.destination == destination);
  }

  @override
  int get hashCode => Object.hash(title, subtitle, destination);
}

@immutable
final class ActivityStepStructuredResults {
  new({required List<ActivityStepResultItem> items, this.totalCount})
    : items = List<ActivityStepResultItem>.unmodifiable(items);

  final List<ActivityStepResultItem> items;
  final int? totalCount;

  int get displayCount => totalCount ?? items.length;
}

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
  for (var i = steps.length - 1; i >= 0; i--) {
    if (steps[i].status == ActivityStepStatus.running) {
      return steps[i];
    }
  }
  return steps.lastOrNull;
}

ScreenLook? resolveScreenLook(ActivityStep step) {
  if (step.toolName != lookAtScreenToolName) return null;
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

PhoneStep? resolvePhoneStep(ActivityStep step) {
  if (!isPhoneControlTool(step.toolName)) return null;
  return describePhoneStep(
    toolName: step.toolName,
    status: step.status,
    arguments: _tryDecodeJsonMap(step.arguments) ?? const {},
    result: _tryDecodeJsonMap(step.result) ?? const {},
  );
}

bool _usesPhone(ActivityStep step) =>
    step.toolName == lookAtScreenToolName || isPhoneControlTool(step.toolName);

ActivityStepStatus resolveActivityStepStatus(ActivityStep step) =>
    resolveScreenLook(step)?.status ??
    resolvePhoneStep(step)?.status ??
    step.status;

ActivityStepIconKind resolveActivityStepIconKind(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return ActivityStepIconKind.thought;
  }
  if (resolveScreenLook(step) != null || isPhoneControlTool(step.toolName)) {
    return ActivityStepIconKind.screen;
  }
  return switch (_classifyTool(step.toolName)) {
    _ToolCategory.webSearch ||
    _ToolCategory.searchFiles => ActivityStepIconKind.search,
    _ToolCategory.webRead => ActivityStepIconKind.web,
    _ToolCategory.calendar ||
    _ToolCategory.schedule => ActivityStepIconKind.calendar,
    _ToolCategory.terminal ||
    _ToolCategory.approval => ActivityStepIconKind.terminal,
    _ToolCategory.readFile ||
    _ToolCategory.editFile => ActivityStepIconKind.file,
    _ToolCategory.memory => ActivityStepIconKind.memory,
    _ToolCategory.image => ActivityStepIconKind.image,
    _ToolCategory.clarify => ActivityStepIconKind.question,
    _ToolCategory.sendMessage ||
    _ToolCategory.other => ActivityStepIconKind.tool,
  };
}

ActivityStepIconKind resolveActivePromptIconKind(ChatActivePrompt prompt) {
  return switch (prompt.kind) {
    ChatPromptKind.question => ActivityStepIconKind.question,
    ChatPromptKind.approval => ActivityStepIconKind.terminal,
    ChatPromptKind.modelPicker ||
    ChatPromptKind.choicePicker ||
    ChatPromptKind.slashConfirm => ActivityStepIconKind.tool,
  };
}

String formatActivePromptLiveLabel(ChatActivePrompt prompt) =>
    prompt.kind.waitingLabel;

String formatCompletedActivitySummary(List<ActivityStep> steps) {
  final count = steps.length;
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
  if (resolvePhoneStep(step) case final phone?) return phone.title;

  final parsedArgs = _tryDecodeJsonMap(step.arguments);
  final detail = extractStepSummaryDetail(step);

  return switch (_classifyTool(step.toolName)) {
    _ToolCategory.webSearch =>
      detail == null ? 'Searching the web' : 'Searching the web for $detail',
    _ToolCategory.webRead => switch (_extractUrlSummary(parsedArgs)) {
      final hostLabel? => 'Reading $hostLabel',
      null => 'Reading web page',
    },
    _ToolCategory.calendar => 'Checking your calendar',
    _ToolCategory.terminal =>
      detail == null ? 'Running command' : 'Running $detail',
    _ToolCategory.readFile =>
      detail == null ? 'Reading file' : 'Reading $detail',
    _ToolCategory.editFile =>
      detail == null ? 'Editing file' : 'Editing $detail',
    _ToolCategory.searchFiles =>
      detail == null ? 'Searching files' : 'Searching files for $detail',
    _ToolCategory.memory => 'Checking memory',
    _ToolCategory.sendMessage => 'Sending message',
    _ToolCategory.schedule => 'Updating schedule',
    _ToolCategory.clarify => waitingForAnswerActivityLabel,
    _ToolCategory.approval => waitingForApprovalActivityLabel,
    _ToolCategory.image || _ToolCategory.other => _formatFallbackLiveLabel(
      toolName: step.toolName,
      detail: detail,
    ),
  };
}

String formatCompletedStepTitle(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return step.status == ActivityStepStatus.running
        ? defaultLiveActivityLabel
        : 'Thought';
  }
  if (resolveScreenLook(step) case final look?) return _formatScreenLook(look);
  if (resolvePhoneStep(step) case final phone?) return phone.title;
  final parsedArgs = _tryDecodeJsonMap(step.arguments);

  return switch (_classifyTool(step.toolName)) {
    _ToolCategory.webSearch => 'Searched the web',
    _ToolCategory.webRead => switch (_countArgumentUrls(parsedArgs)) {
      final urlCount when urlCount > 1 => 'Read $urlCount pages',
      _ => 'Read web page',
    },
    _ToolCategory.calendar => 'Checked your calendar',
    _ToolCategory.terminal => 'Ran command',
    _ToolCategory.readFile => 'Read file',
    _ToolCategory.editFile => 'Edited file',
    _ToolCategory.searchFiles => 'Searched files',
    _ToolCategory.memory => 'Checked memory',
    _ToolCategory.sendMessage => 'Sent message',
    _ToolCategory.schedule => 'Updated schedule',
    _ToolCategory.clarify => 'Asked you',
    _ToolCategory.approval => _formatApprovalCompletedTitle(step),
    _ToolCategory.image ||
    _ToolCategory.other => _formatFallbackCompletedTitle(step.toolName),
  };
}

String? extractStepSummaryDetail(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return _collapseWhitespace(step.text);
  }
  if (_usesPhone(step)) return null;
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
  if (!hasNonEmptyText(rawArgs)) {
    return null;
  }
  final parsedMap = _tryDecodeJsonMap(rawArgs);
  if (parsedMap == null) {
    return _collapseWhitespace(rawArgs);
  }
  final urlSummary = _extractUrlSummary(parsedMap);
  if (urlSummary != null) {
    return urlSummary;
  }
  for (final key in const [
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
  ]) {
    final value = _formatScalarValue(parsedMap[key]);
    if (value != null) {
      return value;
    }
  }
  for (final entry in parsedMap.entries) {
    final value = _formatScalarValue(entry.value);
    if (value != null) {
      return value;
    }
  }
  return null;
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
  final parts = <String>[];
  if (step.kind == ActivityStepKind.tool && hasNonEmptyText(step.toolName)) {
    parts.add(step.toolName!.trim());
  }
  final status = resolveActivityStepStatus(step);
  if (status == ActivityStepStatus.running) {
    parts.add('running');
  } else if (status == ActivityStepStatus.failed) {
    parts.add('failed');
  }
  final duration = formatStepDuration(step.durationMs);
  if (duration != null) {
    parts.add(duration);
  }
  return parts.join(' · ');
}

String? extractStepError(ActivityStep step) {
  if (_usesPhone(step)) {
    return resolveScreenLook(step)?.error ?? resolvePhoneStep(step)?.error;
  }
  return hasNonEmptyText(step.error) ? step.error!.trim() : null;
}

/// The result text worth showing. The title says all there is to a phone step.
String? extractStepResult(ActivityStep step) =>
    !_usesPhone(step) && hasNonEmptyText(step.result) ? step.result : null;

ActivityStepInputSection? extractStepInputSection(ActivityStep step) {
  if (_usesPhone(step)) return null;
  final rawArgs = step.arguments?.trim();
  if (!hasNonEmptyText(rawArgs)) {
    return null;
  }
  final parsedMap = _tryDecodeJsonMap(rawArgs);
  if (parsedMap == null) {
    return ActivityStepInputSection(label: 'Input', content: rawArgs!);
  }
  if (parsedMap.length == 1) {
    final single = _singleArgumentInputSection(parsedMap.entries.first);
    if (single != null) {
      return single;
    }
  }
  final categorySection = switch (_classifyTool(step.toolName)) {
    _ToolCategory.webSearch => switch (_firstNonEmptyString(parsedMap, const [
      'query',
    ])) {
      final query? => ActivityStepInputSection(label: 'Query', content: query),
      null => null,
    },
    _ToolCategory.clarify => switch (_extractClarifyQuestion(parsedMap)) {
      final question? => ActivityStepInputSection(
        label: 'Question',
        content: question,
      ),
      null => null,
    },
    _ToolCategory.approval => switch (_firstNonEmptyString(parsedMap, const [
      stepFieldCommand,
      'cmd',
    ])) {
      final command? => ActivityStepInputSection(
        label: 'Command',
        content: command,
      ),
      null => null,
    },
    _ => null,
  };
  return categorySection ??
      ActivityStepInputSection(
        label: 'Input',
        content: formatPrettyJsonOrRaw(rawArgs!),
      );
}

ActivityStepInputSection? extractStepPromptOutcomeSection(ActivityStep step) {
  return switch (_classifyTool(step.toolName)) {
    _ToolCategory.clarify => switch (_extractClarifyAnswer(step.result)) {
      final answer? => ActivityStepInputSection(
        label: 'Answer',
        content: answer,
      ),
      null => null,
    },
    _ToolCategory.approval => switch (_extractApprovalDecisionLabel(
      step.result,
    )) {
      final decision? => ActivityStepInputSection(
        label: 'Decision',
        content: decision,
      ),
      null => null,
    },
    _ => null,
  };
}

String? extractStepApprovalReason(ActivityStep step) {
  if (_classifyTool(step.toolName) != _ToolCategory.approval) {
    return null;
  }
  final parsedArgs = _tryDecodeJsonMap(step.arguments);
  if (parsedArgs == null) {
    return null;
  }
  return _firstNonEmptyString(parsedArgs, const [stepFieldReason]);
}

ActivityStepStructuredResults? extractStructuredResults(String? rawResult) {
  if (!hasNonEmptyText(rawResult)) {
    return null;
  }
  Object? decoded;
  try {
    decoded = jsonDecode(rawResult!);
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

  final visibleItems = items.length > _maxDisplayedResultItems
      ? items.sublist(0, _maxDisplayedResultItems)
      : items;
  final declaredTotal = _extractDeclaredTotal(decoded);
  final total = declaredTotal ?? items.length;
  return ActivityStepStructuredResults(
    items: visibleItems,
    totalCount: total < items.length ? items.length : total,
  );
}

List<String> splitThoughtParagraphs(String? text) {
  if (!hasNonEmptyText(text)) {
    return const [];
  }
  return text!
      .trim()
      .split(RegExp(r'\r?\n\s*\r?\n'))
      .map((paragraph) => paragraph.trim())
      .where((paragraph) => paragraph.isNotEmpty)
      .toList(growable: false);
}

String formatPrettyJsonOrRaw(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return raw;
  }
  try {
    final decoded = jsonDecode(trimmed);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } on FormatException {
    return raw;
  }
}

String buildStepCopyPayload(ActivityStep step) {
  if (step.kind == ActivityStepKind.thought) {
    return step.text?.trim() ?? '';
  }

  final lines = <String>[formatCompletedStepTitle(step)];
  final subtitle = formatStepDetailSubtitle(step);
  if (subtitle.isNotEmpty) {
    lines.add(subtitle);
  }
  final input = extractStepInputSection(step);
  if (input != null) {
    lines.add('\n${input.label}:\n${input.content}');
  }
  if (extractStepError(step) case final error?) {
    lines.add('\nError:\n$error');
  }
  final reason = extractStepApprovalReason(step);
  if (reason != null) {
    lines.add('\nWhy it was flagged:\n$reason');
  }
  final outcome = extractStepPromptOutcomeSection(step);
  if (outcome != null) {
    lines.add('\n${outcome.label}:\n${outcome.content}');
  } else if (extractStepResult(step) case final result?) {
    lines.add(_formatResultForCopy(result));
  }
  return lines.join('\n');
}

_ToolCategory _classifyTool(String? toolName) {
  final normalized = _normalizeToolName(toolName);
  if (normalized.isEmpty) {
    return _ToolCategory.other;
  }
  if (normalized == 'web_search' || normalized == 'search_web') {
    return _ToolCategory.webSearch;
  }
  if (normalized == 'search_files') {
    return _ToolCategory.searchFiles;
  }
  if (normalized == 'fetch_url' ||
      normalized == 'read_url' ||
      _matchesAny(normalized, const ['browse', 'http', 'web'])) {
    return _ToolCategory.webRead;
  }
  if (normalized.contains('calendar') || normalized.contains('event')) {
    return _ToolCategory.calendar;
  }
  if (normalized.contains('cron') || normalized.contains('schedule')) {
    return _ToolCategory.schedule;
  }
  if (normalized == 'terminal' ||
      normalized == 'bash' ||
      normalized == 'shell' ||
      _matchesAny(normalized, const ['exec', 'process', 'run_command'])) {
    return _ToolCategory.terminal;
  }
  if (normalized == 'read_file') {
    return _ToolCategory.readFile;
  }
  if (normalized == 'patch' ||
      _matchesAny(normalized, const ['file', 'read_', 'write_', 'edit_'])) {
    return _ToolCategory.editFile;
  }
  if (normalized == 'session_search' || normalized.contains('memory')) {
    return _ToolCategory.memory;
  }
  if (normalized == 'send_message') {
    return _ToolCategory.sendMessage;
  }
  if (normalized == clarifyToolName) {
    return _ToolCategory.clarify;
  }
  if (normalized == approvalToolName) {
    return _ToolCategory.approval;
  }
  if (_matchesAny(normalized, const ['image', 'vision', 'photo'])) {
    return _ToolCategory.image;
  }
  if (normalized.contains('search')) {
    return _ToolCategory.webSearch;
  }
  return _ToolCategory.other;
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
        'or a locked phone, or if you turned this off in Settings.',
  'denied' =>
    'Apollo isn’t allowed to see your screen. You can change that in '
        'Settings, under Assistant.',
  'blocked' => 'This app hides its contents from screenshots.',
  'failed' || 'timed_out' =>
    'Your phone couldn’t take the picture. Ask Hermes to try again.',
  _ => 'Hermes didn’t get to see your screen.',
};

String _formatFallbackLiveLabel({
  required String? toolName,
  required String? detail,
}) {
  final humanized = _humanizeToolName(toolName);
  if (humanized == null) {
    return 'Working';
  }
  return detail == null ? 'Running $humanized' : 'Running $humanized · $detail';
}

String _formatFallbackCompletedTitle(String? toolName) {
  final humanized = _humanizeToolName(toolName);
  if (humanized == null) {
    return 'Used tool';
  }
  return '${humanized[0].toUpperCase()}${humanized.substring(1)}';
}

ActivityStepInputSection? _singleArgumentInputSection(
  MapEntry<String, Object?> entry,
) {
  final key = entry.key.toLowerCase();
  final value = entry.value;
  if (value is String) {
    final trimmed = value.trim();
    return switch (key) {
      'query' ||
      'q' => ActivityStepInputSection(label: 'Query', content: trimmed),
      'command' ||
      'cmd' => ActivityStepInputSection(label: 'Command', content: trimmed),
      'question' => ActivityStepInputSection(
        label: 'Question',
        content: trimmed,
      ),
      'url' => ActivityStepInputSection(label: 'URL', content: trimmed),
      'path' ||
      'file_path' => ActivityStepInputSection(label: 'Path', content: trimmed),
      _ => null,
    };
  }
  if (key != 'urls' || value is! List<Object?>) {
    return null;
  }
  final lines = [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ];
  if (lines.isEmpty) {
    return null;
  }
  return ActivityStepInputSection(label: 'URLs', content: lines.join('\n'));
}

List<Object?>? _extractResultList(Object? decoded) {
  if (decoded is List<Object?>) {
    return decoded;
  }
  if (decoded is! Map<Object?, Object?>) {
    return null;
  }
  final map = _castStringKeyMap(decoded);
  for (final key in const ['results', 'items', 'entries', 'pages']) {
    if (map[key] case final List<Object?> list) {
      return list;
    }
  }
  return null;
}

int? _extractDeclaredTotal(Object? decoded) {
  if (decoded is! Map<Object?, Object?>) {
    return null;
  }
  final map = _castStringKeyMap(decoded);
  for (final key in const ['total', 'total_results', 'count']) {
    if (map[key] case final int count when count >= 0) {
      return count;
    }
  }
  return null;
}

ActivityStepResultItem? _parseResultItem(Object? element) {
  if (element is! Map<Object?, Object?>) {
    return null;
  }
  final map = _castStringKeyMap(element);
  final title = _firstNonEmptyString(map, const ['title', 'name', 'label']);
  if (title == null) {
    return null;
  }
  final href = _firstNonEmptyString(map, const ['url', 'link']);
  final destination = ExternalLinks.destination(href);
  final subtitle = destination == null
      ? _firstNonEmptyString(map, const [
          'host',
          'domain',
          'url',
          'link',
          'subtitle',
          'source',
        ])
      : href;
  return ActivityStepResultItem(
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
  return '\nResult (${structured.displayCount}):\n${resultLines.join('\n')}';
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

bool _matchesAny(String value, List<String> needles) {
  for (final needle in needles) {
    if (value.contains(needle)) {
      return true;
    }
  }
  return false;
}

String? _humanizeToolName(String? raw) {
  final normalized = _normalizeToolName(raw);
  if (normalized.isEmpty) {
    return null;
  }
  final words = normalized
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
  if (!hasNonEmptyText(raw)) {
    return null;
  }
  try {
    final decoded = jsonDecode(raw!);
    if (decoded is Map<Object?, Object?>) {
      return _castStringKeyMap(decoded);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Map<String, Object?> _castStringKeyMap(Map<Object?, Object?> raw) {
  return <String, Object?>{
    for (final entry in raw.entries)
      if (entry.key case final String key) key: entry.value,
  };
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

int _countArgumentUrls(Map<String, Object?>? args) {
  if (args == null) {
    return 0;
  }
  if (args['urls'] case final List<Object?> urls) {
    return urls.whereType<String>().where((u) => u.trim().isNotEmpty).length;
  }
  if (args['url'] case final String url when url.trim().isNotEmpty) {
    return 1;
  }
  return 0;
}

String? _extractUrlSummary(Map<String, Object?>? args) {
  if (args == null) {
    return null;
  }
  if (args['urls'] case final List<Object?> urls) {
    final nonEmpty = [
      for (final item in urls)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    if (nonEmpty.isEmpty) {
      return null;
    }
    final firstLabel = _extractHost(nonEmpty.first) ?? nonEmpty.first;
    if (nonEmpty.length == 1) {
      return firstLabel;
    }
    return '$firstLabel and ${nonEmpty.length - 1} more';
  }
  if (args['url'] case final String url when url.trim().isNotEmpty) {
    return _extractHost(url.trim()) ?? url.trim();
  }
  return null;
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
  final parsedArgs = _tryDecodeJsonMap(step.arguments);
  final question = parsedArgs == null
      ? _collapseWhitespace(step.arguments)
      : _extractClarifyQuestion(parsedArgs);
  final answer = _extractClarifyAnswer(step.result);
  if (question != null && answer != null) {
    return '$question $answer';
  }
  return question ?? answer;
}

String? _extractApprovalSummaryDetail(ActivityStep step) {
  final parsedArgs = _tryDecodeJsonMap(step.arguments);
  final command = parsedArgs == null
      ? _collapseWhitespace(step.arguments)
      : _firstNonEmptyString(parsedArgs, const [stepFieldCommand, 'cmd']);
  final decision = _extractApprovalDecisionLabel(step.result);
  if (decision != null && command != null) {
    return '$decision · $command';
  }
  return command ?? decision;
}

String? _extractClarifyQuestion(Map<String, Object?> args) {
  final direct = _firstNonEmptyString(args, const [
    stepFieldQuestion,
    'prompt',
  ]);
  if (direct != null) {
    return direct;
  }
  if (args['questions'] case final List<Object?> questions) {
    for (final item in questions) {
      final nested = _extractQuestionEntry(item);
      if (nested != null) {
        return nested;
      }
    }
  }
  return null;
}

String? _extractQuestionEntry(Object? item) {
  if (item is! Map<Object?, Object?>) {
    return null;
  }
  return _firstNonEmptyString(_castStringKeyMap(item), const [
    stepFieldQuestion,
    'prompt',
  ]);
}

String? _extractClarifyAnswer(String? rawResult) {
  if (!hasNonEmptyText(rawResult)) {
    return null;
  }
  final parsed = _tryDecodeJsonMap(rawResult);
  if (parsed == null) {
    return _collapseWhitespace(rawResult);
  }
  if (parsed[stepFieldSkipped] == true) {
    return skippedPromptAnswerLabel;
  }
  final direct = _firstNonEmptyString(parsed, const [
    stepFieldAnswer,
    'user_response',
    'response',
  ]);
  if (direct != null) {
    return direct;
  }
  if (parsed[stepFieldChoices] case final List<Object?> choices) {
    final labels = [for (final item in choices) ?_formatScalarValue(item)];
    if (labels.isNotEmpty) {
      return labels.join(', ');
    }
  }
  if (parsed['answers'] case final List<Object?> answers) {
    final parts = [for (final item in answers) ?_extractAnswerEntry(item)];
    if (parts.isNotEmpty) {
      return parts.join(', ');
    }
  }
  return null;
}

String? _extractAnswerEntry(Object? item) {
  if (item is Map<Object?, Object?>) {
    return _firstNonEmptyString(_castStringKeyMap(item), const [
      stepFieldAnswer,
      'response',
      'user_response',
    ]);
  }
  return _formatScalarValue(item);
}

String? _extractApprovalDecisionLabel(String? rawResult) {
  final parsed = _tryDecodeJsonMap(rawResult);
  if (parsed == null) {
    return _collapseWhitespace(rawResult);
  }
  return _firstNonEmptyString(parsed, const [
    stepFieldDecision,
    'label',
    stepFieldChoice,
  ]);
}

String? _extractHost(String candidate) {
  final uri = Uri.tryParse(candidate);
  if (uri == null || uri.host.isEmpty) {
    return null;
  }
  final host = uri.host;
  return host.startsWith('www.') ? host.substring(4) : host;
}
