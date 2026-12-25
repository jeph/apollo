// Generated code. Do not edit manually.
// Regenerate with `cd app && dart run tool/generate_wire_types.dart`.
import 'dart:typed_data';

final class AckParams {
  AckParams({required this.eventId, this.isSeen});

  final String eventId;
  final bool? isSeen;

  factory AckParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any((key) => !const {'event_id', 'is_seen'}.contains(key)))
      throw const FormatException('Unexpected field in AckParams');
    return AckParams(
      eventId: json['event_id'] as String,
      isSeen: json['is_seen'] == null ? null : json['is_seen'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'event_id': eventId,
    if (isSeen != null) 'is_seen': isSeen,
  };
}

final class AckResult {
  AckResult({required this.ok});

  final bool ok;

  factory AckResult.fromJson(Map<String, dynamic> json) {
    return AckResult(ok: json['ok'] as bool);
  }

  Map<String, dynamic> toJson() => {'ok': ok};
}

final class ActivityEventParams {
  ActivityEventParams({required this.steps});

  final List<StepEventParams> steps;

  factory ActivityEventParams.fromJson(Map<String, dynamic> json) {
    return ActivityEventParams(
      steps: [
        for (final item in json['steps'] as List<dynamic>)
          StepEventParams.fromJson(item),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'steps': steps.map((item) => item.toJson()).toList(growable: false),
  };
}

final class ActivityStepWire {
  ActivityStepWire({
    required this.arguments,
    required this.durationMs,
    required this.error,
    required this.kind,
    required this.result,
    required this.status,
    required this.stepId,
    required this.text,
    required this.timestampMs,
    required this.toolName,
  });

  final String? arguments;
  final int? durationMs;
  final String? error;
  final WireStepKind kind;
  final String? result;
  final WireStepStatus status;
  final String stepId;
  final String? text;
  final int timestampMs;
  final String? toolName;

  factory ActivityStepWire.fromJson(Map<String, dynamic> json) {
    return ActivityStepWire(
      arguments: json['arguments'] == null ? null : json['arguments'] as String,
      durationMs: json['duration_ms'] == null
          ? null
          : json['duration_ms'] as int,
      error: json['error'] == null ? null : json['error'] as String,
      kind: WireStepKind.fromJson(json['kind']),
      result: json['result'] == null ? null : json['result'] as String,
      status: WireStepStatus.fromJson(json['status']),
      stepId: json['step_id'] as String,
      text: json['text'] == null ? null : json['text'] as String,
      timestampMs: json['timestamp_ms'] as int,
      toolName: json['tool_name'] == null ? null : json['tool_name'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'arguments': arguments,
    'duration_ms': durationMs,
    'error': error,
    'kind': kind.toJson(),
    'result': result,
    'status': status.toJson(),
    'step_id': stepId,
    'text': text,
    'timestamp_ms': timestampMs,
    'tool_name': toolName,
  };
}

final class AddSpokenLinesParams {
  AddSpokenLinesParams({required this.conversationId, required this.lines});

  final String conversationId;
  final List<SpokenLineWire> lines;

  factory AddSpokenLinesParams.fromJson(Map<String, dynamic> json) {
    return AddSpokenLinesParams(
      conversationId: json['conversation_id'] as String,
      lines: [
        for (final item in json['lines'] as List<dynamic>)
          SpokenLineWire.fromJson(item),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'lines': lines.map((item) => item.toJson()).toList(growable: false),
  };
}

final class AddSpokenLinesResult {
  AddSpokenLinesResult({required this.added});

  final bool added;

  factory AddSpokenLinesResult.fromJson(Map<String, dynamic> json) {
    return AddSpokenLinesResult(added: json['added'] as bool);
  }

  Map<String, dynamic> toJson() => {'added': added};
}

final class ApprovalActionWire {
  ApprovalActionWire({
    required this.choice,
    required this.label,
    required this.style,
  });

  final String choice;
  final String label;
  final WirePromptActionStyle style;

  factory ApprovalActionWire.fromJson(Map<String, dynamic> json) {
    return ApprovalActionWire(
      choice: json['choice'] as String,
      label: json['label'] as String,
      style: WirePromptActionStyle.fromJson(json['style']),
    );
  }

  Map<String, dynamic> toJson() => {
    'choice': choice,
    'label': label,
    'style': style.toJson(),
  };
}

final class ApprovalPromptWire {
  ApprovalPromptWire({
    required this.actions,
    required this.command,
    required this.reason,
    required this.smartDenied,
    required this.timeoutSeconds,
  });

  final List<ApprovalActionWire> actions;
  final String command;
  final String? reason;
  final bool smartDenied;
  final int? timeoutSeconds;

  factory ApprovalPromptWire.fromJson(Map<String, dynamic> json) {
    return ApprovalPromptWire(
      actions: [
        for (final item in json['actions'] as List<dynamic>)
          ApprovalActionWire.fromJson(item),
      ],
      command: json['command'] as String,
      reason: json['reason'] == null ? null : json['reason'] as String,
      smartDenied: json['smart_denied'] as bool,
      timeoutSeconds: json['timeout_seconds'] == null
          ? null
          : json['timeout_seconds'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'actions': actions.map((item) => item.toJson()).toList(growable: false),
    'command': command,
    'reason': reason,
    'smart_denied': smartDenied,
    'timeout_seconds': timeoutSeconds,
  };
}

final class AttachmentWire {
  AttachmentWire({
    required this.id,
    this.inlineImage,
    required this.mimeType,
    required this.name,
    required this.sizeBytes,
  });

  final String id;
  final bool? inlineImage;
  final String mimeType;
  final String name;
  final int sizeBytes;

  factory AttachmentWire.fromJson(Map<String, dynamic> json) {
    return AttachmentWire(
      id: json['id'] as String,
      inlineImage: json['inline_image'] == null
          ? null
          : json['inline_image'] as bool,
      mimeType: json['mime_type'] as String,
      name: json['name'] as String,
      sizeBytes: json['size_bytes'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (inlineImage == true) 'inline_image': inlineImage,
    'mime_type': mimeType,
    'name': name,
    'size_bytes': sizeBytes,
  };
}

final class BeginPushParams {
  BeginPushParams({required this.fid, required this.requestId});

  final String fid;
  final String requestId;

  factory BeginPushParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any((key) => !const {'fid', 'request_id'}.contains(key)))
      throw const FormatException('Unexpected field in BeginPushParams');
    return BeginPushParams(
      fid: json['fid'] as String,
      requestId: json['request_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'fid': fid, 'request_id': requestId};
}

final class BeginPushResult {
  BeginPushResult({required this.authorized});

  final bool authorized;

  factory BeginPushResult.fromJson(Map<String, dynamic> json) {
    return BeginPushResult(authorized: json['authorized'] as bool);
  }

  Map<String, dynamic> toJson() => {'authorized': authorized};
}

final class CancelQueuedParams {
  CancelQueuedParams({
    required this.clientMessageId,
    required this.conversationId,
  });

  final String clientMessageId;
  final String conversationId;

  factory CancelQueuedParams.fromJson(Map<String, dynamic> json) {
    return CancelQueuedParams(
      clientMessageId: json['client_message_id'] as String,
      conversationId: json['conversation_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
  };
}

final class CancelQueuedResult {
  CancelQueuedResult({required this.cancelled});

  final bool cancelled;

  factory CancelQueuedResult.fromJson(Map<String, dynamic> json) {
    return CancelQueuedResult(cancelled: json['cancelled'] as bool);
  }

  Map<String, dynamic> toJson() => {'cancelled': cancelled};
}

final class CheckTellingParams {
  CheckTellingParams({this.isSummary, required this.said, required this.text});

  final bool? isSummary;
  final List<SaidLineWire> said;
  final String text;

  factory CheckTellingParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {'is_summary', 'said', 'text'}.contains(key),
    ))
      throw const FormatException('Unexpected field in CheckTellingParams');
    return CheckTellingParams(
      isSummary: json['is_summary'] == null ? null : json['is_summary'] as bool,
      said: [
        for (final item in json['said'] as List<dynamic>)
          SaidLineWire.fromJson(item),
      ],
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (isSummary == true) 'is_summary': isSummary,
    'said': said.map((item) => item.toJson()).toList(growable: false),
    'text': text,
  };
}

final class CheckTellingResult {
  CheckTellingResult({required this.isTold});

  final bool isTold;

  factory CheckTellingResult.fromJson(Map<String, dynamic> json) {
    return CheckTellingResult(isTold: json['is_told'] as bool);
  }

  Map<String, dynamic> toJson() => {'is_told': isTold};
}

final class ChoicePickerOptionWire {
  ChoicePickerOptionWire({
    required this.isCurrent,
    required this.label,
    required this.value,
  });

  final bool isCurrent;
  final String label;
  final String value;

  factory ChoicePickerOptionWire.fromJson(Map<String, dynamic> json) {
    return ChoicePickerOptionWire(
      isCurrent: json['is_current'] as bool,
      label: json['label'] as String,
      value: json['value'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'is_current': isCurrent,
    'label': label,
    'value': value,
  };
}

final class ChoicePickerPromptWire {
  ChoicePickerPromptWire({
    required this.allowCancel,
    required this.choices,
    required this.isOffer,
    required this.subtitle,
    required this.timeoutSeconds,
    required this.title,
  });

  final bool allowCancel;
  final List<ChoicePickerOptionWire> choices;
  final bool isOffer;
  final String? subtitle;
  final int? timeoutSeconds;
  final String title;

  factory ChoicePickerPromptWire.fromJson(Map<String, dynamic> json) {
    return ChoicePickerPromptWire(
      allowCancel: json['allow_cancel'] as bool,
      choices: [
        for (final item in json['choices'] as List<dynamic>)
          ChoicePickerOptionWire.fromJson(item),
      ],
      isOffer: json['is_offer'] as bool,
      subtitle: json['subtitle'] == null ? null : json['subtitle'] as String,
      timeoutSeconds: json['timeout_seconds'] == null
          ? null
          : json['timeout_seconds'] as int,
      title: json['title'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'allow_cancel': allowCancel,
    'choices': choices.map((item) => item.toJson()).toList(growable: false),
    'is_offer': isOffer,
    'subtitle': subtitle,
    'timeout_seconds': timeoutSeconds,
    'title': title,
  };
}

final class ClearPushParams {
  ClearPushParams();

  factory ClearPushParams.fromJson(Map<String, dynamic> json) {
    if (json.isNotEmpty)
      throw const FormatException('Unexpected field in ClearPushParams');
    return ClearPushParams();
  }

  Map<String, dynamic> toJson() => {};
}

final class ClearPushResult {
  ClearPushResult();

  factory ClearPushResult.fromJson(Map<String, dynamic> json) {
    if (json.isNotEmpty)
      throw const FormatException('Unexpected field in ClearPushResult');
    return ClearPushResult();
  }

  Map<String, dynamic> toJson() => {};
}

final class CommandsParams {
  CommandsParams();

  factory CommandsParams.fromJson(Map<String, dynamic> json) {
    return CommandsParams();
  }

  Map<String, dynamic> toJson() => {};
}

final class CommandsResult {
  CommandsResult({required this.commands});

  final List<SlashCommandWire> commands;

  factory CommandsResult.fromJson(Map<String, dynamic> json) {
    return CommandsResult(
      commands: [
        for (final item in json['commands'] as List<dynamic>)
          SlashCommandWire.fromJson(item),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'commands': commands.map((item) => item.toJson()).toList(growable: false),
  };
}

final class CompletedActivityWire {
  CompletedActivityWire({required this.steps});

  final List<ActivityStepWire> steps;

  factory CompletedActivityWire.fromJson(Map<String, dynamic> json) {
    return CompletedActivityWire(
      steps: [
        for (final item in json['steps'] as List<dynamic>)
          ActivityStepWire.fromJson(item),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'steps': steps.map((item) => item.toJson()).toList(growable: false),
  };
}

final class ConfirmPushParams {
  ConfirmPushParams({
    required this.challenge,
    required this.fid,
    required this.requestId,
  });

  final String challenge;
  final String fid;
  final String requestId;

  factory ConfirmPushParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {'challenge', 'fid', 'request_id'}.contains(key),
    ))
      throw const FormatException('Unexpected field in ConfirmPushParams');
    return ConfirmPushParams(
      challenge: json['challenge'] as String,
      fid: json['fid'] as String,
      requestId: json['request_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'challenge': challenge,
    'fid': fid,
    'request_id': requestId,
  };
}

final class ConfirmPushResult {
  ConfirmPushResult();

  factory ConfirmPushResult.fromJson(Map<String, dynamic> json) {
    if (json.isNotEmpty)
      throw const FormatException('Unexpected field in ConfirmPushResult');
    return ConfirmPushResult();
  }

  Map<String, dynamic> toJson() => {};
}

final class ConversationEventParams {
  ConversationEventParams({
    required this.action,
    required this.conversationId,
    required this.createdAtMs,
    this.emoji,
    required this.latestMessageId,
    required this.timestampMs,
    required this.title,
    required this.titleSource,
    required this.updatedAtMs,
  });

  final WireConversationAction action;
  final String conversationId;
  final int? createdAtMs;
  final String? emoji;
  final int? latestMessageId;
  final int timestampMs;
  final String? title;
  final WireTitleSource? titleSource;
  final int? updatedAtMs;

  factory ConversationEventParams.fromJson(Map<String, dynamic> json) {
    return ConversationEventParams(
      action: WireConversationAction.fromJson(json['action']),
      conversationId: json['conversation_id'] as String,
      createdAtMs: json['created_at_ms'] == null
          ? null
          : json['created_at_ms'] as int,
      emoji: json['emoji'] == null ? null : json['emoji'] as String,
      latestMessageId: json['latest_message_id'] == null
          ? null
          : json['latest_message_id'] as int,
      timestampMs: json['timestamp_ms'] as int,
      title: json['title'] == null ? null : json['title'] as String,
      titleSource: json['title_source'] == null
          ? null
          : WireTitleSource.fromJson(json['title_source']),
      updatedAtMs: json['updated_at_ms'] == null
          ? null
          : json['updated_at_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'action': action.toJson(),
    'conversation_id': conversationId,
    'created_at_ms': createdAtMs,
    if (emoji != null) 'emoji': emoji,
    'latest_message_id': latestMessageId,
    'timestamp_ms': timestampMs,
    'title': title,
    'title_source': titleSource?.toJson(),
    'updated_at_ms': updatedAtMs,
  };
}

final class ConversationMatchWire {
  ConversationMatchWire({
    required this.conversationId,
    required this.matchCount,
    required this.messageId,
    required this.role,
    required this.snippet,
    required this.timestampMs,
  });

  final String conversationId;
  final int matchCount;
  final int messageId;
  final WireMessageRole role;
  final List<SnippetPartWire> snippet;
  final int timestampMs;

  factory ConversationMatchWire.fromJson(Map<String, dynamic> json) {
    return ConversationMatchWire(
      conversationId: json['conversation_id'] as String,
      matchCount: json['match_count'] as int,
      messageId: json['message_id'] as int,
      role: WireMessageRole.fromJson(json['role']),
      snippet: [
        for (final item in json['snippet'] as List<dynamic>)
          SnippetPartWire.fromJson(item),
      ],
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'match_count': matchCount,
    'message_id': messageId,
    'role': role.toJson(),
    'snippet': snippet.map((item) => item.toJson()).toList(growable: false),
    'timestamp_ms': timestampMs,
  };
}

final class ConversationReadEventParams {
  ConversationReadEventParams({
    required this.conversationId,
    required this.throughId,
  });

  final String conversationId;
  final int throughId;

  factory ConversationReadEventParams.fromJson(Map<String, dynamic> json) {
    return ConversationReadEventParams(
      conversationId: json['conversation_id'] as String,
      throughId: json['through_id'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'through_id': throughId,
  };
}

final class ConversationSummaryWire {
  ConversationSummaryWire({
    required this.conversationId,
    required this.createdAtMs,
    this.emoji,
    this.lastReadMessageId,
    required this.latestMessageId,
    required this.latestMessagePreview,
    required this.title,
    required this.titleSource,
    required this.updatedAtMs,
  });

  final String conversationId;
  final int createdAtMs;
  final String? emoji;
  final int? lastReadMessageId;
  final int? latestMessageId;
  final String? latestMessagePreview;
  final String? title;
  final WireTitleSource? titleSource;
  final int updatedAtMs;

  factory ConversationSummaryWire.fromJson(Map<String, dynamic> json) {
    return ConversationSummaryWire(
      conversationId: json['conversation_id'] as String,
      createdAtMs: json['created_at_ms'] as int,
      emoji: json['emoji'] == null ? null : json['emoji'] as String,
      lastReadMessageId: json['last_read_message_id'] == null
          ? null
          : json['last_read_message_id'] as int,
      latestMessageId: json['latest_message_id'] == null
          ? null
          : json['latest_message_id'] as int,
      latestMessagePreview: json['latest_message_preview'] == null
          ? null
          : json['latest_message_preview'] as String,
      title: json['title'] == null ? null : json['title'] as String,
      titleSource: json['title_source'] == null
          ? null
          : WireTitleSource.fromJson(json['title_source']),
      updatedAtMs: json['updated_at_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'created_at_ms': createdAtMs,
    if (emoji != null) 'emoji': emoji,
    if (lastReadMessageId != null) 'last_read_message_id': lastReadMessageId,
    'latest_message_id': latestMessageId,
    'latest_message_preview': latestMessagePreview,
    'title': title,
    'title_source': titleSource?.toJson(),
    'updated_at_ms': updatedAtMs,
  };
}

final class DeleteParams {
  DeleteParams({required this.conversationId});

  final String conversationId;

  factory DeleteParams.fromJson(Map<String, dynamic> json) {
    return DeleteParams(conversationId: json['conversation_id'] as String);
  }

  Map<String, dynamic> toJson() => {'conversation_id': conversationId};
}

final class DeleteResult {
  DeleteResult({required this.conversationId, required this.deleted});

  final String conversationId;
  final bool deleted;

  factory DeleteResult.fromJson(Map<String, dynamic> json) {
    return DeleteResult(
      conversationId: json['conversation_id'] as String,
      deleted: json['deleted'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'deleted': deleted,
  };
}

final class DeltaEventParams {
  DeltaEventParams({
    required this.conversationId,
    required this.delta,
    required this.reset,
    required this.timestampMs,
  });

  final String conversationId;
  final String delta;
  final bool reset;
  final int timestampMs;

  factory DeltaEventParams.fromJson(Map<String, dynamic> json) {
    return DeltaEventParams(
      conversationId: json['conversation_id'] as String,
      delta: json['delta'] as String,
      reset: json['reset'] as bool,
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'delta': delta,
    'reset': reset,
    'timestamp_ms': timestampMs,
  };
}

final class GetAttachmentParams {
  GetAttachmentParams({required this.id, required this.offset});

  final String id;
  final int offset;

  factory GetAttachmentParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any((key) => !const {'id', 'offset'}.contains(key)))
      throw const FormatException('Unexpected field in GetAttachmentParams');
    return GetAttachmentParams(
      id: json['id'] as String,
      offset: json['offset'] as int,
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'offset': offset};
}

final class GetAttachmentResult {
  GetAttachmentResult({required this.data, this.fileSha256});

  final Uint8List data;
  final String? fileSha256;

  factory GetAttachmentResult.fromJson(Map<String, dynamic> json) {
    return GetAttachmentResult(
      data: json['data'] as Uint8List,
      fileSha256: json['file_sha256'] == null
          ? null
          : json['file_sha256'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'data': data,
    if (fileSha256 != null) 'file_sha256': fileSha256,
  };
}

final class HelloParams {
  HelloParams({required this.protocolVersion, this.syncFrom});

  final int protocolVersion;
  final SyncPositionWire? syncFrom;

  factory HelloParams.fromJson(Map<String, dynamic> json) {
    return HelloParams(
      protocolVersion: json['protocol_version'] as int,
      syncFrom: json['sync_from'] == null
          ? null
          : SyncPositionWire.fromJson(json['sync_from']),
    );
  }

  Map<String, dynamic> toJson() => {
    'protocol_version': protocolVersion,
    if (syncFrom != null) 'sync_from': syncFrom?.toJson(),
  };
}

final class HelloResult {
  HelloResult({
    this.canStartLive,
    required this.maxProtocolVersion,
    required this.minProtocolVersion,
    required this.pluginVersion,
    required this.protocolVersion,
  });

  final bool? canStartLive;
  final int maxProtocolVersion;
  final int minProtocolVersion;
  final String pluginVersion;
  final int protocolVersion;

  factory HelloResult.fromJson(Map<String, dynamic> json) {
    return HelloResult(
      canStartLive: json['can_start_live'] == null
          ? null
          : json['can_start_live'] as bool,
      maxProtocolVersion: json['max_protocol_version'] as int,
      minProtocolVersion: json['min_protocol_version'] as int,
      pluginVersion: json['plugin_version'] as String,
      protocolVersion: json['protocol_version'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    if (canStartLive == true) 'can_start_live': canStartLive,
    'max_protocol_version': maxProtocolVersion,
    'min_protocol_version': minProtocolVersion,
    'plugin_version': pluginVersion,
    'protocol_version': protocolVersion,
  };
}

final class HistoryMessageWire {
  HistoryMessageWire({
    this.attachments,
    required this.clientMessageId,
    required this.content,
    this.mergedClientMessageIds,
    required this.messageId,
    required this.role,
    this.spokenLines,
    this.steeringLines,
    required this.steps,
    required this.timestampMs,
  });

  final List<AttachmentWire>? attachments;
  final String? clientMessageId;
  final String content;
  final List<String>? mergedClientMessageIds;
  final int messageId;
  final WireMessageRole role;
  final List<SpokenLineWire>? spokenLines;
  final List<int>? steeringLines;
  final List<ActivityStepWire> steps;
  final int timestampMs;

  factory HistoryMessageWire.fromJson(Map<String, dynamic> json) {
    return HistoryMessageWire(
      attachments: json['attachments'] == null
          ? null
          : [
              for (final item in json['attachments'] as List<dynamic>)
                AttachmentWire.fromJson(item),
            ],
      clientMessageId: json['client_message_id'] == null
          ? null
          : json['client_message_id'] as String,
      content: json['content'] as String,
      mergedClientMessageIds: json['merged_client_message_ids'] == null
          ? null
          : [
              for (final item
                  in json['merged_client_message_ids'] as List<dynamic>)
                item as String,
            ],
      messageId: json['message_id'] as int,
      role: WireMessageRole.fromJson(json['role']),
      spokenLines: json['spoken_lines'] == null
          ? null
          : [
              for (final item in json['spoken_lines'] as List<dynamic>)
                SpokenLineWire.fromJson(item),
            ],
      steeringLines: json['steering_lines'] == null
          ? null
          : [
              for (final item in json['steering_lines'] as List<dynamic>)
                item as int,
            ],
      steps: [
        for (final item in json['steps'] as List<dynamic>)
          ActivityStepWire.fromJson(item),
      ],
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    if (attachments?.isNotEmpty ?? false)
      'attachments': attachments
          ?.map((item) => item.toJson())
          .toList(growable: false),
    'client_message_id': clientMessageId,
    'content': content,
    if (mergedClientMessageIds?.isNotEmpty ?? false)
      'merged_client_message_ids': mergedClientMessageIds,
    'message_id': messageId,
    'role': role.toJson(),
    if (spokenLines?.isNotEmpty ?? false)
      'spoken_lines': spokenLines
          ?.map((item) => item.toJson())
          .toList(growable: false),
    if (steeringLines?.isNotEmpty ?? false) 'steering_lines': steeringLines,
    'steps': steps.map((item) => item.toJson()).toList(growable: false),
    'timestamp_ms': timestampMs,
  };
}

final class HistoryParams {
  HistoryParams({
    required this.afterId,
    required this.beforeId,
    required this.conversationId,
    required this.fingerprint,
    required this.limit,
  });

  final int? afterId;
  final int? beforeId;
  final String conversationId;
  final String? fingerprint;
  final int? limit;

  factory HistoryParams.fromJson(Map<String, dynamic> json) {
    return HistoryParams(
      afterId: json['after_id'] == null ? null : json['after_id'] as int,
      beforeId: json['before_id'] == null ? null : json['before_id'] as int,
      conversationId: json['conversation_id'] as String,
      fingerprint: json['fingerprint'] == null
          ? null
          : json['fingerprint'] as String,
      limit: json['limit'] == null ? null : json['limit'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'after_id': afterId,
    'before_id': beforeId,
    'conversation_id': conversationId,
    'fingerprint': fingerprint,
    'limit': limit,
  };
}

final class HistoryResult {
  HistoryResult({
    required this.conversationId,
    required this.fingerprint,
    required this.hasMore,
    required this.messages,
    required this.unchanged,
  });

  final String conversationId;
  final String fingerprint;
  final bool hasMore;
  final List<HistoryMessageWire> messages;
  final bool unchanged;

  factory HistoryResult.fromJson(Map<String, dynamic> json) {
    return HistoryResult(
      conversationId: json['conversation_id'] as String,
      fingerprint: json['fingerprint'] as String,
      hasMore: json['has_more'] as bool,
      messages: [
        for (final item in json['messages'] as List<dynamic>)
          HistoryMessageWire.fromJson(item),
      ],
      unchanged: json['unchanged'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'fingerprint': fingerprint,
    'has_more': hasMore,
    'messages': messages.map((item) => item.toJson()).toList(growable: false),
    'unchanged': unchanged,
  };
}

final class InboxCardWire {
  InboxCardWire({
    required this.cardId,
    required this.content,
    required this.conversationId,
    required this.createdAtMs,
    this.eventId,
    required this.isRead,
    required this.title,
  });

  final int cardId;
  final String content;
  final String? conversationId;
  final int createdAtMs;
  final String? eventId;
  final bool isRead;
  final String? title;

  factory InboxCardWire.fromJson(Map<String, dynamic> json) {
    return InboxCardWire(
      cardId: json['card_id'] as int,
      content: json['content'] as String,
      conversationId: json['conversation_id'] == null
          ? null
          : json['conversation_id'] as String,
      createdAtMs: json['created_at_ms'] as int,
      eventId: json['event_id'] == null ? null : json['event_id'] as String,
      isRead: json['is_read'] as bool,
      title: json['title'] == null ? null : json['title'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'card_id': cardId,
    'content': content,
    'conversation_id': conversationId,
    'created_at_ms': createdAtMs,
    if (eventId != null) 'event_id': eventId,
    'is_read': isRead,
    'title': title,
  };
}

final class LiveStatusParams {
  LiveStatusParams();

  factory LiveStatusParams.fromJson(Map<String, dynamic> json) {
    return LiveStatusParams();
  }

  Map<String, dynamic> toJson() => {};
}

final class LiveStatusResult {
  LiveStatusResult({
    required this.defaultVoice,
    required this.isSignedIn,
    required this.voices,
  });

  final String defaultVoice;
  final bool? isSignedIn;
  final List<String> voices;

  factory LiveStatusResult.fromJson(Map<String, dynamic> json) {
    return LiveStatusResult(
      defaultVoice: json['default_voice'] as String,
      isSignedIn: json['is_signed_in'] == null
          ? null
          : json['is_signed_in'] as bool,
      voices: [
        for (final item in json['voices'] as List<dynamic>) item as String,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'default_voice': defaultVoice,
    'is_signed_in': isSignedIn,
    'voices': voices,
  };
}

final class LookAtScreenParams {
  LookAtScreenParams({this.agentName, required this.data, this.question});

  final String? agentName;
  final Uint8List data;
  final String? question;

  factory LookAtScreenParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {'agent_name', 'data', 'question'}.contains(key),
    ))
      throw const FormatException('Unexpected field in LookAtScreenParams');
    return LookAtScreenParams(
      agentName: json['agent_name'] == null
          ? null
          : json['agent_name'] as String,
      data: json['data'] as Uint8List,
      question: json['question'] == null ? null : json['question'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (agentName != null) 'agent_name': agentName,
    'data': data,
    if (question != null) 'question': question,
  };
}

final class LookAtScreenResult {
  LookAtScreenResult({this.text});

  final String? text;

  factory LookAtScreenResult.fromJson(Map<String, dynamic> json) {
    return LookAtScreenResult(
      text: json['text'] == null ? null : json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {if (text != null) 'text': text};
}

final class MessageEventParams {
  MessageEventParams({
    this.activity,
    this.attachments,
    required this.clientMessageId,
    required this.content,
    required this.conversationId,
    this.eventId,
    this.mergedClientMessageIds,
    required this.messageId,
    required this.role,
    this.spokenLines,
    this.steeringLines,
    required this.timestampMs,
  });

  final CompletedActivityWire? activity;
  final List<AttachmentWire>? attachments;
  final String? clientMessageId;
  final String content;
  final String conversationId;
  final String? eventId;
  final List<String>? mergedClientMessageIds;
  final int? messageId;
  final WireMessageRole role;
  final List<SpokenLineWire>? spokenLines;
  final List<int>? steeringLines;
  final int timestampMs;

  factory MessageEventParams.fromJson(Map<String, dynamic> json) {
    return MessageEventParams(
      activity: json['activity'] == null
          ? null
          : CompletedActivityWire.fromJson(json['activity']),
      attachments: json['attachments'] == null
          ? null
          : [
              for (final item in json['attachments'] as List<dynamic>)
                AttachmentWire.fromJson(item),
            ],
      clientMessageId: json['client_message_id'] == null
          ? null
          : json['client_message_id'] as String,
      content: json['content'] as String,
      conversationId: json['conversation_id'] as String,
      eventId: json['event_id'] == null ? null : json['event_id'] as String,
      mergedClientMessageIds: json['merged_client_message_ids'] == null
          ? null
          : [
              for (final item
                  in json['merged_client_message_ids'] as List<dynamic>)
                item as String,
            ],
      messageId: json['message_id'] == null ? null : json['message_id'] as int,
      role: WireMessageRole.fromJson(json['role']),
      spokenLines: json['spoken_lines'] == null
          ? null
          : [
              for (final item in json['spoken_lines'] as List<dynamic>)
                SpokenLineWire.fromJson(item),
            ],
      steeringLines: json['steering_lines'] == null
          ? null
          : [
              for (final item in json['steering_lines'] as List<dynamic>)
                item as int,
            ],
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    if (activity != null) 'activity': activity?.toJson(),
    if (attachments?.isNotEmpty ?? false)
      'attachments': attachments
          ?.map((item) => item.toJson())
          .toList(growable: false),
    'client_message_id': clientMessageId,
    'content': content,
    'conversation_id': conversationId,
    if (eventId != null) 'event_id': eventId,
    if (mergedClientMessageIds?.isNotEmpty ?? false)
      'merged_client_message_ids': mergedClientMessageIds,
    'message_id': messageId,
    'role': role.toJson(),
    if (spokenLines?.isNotEmpty ?? false)
      'spoken_lines': spokenLines
          ?.map((item) => item.toJson())
          .toList(growable: false),
    if (steeringLines?.isNotEmpty ?? false) 'steering_lines': steeringLines,
    'timestamp_ms': timestampMs,
  };
}

final class ModelPickerModelWire {
  ModelPickerModelWire({
    required this.isCurrent,
    required this.label,
    required this.modelId,
    required this.usageBadge,
  });

  final bool isCurrent;
  final String label;
  final String modelId;
  final String? usageBadge;

  factory ModelPickerModelWire.fromJson(Map<String, dynamic> json) {
    return ModelPickerModelWire(
      isCurrent: json['is_current'] as bool,
      label: json['label'] as String,
      modelId: json['model_id'] as String,
      usageBadge: json['usage_badge'] == null
          ? null
          : json['usage_badge'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'is_current': isCurrent,
    'label': label,
    'model_id': modelId,
    'usage_badge': usageBadge,
  };
}

final class ModelPickerPromptWire {
  ModelPickerPromptWire({
    required this.currentModel,
    required this.currentProvider,
    required this.currentProviderName,
    required this.providers,
    required this.timeoutSeconds,
  });

  final String? currentModel;
  final String? currentProvider;
  final String? currentProviderName;
  final List<ModelPickerProviderWire> providers;
  final int? timeoutSeconds;

  factory ModelPickerPromptWire.fromJson(Map<String, dynamic> json) {
    return ModelPickerPromptWire(
      currentModel: json['current_model'] == null
          ? null
          : json['current_model'] as String,
      currentProvider: json['current_provider'] == null
          ? null
          : json['current_provider'] as String,
      currentProviderName: json['current_provider_name'] == null
          ? null
          : json['current_provider_name'] as String,
      providers: [
        for (final item in json['providers'] as List<dynamic>)
          ModelPickerProviderWire.fromJson(item),
      ],
      timeoutSeconds: json['timeout_seconds'] == null
          ? null
          : json['timeout_seconds'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'current_model': currentModel,
    'current_provider': currentProvider,
    'current_provider_name': currentProviderName,
    'providers': providers.map((item) => item.toJson()).toList(growable: false),
    'timeout_seconds': timeoutSeconds,
  };
}

final class ModelPickerProviderWire {
  ModelPickerProviderWire({
    required this.isCurrent,
    required this.models,
    required this.name,
    required this.planLine,
    required this.slug,
    required this.totalModels,
  });

  final bool isCurrent;
  final List<ModelPickerModelWire> models;
  final String name;
  final String? planLine;
  final String slug;
  final int totalModels;

  factory ModelPickerProviderWire.fromJson(Map<String, dynamic> json) {
    return ModelPickerProviderWire(
      isCurrent: json['is_current'] as bool,
      models: [
        for (final item in json['models'] as List<dynamic>)
          ModelPickerModelWire.fromJson(item),
      ],
      name: json['name'] as String,
      planLine: json['plan_line'] == null ? null : json['plan_line'] as String,
      slug: json['slug'] as String,
      totalModels: json['total_models'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'is_current': isCurrent,
    'models': models.map((item) => item.toJson()).toList(growable: false),
    'name': name,
    'plan_line': planLine,
    'slug': slug,
    'total_models': totalModels,
  };
}

final class PairParams {
  PairParams({required this.deviceName});

  final String deviceName;

  factory PairParams.fromJson(Map<String, dynamic> json) {
    return PairParams(deviceName: json['device_name'] as String);
  }

  Map<String, dynamic> toJson() => {'device_name': deviceName};
}

final class PairResult {
  PairResult({
    required this.deviceId,
    required this.deviceSecret,
    required this.previewKey,
  });

  final String deviceId;
  final String deviceSecret;
  final String previewKey;

  factory PairResult.fromJson(Map<String, dynamic> json) {
    return PairResult(
      deviceId: json['device_id'] as String,
      deviceSecret: json['device_secret'] as String,
      previewKey: json['preview_key'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'device_id': deviceId,
    'device_secret': deviceSecret,
    'preview_key': previewKey,
  };
}

final class PendingMessageParams {
  PendingMessageParams({
    required this.attachments,
    required this.clientMessageId,
    required this.conversationId,
    required this.isQueued,
    required this.removed,
    required this.text,
  });

  final List<AttachmentWire> attachments;
  final String clientMessageId;
  final String conversationId;
  final bool isQueued;
  final bool removed;
  final String text;

  factory PendingMessageParams.fromJson(Map<String, dynamic> json) {
    return PendingMessageParams(
      attachments: [
        for (final item in json['attachments'] as List<dynamic>)
          AttachmentWire.fromJson(item),
      ],
      clientMessageId: json['client_message_id'] as String,
      conversationId: json['conversation_id'] as String,
      isQueued: json['is_queued'] as bool,
      removed: json['removed'] as bool,
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'attachments': attachments
        .map((item) => item.toJson())
        .toList(growable: false),
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'is_queued': isQueued,
    'removed': removed,
    'text': text,
  };
}

final class PhoneActionEventParams {
  PhoneActionEventParams({
    required this.action,
    required this.conversationId,
    required this.requestId,
  });

  final PhoneActionWire action;
  final String conversationId;
  final String requestId;

  factory PhoneActionEventParams.fromJson(Map<String, dynamic> json) {
    return PhoneActionEventParams(
      action: PhoneActionWire.fromJson(json['action']),
      conversationId: json['conversation_id'] as String,
      requestId: json['request_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'action': action.toJson(),
    'conversation_id': conversationId,
    'request_id': requestId,
  };
}

final class PhoneActionWire {
  PhoneActionWire({
    this.app,
    this.direction,
    this.element,
    this.gesture,
    this.hold,
    this.key,
    required this.kind,
    this.link,
    this.name,
    this.replace,
    this.submit,
    this.text,
    this.toX,
    this.toY,
    this.value,
    this.x,
    this.y,
  });

  final String? app;
  final WireScrollDirection? direction;
  final int? element;
  final WireTapGesture? gesture;
  final bool? hold;
  final WirePhoneKey? key;
  final WirePhoneActionKind kind;
  final String? link;
  final String? name;
  final bool? replace;
  final bool? submit;
  final String? text;
  final int? toX;
  final int? toY;
  final String? value;
  final int? x;
  final int? y;

  factory PhoneActionWire.fromJson(Map<String, dynamic> json) {
    return PhoneActionWire(
      app: json['app'] == null ? null : json['app'] as String,
      direction: json['direction'] == null
          ? null
          : WireScrollDirection.fromJson(json['direction']),
      element: json['element'] == null ? null : json['element'] as int,
      gesture: json['gesture'] == null
          ? null
          : WireTapGesture.fromJson(json['gesture']),
      hold: json['hold'] == null ? null : json['hold'] as bool,
      key: json['key'] == null ? null : WirePhoneKey.fromJson(json['key']),
      kind: WirePhoneActionKind.fromJson(json['kind']),
      link: json['link'] == null ? null : json['link'] as String,
      name: json['name'] == null ? null : json['name'] as String,
      replace: json['replace'] == null ? null : json['replace'] as bool,
      submit: json['submit'] == null ? null : json['submit'] as bool,
      text: json['text'] == null ? null : json['text'] as String,
      toX: json['to_x'] == null ? null : json['to_x'] as int,
      toY: json['to_y'] == null ? null : json['to_y'] as int,
      value: json['value'] == null ? null : json['value'] as String,
      x: json['x'] == null ? null : json['x'] as int,
      y: json['y'] == null ? null : json['y'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    if (app != null) 'app': app,
    if (direction != null) 'direction': direction?.toJson(),
    if (element != null) 'element': element,
    if (gesture != null) 'gesture': gesture?.toJson(),
    if (hold != null) 'hold': hold,
    if (key != null) 'key': key?.toJson(),
    'kind': kind.toJson(),
    if (link != null) 'link': link,
    if (name != null) 'name': name,
    if (replace != null) 'replace': replace,
    if (submit != null) 'submit': submit,
    if (text != null) 'text': text,
    if (toX != null) 'to_x': toX,
    if (toY != null) 'to_y': toY,
    if (value != null) 'value': value,
    if (x != null) 'x': x,
    if (y != null) 'y': y,
  };
}

final class PromptChoiceWire {
  PromptChoiceWire({required this.label, required this.recommended});

  final String label;
  final bool recommended;

  factory PromptChoiceWire.fromJson(Map<String, dynamic> json) {
    return PromptChoiceWire(
      label: json['label'] as String,
      recommended: json['recommended'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {'label': label, 'recommended': recommended};
}

final class PromptClosedEventParams {
  PromptClosedEventParams({
    required this.conversationId,
    required this.kind,
    required this.promptId,
    required this.reason,
    required this.timestampMs,
  });

  final String conversationId;
  final WirePromptKind kind;
  final String promptId;
  final WirePromptCloseReason reason;
  final int timestampMs;

  factory PromptClosedEventParams.fromJson(Map<String, dynamic> json) {
    return PromptClosedEventParams(
      conversationId: json['conversation_id'] as String,
      kind: WirePromptKind.fromJson(json['kind']),
      promptId: json['prompt_id'] as String,
      reason: WirePromptCloseReason.fromJson(json['reason']),
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'kind': kind.toJson(),
    'prompt_id': promptId,
    'reason': reason.toJson(),
    'timestamp_ms': timestampMs,
  };
}

final class PromptEventParams {
  PromptEventParams({
    required this.approval,
    required this.choicePicker,
    required this.conversationId,
    this.eventId,
    required this.kind,
    required this.modelPicker,
    required this.promptId,
    required this.question,
    required this.slashConfirm,
    required this.timestampMs,
  });

  final ApprovalPromptWire? approval;
  final ChoicePickerPromptWire? choicePicker;
  final String conversationId;
  final String? eventId;
  final WirePromptKind kind;
  final ModelPickerPromptWire? modelPicker;
  final String promptId;
  final QuestionPromptWire? question;
  final SlashConfirmPromptWire? slashConfirm;
  final int timestampMs;

  factory PromptEventParams.fromJson(Map<String, dynamic> json) {
    return PromptEventParams(
      approval: json['approval'] == null
          ? null
          : ApprovalPromptWire.fromJson(json['approval']),
      choicePicker: json['choice_picker'] == null
          ? null
          : ChoicePickerPromptWire.fromJson(json['choice_picker']),
      conversationId: json['conversation_id'] as String,
      eventId: json['event_id'] == null ? null : json['event_id'] as String,
      kind: WirePromptKind.fromJson(json['kind']),
      modelPicker: json['model_picker'] == null
          ? null
          : ModelPickerPromptWire.fromJson(json['model_picker']),
      promptId: json['prompt_id'] as String,
      question: json['question'] == null
          ? null
          : QuestionPromptWire.fromJson(json['question']),
      slashConfirm: json['slash_confirm'] == null
          ? null
          : SlashConfirmPromptWire.fromJson(json['slash_confirm']),
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'approval': approval?.toJson(),
    'choice_picker': choicePicker?.toJson(),
    'conversation_id': conversationId,
    if (eventId != null) 'event_id': eventId,
    'kind': kind.toJson(),
    'model_picker': modelPicker?.toJson(),
    'prompt_id': promptId,
    'question': question?.toJson(),
    'slash_confirm': slashConfirm?.toJson(),
    'timestamp_ms': timestampMs,
  };
}

final class QuestionPromptWire {
  QuestionPromptWire({
    required this.allowFreeText,
    required this.allowSkip,
    required this.choices,
    required this.multiSelect,
    required this.question,
  });

  final bool allowFreeText;
  final bool allowSkip;
  final List<PromptChoiceWire> choices;
  final bool multiSelect;
  final String question;

  factory QuestionPromptWire.fromJson(Map<String, dynamic> json) {
    return QuestionPromptWire(
      allowFreeText: json['allow_free_text'] as bool,
      allowSkip: json['allow_skip'] as bool,
      choices: [
        for (final item in json['choices'] as List<dynamic>)
          PromptChoiceWire.fromJson(item),
      ],
      multiSelect: json['multi_select'] as bool,
      question: json['question'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'allow_free_text': allowFreeText,
    'allow_skip': allowSkip,
    'choices': choices.map((item) => item.toJson()).toList(growable: false),
    'multi_select': multiSelect,
    'question': question,
  };
}

final class ReadConversationParams {
  ReadConversationParams({
    required this.conversationId,
    required this.throughId,
  });

  final String conversationId;
  final int throughId;

  factory ReadConversationParams.fromJson(Map<String, dynamic> json) {
    return ReadConversationParams(
      conversationId: json['conversation_id'] as String,
      throughId: json['through_id'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'through_id': throughId,
  };
}

final class ReadConversationResult {
  ReadConversationResult({
    required this.conversationId,
    required this.throughId,
  });

  final String conversationId;
  final int throughId;

  factory ReadConversationResult.fromJson(Map<String, dynamic> json) {
    return ReadConversationResult(
      conversationId: json['conversation_id'] as String,
      throughId: json['through_id'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'through_id': throughId,
  };
}

final class ReadInboxParams {
  ReadInboxParams({required this.throughId});

  final int throughId;

  factory ReadInboxParams.fromJson(Map<String, dynamic> json) {
    return ReadInboxParams(throughId: json['through_id'] as int);
  }

  Map<String, dynamic> toJson() => {'through_id': throughId};
}

final class ReadInboxResult {
  ReadInboxResult({required this.throughId});

  final int throughId;

  factory ReadInboxResult.fromJson(Map<String, dynamic> json) {
    return ReadInboxResult(throughId: json['through_id'] as int);
  }

  Map<String, dynamic> toJson() => {'through_id': throughId};
}

final class RenameParams {
  RenameParams({required this.conversationId, required this.title});

  final String conversationId;
  final String title;

  factory RenameParams.fromJson(Map<String, dynamic> json) {
    return RenameParams(
      conversationId: json['conversation_id'] as String,
      title: json['title'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'title': title,
  };
}

final class RenameResult {
  RenameResult({
    required this.conversationId,
    required this.title,
    required this.titleSource,
  });

  final String conversationId;
  final String title;
  final WireTitleSource titleSource;

  factory RenameResult.fromJson(Map<String, dynamic> json) {
    return RenameResult(
      conversationId: json['conversation_id'] as String,
      title: json['title'] as String,
      titleSource: WireTitleSource.fromJson(json['title_source']),
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'title': title,
    'title_source': titleSource.toJson(),
  };
}

final class ReportPhoneActionParams {
  ReportPhoneActionParams({
    this.app,
    this.detail,
    this.elements,
    this.error,
    required this.requestId,
    this.target,
  });

  final String? app;
  final String? detail;
  final String? elements;
  final WirePhoneError? error;
  final String requestId;
  final String? target;

  factory ReportPhoneActionParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {
        'app',
        'detail',
        'elements',
        'error',
        'request_id',
        'target',
      }.contains(key),
    ))
      throw const FormatException(
        'Unexpected field in ReportPhoneActionParams',
      );
    return ReportPhoneActionParams(
      app: json['app'] == null ? null : json['app'] as String,
      detail: json['detail'] == null ? null : json['detail'] as String,
      elements: json['elements'] == null ? null : json['elements'] as String,
      error: json['error'] == null
          ? null
          : WirePhoneError.fromJson(json['error']),
      requestId: json['request_id'] as String,
      target: json['target'] == null ? null : json['target'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (app != null) 'app': app,
    if (detail != null) 'detail': detail,
    if (elements != null) 'elements': elements,
    if (error != null) 'error': error?.toJson(),
    'request_id': requestId,
    if (target != null) 'target': target,
  };
}

final class ReportPhoneActionResult {
  ReportPhoneActionResult({required this.accepted});

  final bool accepted;

  factory ReportPhoneActionResult.fromJson(Map<String, dynamic> json) {
    return ReportPhoneActionResult(accepted: json['accepted'] as bool);
  }

  Map<String, dynamic> toJson() => {'accepted': accepted};
}

final class RespondParams {
  RespondParams({
    required this.cancel,
    required this.choice,
    required this.choices,
    required this.conversationId,
    required this.promptId,
    required this.provider,
    required this.skip,
    required this.text,
  });

  final bool cancel;
  final String? choice;
  final List<String>? choices;
  final String conversationId;
  final String promptId;
  final String? provider;
  final bool skip;
  final String? text;

  factory RespondParams.fromJson(Map<String, dynamic> json) {
    return RespondParams(
      cancel: json['cancel'] as bool,
      choice: json['choice'] == null ? null : json['choice'] as String,
      choices: json['choices'] == null
          ? null
          : [
              for (final item in json['choices'] as List<dynamic>)
                item as String,
            ],
      conversationId: json['conversation_id'] as String,
      promptId: json['prompt_id'] as String,
      provider: json['provider'] == null ? null : json['provider'] as String,
      skip: json['skip'] as bool,
      text: json['text'] == null ? null : json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'cancel': cancel,
    'choice': choice,
    'choices': choices,
    'conversation_id': conversationId,
    'prompt_id': promptId,
    'provider': provider,
    'skip': skip,
    'text': text,
  };
}

final class RespondResult {
  RespondResult({
    required this.accepted,
    required this.conversationId,
    required this.promptId,
    required this.reason,
  });

  final bool accepted;
  final String conversationId;
  final String promptId;
  final WirePromptCloseReason reason;

  factory RespondResult.fromJson(Map<String, dynamic> json) {
    return RespondResult(
      accepted: json['accepted'] as bool,
      conversationId: json['conversation_id'] as String,
      promptId: json['prompt_id'] as String,
      reason: WirePromptCloseReason.fromJson(json['reason']),
    );
  }

  Map<String, dynamic> toJson() => {
    'accepted': accepted,
    'conversation_id': conversationId,
    'prompt_id': promptId,
    'reason': reason.toJson(),
  };
}

final class RpcErrorData {
  RpcErrorData({
    required this.details,
    required this.maxProtocolVersion,
    required this.minProtocolVersion,
    this.providerMessage,
    required this.reason,
    this.resetsAtMs,
  });

  final String details;
  final int? maxProtocolVersion;
  final int? minProtocolVersion;
  final String? providerMessage;
  final String reason;
  final int? resetsAtMs;

  factory RpcErrorData.fromJson(Map<String, dynamic> json) {
    return RpcErrorData(
      details: json['details'] as String,
      maxProtocolVersion: json['max_protocol_version'] == null
          ? null
          : json['max_protocol_version'] as int,
      minProtocolVersion: json['min_protocol_version'] == null
          ? null
          : json['min_protocol_version'] as int,
      providerMessage: json['provider_message'] == null
          ? null
          : json['provider_message'] as String,
      reason: json['reason'] as String,
      resetsAtMs: json['resets_at_ms'] == null
          ? null
          : json['resets_at_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'details': details,
    'max_protocol_version': maxProtocolVersion,
    'min_protocol_version': minProtocolVersion,
    if (providerMessage != null) 'provider_message': providerMessage,
    'reason': reason,
    if (resetsAtMs != null) 'resets_at_ms': resetsAtMs,
  };
}

final class SaidLineWire {
  SaidLineWire({this.cutOff, required this.speaker, required this.text});

  final bool? cutOff;
  final WireSpeaker speaker;
  final String text;

  factory SaidLineWire.fromJson(Map<String, dynamic> json) {
    return SaidLineWire(
      cutOff: json['cut_off'] == null ? null : json['cut_off'] as bool,
      speaker: WireSpeaker.fromJson(json['speaker']),
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (cutOff == true) 'cut_off': cutOff,
    'speaker': speaker.toJson(),
    'text': text,
  };
}

final class ScreenRequestEventParams {
  ScreenRequestEventParams({
    required this.conversationId,
    this.elements,
    this.picture,
    required this.requestId,
  });

  final String conversationId;
  final bool? elements;
  final bool? picture;
  final String requestId;

  factory ScreenRequestEventParams.fromJson(Map<String, dynamic> json) {
    return ScreenRequestEventParams(
      conversationId: json['conversation_id'] as String,
      elements: json['elements'] == null ? null : json['elements'] as bool,
      picture: json['picture'] == null ? null : json['picture'] as bool,
      requestId: json['request_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    if (elements == true) 'elements': elements,
    if (picture != null) 'picture': picture,
    'request_id': requestId,
  };
}

final class SearchParams {
  SearchParams({required this.beforeId, required this.query});

  final int? beforeId;
  final String query;

  factory SearchParams.fromJson(Map<String, dynamic> json) {
    return SearchParams(
      beforeId: json['before_id'] == null ? null : json['before_id'] as int,
      query: json['query'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'before_id': beforeId, 'query': query};
}

final class SearchResult {
  SearchResult({this.hasMore, required this.matches});

  final bool? hasMore;
  final List<ConversationMatchWire> matches;

  factory SearchResult.fromJson(Map<String, dynamic> json) {
    return SearchResult(
      hasMore: json['has_more'] == null ? null : json['has_more'] as bool,
      matches: [
        for (final item in json['matches'] as List<dynamic>)
          ConversationMatchWire.fromJson(item),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    if (hasMore == true) 'has_more': hasMore,
    'matches': matches.map((item) => item.toJson()).toList(growable: false),
  };
}

final class SendParams {
  SendParams({
    this.attachments,
    this.callContext,
    this.canControlPhone,
    this.canShowScreen,
    required this.clientMessageId,
    required this.conversationId,
    this.data,
    this.fromLive,
    this.inboxCardId,
    this.spokenLines,
    required this.text,
  });

  final List<UploadWire>? attachments;
  final List<SpokenTurnWire>? callContext;
  final bool? canControlPhone;
  final bool? canShowScreen;
  final String clientMessageId;
  final String conversationId;
  final Uint8List? data;
  final bool? fromLive;
  final int? inboxCardId;
  final List<SpokenLineWire>? spokenLines;
  final String text;

  factory SendParams.fromJson(Map<String, dynamic> json) {
    return SendParams(
      attachments: json['attachments'] == null
          ? null
          : [
              for (final item in json['attachments'] as List<dynamic>)
                UploadWire.fromJson(item),
            ],
      callContext: json['call_context'] == null
          ? null
          : [
              for (final item in json['call_context'] as List<dynamic>)
                SpokenTurnWire.fromJson(item),
            ],
      canControlPhone: json['can_control_phone'] == null
          ? null
          : json['can_control_phone'] as bool,
      canShowScreen: json['can_show_screen'] == null
          ? null
          : json['can_show_screen'] as bool,
      clientMessageId: json['client_message_id'] as String,
      conversationId: json['conversation_id'] as String,
      data: json['data'] == null ? null : json['data'] as Uint8List,
      fromLive: json['from_live'] == null ? null : json['from_live'] as bool,
      inboxCardId: json['inbox_card_id'] == null
          ? null
          : json['inbox_card_id'] as int,
      spokenLines: json['spoken_lines'] == null
          ? null
          : [
              for (final item in json['spoken_lines'] as List<dynamic>)
                SpokenLineWire.fromJson(item),
            ],
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (attachments?.isNotEmpty ?? false)
      'attachments': attachments
          ?.map((item) => item.toJson())
          .toList(growable: false),
    if (callContext?.isNotEmpty ?? false)
      'call_context': callContext
          ?.map((item) => item.toJson())
          .toList(growable: false),
    if (canControlPhone == true) 'can_control_phone': canControlPhone,
    if (canShowScreen == true) 'can_show_screen': canShowScreen,
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    if (data != null) 'data': data,
    if (fromLive == true) 'from_live': fromLive,
    if (inboxCardId != null) 'inbox_card_id': inboxCardId,
    if (spokenLines?.isNotEmpty ?? false)
      'spoken_lines': spokenLines
          ?.map((item) => item.toJson())
          .toList(growable: false),
    'text': text,
  };
}

final class SendResult {
  SendResult({
    this.attachments,
    required this.clientMessageId,
    required this.conversationId,
    required this.deduplicated,
    this.pending,
  });

  final List<AttachmentWire>? attachments;
  final String clientMessageId;
  final String conversationId;
  final bool deduplicated;
  final bool? pending;

  factory SendResult.fromJson(Map<String, dynamic> json) {
    return SendResult(
      attachments: json['attachments'] == null
          ? null
          : [
              for (final item in json['attachments'] as List<dynamic>)
                AttachmentWire.fromJson(item),
            ],
      clientMessageId: json['client_message_id'] as String,
      conversationId: json['conversation_id'] as String,
      deduplicated: json['deduplicated'] as bool,
      pending: json['pending'] == null ? null : json['pending'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    if (attachments?.isNotEmpty ?? false)
      'attachments': attachments
          ?.map((item) => item.toJson())
          .toList(growable: false),
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'deduplicated': deduplicated,
    if (pending == true) 'pending': pending,
  };
}

final class ShareScreenParams {
  ShareScreenParams({
    this.app,
    this.data,
    this.elements,
    this.error,
    required this.requestId,
  });

  final String? app;
  final Uint8List? data;
  final String? elements;
  final WireScreenError? error;
  final String requestId;

  factory ShareScreenParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {
        'app',
        'data',
        'elements',
        'error',
        'request_id',
      }.contains(key),
    ))
      throw const FormatException('Unexpected field in ShareScreenParams');
    return ShareScreenParams(
      app: json['app'] == null ? null : json['app'] as String,
      data: json['data'] == null ? null : json['data'] as Uint8List,
      elements: json['elements'] == null ? null : json['elements'] as String,
      error: json['error'] == null
          ? null
          : WireScreenError.fromJson(json['error']),
      requestId: json['request_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (app != null) 'app': app,
    if (data != null) 'data': data,
    if (elements != null) 'elements': elements,
    if (error != null) 'error': error?.toJson(),
    'request_id': requestId,
  };
}

final class ShareScreenResult {
  ShareScreenResult({required this.accepted});

  final bool accepted;

  factory ShareScreenResult.fromJson(Map<String, dynamic> json) {
    return ShareScreenResult(accepted: json['accepted'] as bool);
  }

  Map<String, dynamic> toJson() => {'accepted': accepted};
}

final class SlashCommandWire {
  SlashCommandWire({
    required this.aliases,
    required this.argsHint,
    required this.category,
    required this.description,
    required this.name,
    required this.subcommands,
  });

  final List<String> aliases;
  final String? argsHint;
  final String? category;
  final String description;
  final String name;
  final List<String> subcommands;

  factory SlashCommandWire.fromJson(Map<String, dynamic> json) {
    return SlashCommandWire(
      aliases: [
        for (final item in json['aliases'] as List<dynamic>) item as String,
      ],
      argsHint: json['args_hint'] == null ? null : json['args_hint'] as String,
      category: json['category'] == null ? null : json['category'] as String,
      description: json['description'] as String,
      name: json['name'] as String,
      subcommands: [
        for (final item in json['subcommands'] as List<dynamic>) item as String,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'aliases': aliases,
    'args_hint': argsHint,
    'category': category,
    'description': description,
    'name': name,
    'subcommands': subcommands,
  };
}

final class SlashConfirmActionWire {
  SlashConfirmActionWire({
    required this.choice,
    required this.label,
    required this.style,
  });

  final String choice;
  final String label;
  final WirePromptActionStyle style;

  factory SlashConfirmActionWire.fromJson(Map<String, dynamic> json) {
    return SlashConfirmActionWire(
      choice: json['choice'] as String,
      label: json['label'] as String,
      style: WirePromptActionStyle.fromJson(json['style']),
    );
  }

  Map<String, dynamic> toJson() => {
    'choice': choice,
    'label': label,
    'style': style.toJson(),
  };
}

final class SlashConfirmPromptWire {
  SlashConfirmPromptWire({
    required this.actions,
    required this.message,
    required this.timeoutSeconds,
    required this.title,
  });

  final List<SlashConfirmActionWire> actions;
  final String message;
  final int? timeoutSeconds;
  final String title;

  factory SlashConfirmPromptWire.fromJson(Map<String, dynamic> json) {
    return SlashConfirmPromptWire(
      actions: [
        for (final item in json['actions'] as List<dynamic>)
          SlashConfirmActionWire.fromJson(item),
      ],
      message: json['message'] as String,
      timeoutSeconds: json['timeout_seconds'] == null
          ? null
          : json['timeout_seconds'] as int,
      title: json['title'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'actions': actions.map((item) => item.toJson()).toList(growable: false),
    'message': message,
    'timeout_seconds': timeoutSeconds,
    'title': title,
  };
}

final class SnippetPartWire {
  SnippetPartWire({required this.matched, required this.text});

  final bool matched;
  final String text;

  factory SnippetPartWire.fromJson(Map<String, dynamic> json) {
    return SnippetPartWire(
      matched: json['matched'] as bool,
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'matched': matched, 'text': text};
}

final class SpokenLineWire {
  SpokenLineWire({this.isRequest, required this.speaker, required this.text});

  final bool? isRequest;
  final WireSpeaker speaker;
  final String text;

  factory SpokenLineWire.fromJson(Map<String, dynamic> json) {
    return SpokenLineWire(
      isRequest: json['is_request'] == null ? null : json['is_request'] as bool,
      speaker: WireSpeaker.fromJson(json['speaker']),
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (isRequest == true) 'is_request': isRequest,
    'speaker': speaker.toJson(),
    'text': text,
  };
}

final class SpokenLinesEventParams {
  SpokenLinesEventParams({
    required this.conversationId,
    required this.lines,
    required this.messageId,
  });

  final String conversationId;
  final List<SpokenLineWire> lines;
  final int messageId;

  factory SpokenLinesEventParams.fromJson(Map<String, dynamic> json) {
    return SpokenLinesEventParams(
      conversationId: json['conversation_id'] as String,
      lines: [
        for (final item in json['lines'] as List<dynamic>)
          SpokenLineWire.fromJson(item),
      ],
      messageId: json['message_id'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'lines': lines.map((item) => item.toJson()).toList(growable: false),
    'message_id': messageId,
  };
}

final class SpokenTurnWire {
  SpokenTurnWire({required this.speaker, required this.text});

  final WireSpeaker speaker;
  final String text;

  factory SpokenTurnWire.fromJson(Map<String, dynamic> json) {
    return SpokenTurnWire(
      speaker: WireSpeaker.fromJson(json['speaker']),
      text: json['text'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'speaker': speaker.toJson(), 'text': text};
}

final class StartLiveParams {
  StartLiveParams({
    this.agentName,
    required this.conversationId,
    this.language,
    required this.offerSdp,
    this.timeZone,
    this.voice,
  });

  final String? agentName;
  final String conversationId;
  final String? language;
  final String offerSdp;
  final String? timeZone;
  final String? voice;

  factory StartLiveParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {
        'agent_name',
        'conversation_id',
        'language',
        'offer_sdp',
        'time_zone',
        'voice',
      }.contains(key),
    ))
      throw const FormatException('Unexpected field in StartLiveParams');
    return StartLiveParams(
      agentName: json['agent_name'] == null
          ? null
          : json['agent_name'] as String,
      conversationId: json['conversation_id'] as String,
      language: json['language'] == null ? null : json['language'] as String,
      offerSdp: json['offer_sdp'] as String,
      timeZone: json['time_zone'] == null ? null : json['time_zone'] as String,
      voice: json['voice'] == null ? null : json['voice'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (agentName != null) 'agent_name': agentName,
    'conversation_id': conversationId,
    if (language != null) 'language': language,
    'offer_sdp': offerSdp,
    if (timeZone != null) 'time_zone': timeZone,
    if (voice != null) 'voice': voice,
  };
}

final class StartLiveResult {
  StartLiveResult({required this.answerSdp, required this.callId});

  final String answerSdp;
  final String callId;

  factory StartLiveResult.fromJson(Map<String, dynamic> json) {
    return StartLiveResult(
      answerSdp: json['answer_sdp'] as String,
      callId: json['call_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'answer_sdp': answerSdp, 'call_id': callId};
}

final class StepDeltaEventParams {
  StepDeltaEventParams({
    required this.conversationId,
    required this.delta,
    required this.stepId,
  });

  final String conversationId;
  final String delta;
  final String stepId;

  factory StepDeltaEventParams.fromJson(Map<String, dynamic> json) {
    return StepDeltaEventParams(
      conversationId: json['conversation_id'] as String,
      delta: json['delta'] as String,
      stepId: json['step_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'delta': delta,
    'step_id': stepId,
  };
}

final class StepEventParams {
  StepEventParams({
    required this.arguments,
    required this.conversationId,
    required this.durationMs,
    required this.error,
    required this.kind,
    required this.result,
    required this.status,
    required this.stepId,
    required this.text,
    required this.timestampMs,
    required this.toolName,
  });

  final String? arguments;
  final String conversationId;
  final int? durationMs;
  final String? error;
  final WireStepKind kind;
  final String? result;
  final WireStepStatus status;
  final String stepId;
  final String? text;
  final int timestampMs;
  final String? toolName;

  factory StepEventParams.fromJson(Map<String, dynamic> json) {
    return StepEventParams(
      arguments: json['arguments'] == null ? null : json['arguments'] as String,
      conversationId: json['conversation_id'] as String,
      durationMs: json['duration_ms'] == null
          ? null
          : json['duration_ms'] as int,
      error: json['error'] == null ? null : json['error'] as String,
      kind: WireStepKind.fromJson(json['kind']),
      result: json['result'] == null ? null : json['result'] as String,
      status: WireStepStatus.fromJson(json['status']),
      stepId: json['step_id'] as String,
      text: json['text'] == null ? null : json['text'] as String,
      timestampMs: json['timestamp_ms'] as int,
      toolName: json['tool_name'] == null ? null : json['tool_name'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'arguments': arguments,
    'conversation_id': conversationId,
    'duration_ms': durationMs,
    'error': error,
    'kind': kind.toJson(),
    'result': result,
    'status': status.toJson(),
    'step_id': stepId,
    'text': text,
    'timestamp_ms': timestampMs,
    'tool_name': toolName,
  };
}

final class StopParams {
  StopParams({required this.conversationId});

  final String conversationId;

  factory StopParams.fromJson(Map<String, dynamic> json) {
    return StopParams(conversationId: json['conversation_id'] as String);
  }

  Map<String, dynamic> toJson() => {'conversation_id': conversationId};
}

final class StopResult {
  StopResult({required this.conversationId, required this.stopped});

  final String conversationId;
  final bool stopped;

  factory StopResult.fromJson(Map<String, dynamic> json) {
    return StopResult(
      conversationId: json['conversation_id'] as String,
      stopped: json['stopped'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'stopped': stopped,
  };
}

final class SyncParams {
  SyncParams({
    this.continuation,
    this.conversationCursor,
    required this.inboxRevision,
    required this.knownPromptIds,
  });

  final int? continuation;
  final String? conversationCursor;
  final int inboxRevision;
  final List<String> knownPromptIds;

  factory SyncParams.fromJson(Map<String, dynamic> json) {
    return SyncParams(
      continuation: json['continuation'] == null
          ? null
          : json['continuation'] as int,
      conversationCursor: json['conversation_cursor'] == null
          ? null
          : json['conversation_cursor'] as String,
      inboxRevision: json['inbox_revision'] as int,
      knownPromptIds: [
        for (final item in json['known_prompt_ids'] as List<dynamic>)
          item as String,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    if (continuation != null) 'continuation': continuation,
    if (conversationCursor != null) 'conversation_cursor': conversationCursor,
    'inbox_revision': inboxRevision,
    'known_prompt_ids': knownPromptIds,
  };
}

final class SyncPositionWire {
  SyncPositionWire({this.conversationCursor, required this.inboxRevision});

  final String? conversationCursor;
  final int inboxRevision;

  factory SyncPositionWire.fromJson(Map<String, dynamic> json) {
    return SyncPositionWire(
      conversationCursor: json['conversation_cursor'] == null
          ? null
          : json['conversation_cursor'] as String,
      inboxRevision: json['inbox_revision'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    if (conversationCursor != null) 'conversation_cursor': conversationCursor,
    'inbox_revision': inboxRevision,
  };
}

final class SyncResult {
  SyncResult({
    required this.closedPromptIds,
    this.continuation,
    required this.conversationCursor,
    required this.conversations,
    required this.deletedConversationIds,
    required this.inbox,
    this.inboxPrefix,
    required this.inboxRevision,
    required this.prompts,
    required this.resetConversations,
  });

  final List<String> closedPromptIds;
  final int? continuation;
  final String conversationCursor;
  final List<ConversationSummaryWire> conversations;
  final List<String> deletedConversationIds;
  final List<InboxCardWire> inbox;
  final String? inboxPrefix;
  final int inboxRevision;
  final List<PromptEventParams> prompts;
  final bool resetConversations;

  factory SyncResult.fromJson(Map<String, dynamic> json) {
    return SyncResult(
      closedPromptIds: [
        for (final item in json['closed_prompt_ids'] as List<dynamic>)
          item as String,
      ],
      continuation: json['continuation'] == null
          ? null
          : json['continuation'] as int,
      conversationCursor: json['conversation_cursor'] as String,
      conversations: [
        for (final item in json['conversations'] as List<dynamic>)
          ConversationSummaryWire.fromJson(item),
      ],
      deletedConversationIds: [
        for (final item in json['deleted_conversation_ids'] as List<dynamic>)
          item as String,
      ],
      inbox: [
        for (final item in json['inbox'] as List<dynamic>)
          InboxCardWire.fromJson(item),
      ],
      inboxPrefix: json['inbox_prefix'] == null
          ? null
          : json['inbox_prefix'] as String,
      inboxRevision: json['inbox_revision'] as int,
      prompts: [
        for (final item in json['prompts'] as List<dynamic>)
          PromptEventParams.fromJson(item),
      ],
      resetConversations: json['reset_conversations'] as bool,
    );
  }

  Map<String, dynamic> toJson() => {
    'closed_prompt_ids': closedPromptIds,
    if (continuation != null) 'continuation': continuation,
    'conversation_cursor': conversationCursor,
    'conversations': conversations
        .map((item) => item.toJson())
        .toList(growable: false),
    'deleted_conversation_ids': deletedConversationIds,
    'inbox': inbox.map((item) => item.toJson()).toList(growable: false),
    if (inboxPrefix != null) 'inbox_prefix': inboxPrefix,
    'inbox_revision': inboxRevision,
    'prompts': prompts.map((item) => item.toJson()).toList(growable: false),
    'reset_conversations': resetConversations,
  };
}

final class SyncedEventParams {
  SyncedEventParams({required this.result});

  final SyncResult? result;

  factory SyncedEventParams.fromJson(Map<String, dynamic> json) {
    return SyncedEventParams(
      result: json['result'] == null
          ? null
          : SyncResult.fromJson(json['result']),
    );
  }

  Map<String, dynamic> toJson() => {'result': result?.toJson()};
}

final class TurnEventParams {
  TurnEventParams({
    required this.clientMessageId,
    required this.conversationId,
    required this.error,
    this.eventId,
    required this.status,
    required this.timestampMs,
  });

  final String? clientMessageId;
  final String conversationId;
  final String? error;
  final String? eventId;
  final WireTurnStatus status;
  final int timestampMs;

  factory TurnEventParams.fromJson(Map<String, dynamic> json) {
    return TurnEventParams(
      clientMessageId: json['client_message_id'] == null
          ? null
          : json['client_message_id'] as String,
      conversationId: json['conversation_id'] as String,
      error: json['error'] == null ? null : json['error'] as String,
      eventId: json['event_id'] == null ? null : json['event_id'] as String,
      status: WireTurnStatus.fromJson(json['status']),
      timestampMs: json['timestamp_ms'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'error': error,
    if (eventId != null) 'event_id': eventId,
    'status': status.toJson(),
    'timestamp_ms': timestampMs,
  };
}

final class UploadChunkParams {
  UploadChunkParams({
    required this.clientMessageId,
    required this.data,
    required this.offset,
  });

  final String clientMessageId;
  final Uint8List data;
  final int offset;

  factory UploadChunkParams.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {'client_message_id', 'data', 'offset'}.contains(key),
    ))
      throw const FormatException('Unexpected field in UploadChunkParams');
    return UploadChunkParams(
      clientMessageId: json['client_message_id'] as String,
      data: json['data'] as Uint8List,
      offset: json['offset'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'client_message_id': clientMessageId,
    'data': data,
    'offset': offset,
  };
}

final class UploadChunkResult {
  UploadChunkResult({required this.nextOffset});

  final int nextOffset;

  factory UploadChunkResult.fromJson(Map<String, dynamic> json) {
    return UploadChunkResult(nextOffset: json['next_offset'] as int);
  }

  Map<String, dynamic> toJson() => {'next_offset': nextOffset};
}

final class UploadOffsetParams {
  UploadOffsetParams({required this.clientMessageId});

  final String clientMessageId;

  factory UploadOffsetParams.fromJson(Map<String, dynamic> json) {
    return UploadOffsetParams(
      clientMessageId: json['client_message_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'client_message_id': clientMessageId};
}

final class UploadOffsetResult {
  UploadOffsetResult({required this.nextOffset});

  final int nextOffset;

  factory UploadOffsetResult.fromJson(Map<String, dynamic> json) {
    return UploadOffsetResult(nextOffset: json['next_offset'] as int);
  }

  Map<String, dynamic> toJson() => {'next_offset': nextOffset};
}

final class UploadWire {
  UploadWire({
    required this.inlineImage,
    required this.mimeType,
    required this.name,
    this.sha256,
    required this.sizeBytes,
  });

  final bool inlineImage;
  final String mimeType;
  final String name;
  final String? sha256;
  final int sizeBytes;

  factory UploadWire.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
      (key) => !const {
        'inline_image',
        'mime_type',
        'name',
        'sha256',
        'size_bytes',
      }.contains(key),
    ))
      throw const FormatException('Unexpected field in UploadWire');
    return UploadWire(
      inlineImage: json['inline_image'] as bool,
      mimeType: json['mime_type'] as String,
      name: json['name'] as String,
      sha256: json['sha256'] == null ? null : json['sha256'] as String,
      sizeBytes: json['size_bytes'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
    'inline_image': inlineImage,
    'mime_type': mimeType,
    'name': name,
    if (sha256 != null) 'sha256': sha256,
    'size_bytes': sizeBytes,
  };
}

final class VisibilityParams {
  VisibilityParams({
    this.canControlPhone,
    required this.conversationId,
    required this.previews,
    this.screenConversationId,
    this.tellingConversationId,
  });

  final bool? canControlPhone;
  final String? conversationId;
  final List<String> previews;
  final String? screenConversationId;
  final String? tellingConversationId;

  factory VisibilityParams.fromJson(Map<String, dynamic> json) {
    return VisibilityParams(
      canControlPhone: json['can_control_phone'] == null
          ? null
          : json['can_control_phone'] as bool,
      conversationId: json['conversation_id'] == null
          ? null
          : json['conversation_id'] as String,
      previews: [
        for (final item in json['previews'] as List<dynamic>) item as String,
      ],
      screenConversationId: json['screen_conversation_id'] == null
          ? null
          : json['screen_conversation_id'] as String,
      tellingConversationId: json['telling_conversation_id'] == null
          ? null
          : json['telling_conversation_id'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    if (canControlPhone == true) 'can_control_phone': canControlPhone,
    'conversation_id': conversationId,
    'previews': previews,
    if (screenConversationId != null)
      'screen_conversation_id': screenConversationId,
    if (tellingConversationId != null)
      'telling_conversation_id': tellingConversationId,
  };
}

final class VisibilityResult {
  VisibilityResult();

  factory VisibilityResult.fromJson(Map<String, dynamic> json) {
    return VisibilityResult();
  }

  Map<String, dynamic> toJson() => {};
}

enum WireConversationAction {
  CREATED('created'),
  UPDATED('updated'),
  DELETED('deleted');

  const WireConversationAction(this.value);
  final String value;
  String toJson() => value;
  factory WireConversationAction.fromJson(Object? json) => switch (json) {
    'created' => WireConversationAction.CREATED,
    'updated' => WireConversationAction.UPDATED,
    'deleted' => WireConversationAction.DELETED,
    _ => throw const FormatException('Invalid WireConversationAction'),
  };
}

enum WireMessageRole {
  USER('user'),
  ASSISTANT('assistant');

  const WireMessageRole(this.value);
  final String value;
  String toJson() => value;
  factory WireMessageRole.fromJson(Object? json) => switch (json) {
    'user' => WireMessageRole.USER,
    'assistant' => WireMessageRole.ASSISTANT,
    _ => throw const FormatException('Invalid WireMessageRole'),
  };
}

enum WirePhoneActionKind {
  OPEN_APP('open_app'),
  OPEN_LINK('open_link'),
  TAP('tap'),
  TYPE('type'),
  SCROLL('scroll'),
  SWIPE('swipe'),
  PRESS_KEY('press_key'),
  PERFORM('perform');

  const WirePhoneActionKind(this.value);
  final String value;
  String toJson() => value;
  factory WirePhoneActionKind.fromJson(Object? json) => switch (json) {
    'open_app' => WirePhoneActionKind.OPEN_APP,
    'open_link' => WirePhoneActionKind.OPEN_LINK,
    'tap' => WirePhoneActionKind.TAP,
    'type' => WirePhoneActionKind.TYPE,
    'scroll' => WirePhoneActionKind.SCROLL,
    'swipe' => WirePhoneActionKind.SWIPE,
    'press_key' => WirePhoneActionKind.PRESS_KEY,
    'perform' => WirePhoneActionKind.PERFORM,
    _ => throw const FormatException('Invalid WirePhoneActionKind'),
  };
}

enum WirePhoneError {
  CLOSED('closed'),
  STOPPED('stopped'),
  OFF('off'),
  EXPIRED('expired'),
  FORBIDDEN('forbidden'),
  STALE('stale'),
  NOT_FOUND('not_found'),
  FAILED('failed'),
  INTERRUPTED('interrupted');

  const WirePhoneError(this.value);
  final String value;
  String toJson() => value;
  factory WirePhoneError.fromJson(Object? json) => switch (json) {
    'closed' => WirePhoneError.CLOSED,
    'stopped' => WirePhoneError.STOPPED,
    'off' => WirePhoneError.OFF,
    'expired' => WirePhoneError.EXPIRED,
    'forbidden' => WirePhoneError.FORBIDDEN,
    'stale' => WirePhoneError.STALE,
    'not_found' => WirePhoneError.NOT_FOUND,
    'failed' => WirePhoneError.FAILED,
    'interrupted' => WirePhoneError.INTERRUPTED,
    _ => throw const FormatException('Invalid WirePhoneError'),
  };
}

enum WirePhoneKey {
  BACK('back'),
  HOME('home'),
  RECENTS('recents'),
  ENTER('enter'),
  NOTIFICATIONS('notifications'),
  QUICK_SETTINGS('quick_settings');

  const WirePhoneKey(this.value);
  final String value;
  String toJson() => value;
  factory WirePhoneKey.fromJson(Object? json) => switch (json) {
    'back' => WirePhoneKey.BACK,
    'home' => WirePhoneKey.HOME,
    'recents' => WirePhoneKey.RECENTS,
    'enter' => WirePhoneKey.ENTER,
    'notifications' => WirePhoneKey.NOTIFICATIONS,
    'quick_settings' => WirePhoneKey.QUICK_SETTINGS,
    _ => throw const FormatException('Invalid WirePhoneKey'),
  };
}

enum WirePromptActionStyle {
  PRIMARY('primary'),
  SECONDARY('secondary'),
  DANGER('danger');

  const WirePromptActionStyle(this.value);
  final String value;
  String toJson() => value;
  factory WirePromptActionStyle.fromJson(Object? json) => switch (json) {
    'primary' => WirePromptActionStyle.PRIMARY,
    'secondary' => WirePromptActionStyle.SECONDARY,
    'danger' => WirePromptActionStyle.DANGER,
    _ => throw const FormatException('Invalid WirePromptActionStyle'),
  };
}

enum WirePromptCloseReason {
  ANSWERED('answered'),
  SKIPPED('skipped'),
  TIMED_OUT('timed_out'),
  CANCELLED('cancelled');

  const WirePromptCloseReason(this.value);
  final String value;
  String toJson() => value;
  factory WirePromptCloseReason.fromJson(Object? json) => switch (json) {
    'answered' => WirePromptCloseReason.ANSWERED,
    'skipped' => WirePromptCloseReason.SKIPPED,
    'timed_out' => WirePromptCloseReason.TIMED_OUT,
    'cancelled' => WirePromptCloseReason.CANCELLED,
    _ => throw const FormatException('Invalid WirePromptCloseReason'),
  };
}

enum WirePromptKind {
  QUESTION('question'),
  APPROVAL('approval'),
  MODEL_PICKER('model_picker'),
  CHOICE_PICKER('choice_picker'),
  SLASH_CONFIRM('slash_confirm');

  const WirePromptKind(this.value);
  final String value;
  String toJson() => value;
  factory WirePromptKind.fromJson(Object? json) => switch (json) {
    'question' => WirePromptKind.QUESTION,
    'approval' => WirePromptKind.APPROVAL,
    'model_picker' => WirePromptKind.MODEL_PICKER,
    'choice_picker' => WirePromptKind.CHOICE_PICKER,
    'slash_confirm' => WirePromptKind.SLASH_CONFIRM,
    _ => throw const FormatException('Invalid WirePromptKind'),
  };
}

enum WireScreenError {
  CLOSED('closed'),
  DENIED('denied'),
  BLOCKED('blocked'),
  FAILED('failed');

  const WireScreenError(this.value);
  final String value;
  String toJson() => value;
  factory WireScreenError.fromJson(Object? json) => switch (json) {
    'closed' => WireScreenError.CLOSED,
    'denied' => WireScreenError.DENIED,
    'blocked' => WireScreenError.BLOCKED,
    'failed' => WireScreenError.FAILED,
    _ => throw const FormatException('Invalid WireScreenError'),
  };
}

enum WireScrollDirection {
  UP('up'),
  DOWN('down'),
  LEFT('left'),
  RIGHT('right');

  const WireScrollDirection(this.value);
  final String value;
  String toJson() => value;
  factory WireScrollDirection.fromJson(Object? json) => switch (json) {
    'up' => WireScrollDirection.UP,
    'down' => WireScrollDirection.DOWN,
    'left' => WireScrollDirection.LEFT,
    'right' => WireScrollDirection.RIGHT,
    _ => throw const FormatException('Invalid WireScrollDirection'),
  };
}

enum WireSpeaker {
  USER('user'),
  VOICE('voice');

  const WireSpeaker(this.value);
  final String value;
  String toJson() => value;
  factory WireSpeaker.fromJson(Object? json) => switch (json) {
    'user' => WireSpeaker.USER,
    'voice' => WireSpeaker.VOICE,
    _ => throw const FormatException('Invalid WireSpeaker'),
  };
}

enum WireStepKind {
  THOUGHT('thought'),
  TOOL('tool');

  const WireStepKind(this.value);
  final String value;
  String toJson() => value;
  factory WireStepKind.fromJson(Object? json) => switch (json) {
    'thought' => WireStepKind.THOUGHT,
    'tool' => WireStepKind.TOOL,
    _ => throw const FormatException('Invalid WireStepKind'),
  };
}

enum WireStepStatus {
  RUNNING('running'),
  COMPLETED('completed'),
  FAILED('failed');

  const WireStepStatus(this.value);
  final String value;
  String toJson() => value;
  factory WireStepStatus.fromJson(Object? json) => switch (json) {
    'running' => WireStepStatus.RUNNING,
    'completed' => WireStepStatus.COMPLETED,
    'failed' => WireStepStatus.FAILED,
    _ => throw const FormatException('Invalid WireStepStatus'),
  };
}

enum WireTapGesture {
  TAP('tap'),
  DOUBLE_TAP('double_tap'),
  LONG_PRESS('long_press');

  const WireTapGesture(this.value);
  final String value;
  String toJson() => value;
  factory WireTapGesture.fromJson(Object? json) => switch (json) {
    'tap' => WireTapGesture.TAP,
    'double_tap' => WireTapGesture.DOUBLE_TAP,
    'long_press' => WireTapGesture.LONG_PRESS,
    _ => throw const FormatException('Invalid WireTapGesture'),
  };
}

enum WireTitleSource {
  DERIVED('derived'),
  LLM('llm'),
  USER('user');

  const WireTitleSource(this.value);
  final String value;
  String toJson() => value;
  factory WireTitleSource.fromJson(Object? json) => switch (json) {
    'derived' => WireTitleSource.DERIVED,
    'llm' => WireTitleSource.LLM,
    'user' => WireTitleSource.USER,
    _ => throw const FormatException('Invalid WireTitleSource'),
  };
}

enum WireTurnStatus {
  STARTED('started'),
  FINISHED('finished'),
  STOPPED('stopped'),
  FAILED('failed');

  const WireTurnStatus(this.value);
  final String value;
  String toJson() => value;
  factory WireTurnStatus.fromJson(Object? json) => switch (json) {
    'started' => WireTurnStatus.STARTED,
    'finished' => WireTurnStatus.FINISHED,
    'stopped' => WireTurnStatus.STOPPED,
    'failed' => WireTurnStatus.FAILED,
    _ => throw const FormatException('Invalid WireTurnStatus'),
  };
}

const rpcCompressionDictionary =
    "\"reason\":\"invalid_params\",\"details\":\"gateway_unavailable\"unauthorized\"error\":{\"code\":-32602,\"message\":\"Invalid params\",\"data\":{\"reason\":\"not_found\",\"current_model\":\"\",\"current_provider\":\"\",\"current_provider_name\":\"\",\"providers\":[{\"slug\":\"\",\"name\":\"\",\"is_current\":false,\"total_models\":\"plan_line\":\"\",\"models\":[{\"model_id\":\"\",\"label\":\"\",\"is_current\":false}\"model_picker\",\"choice_picker\",\"slash_confirm\",\"timeout_seconds\":300\"command\":\"\",\"reason\":\"\",\"actions\":[{\"label\":\"\",\"choice\":\"\",\"style\":\"\"question\":{\"question\":\"\",\"choices\":[{\"label\":\"\",\"recommended\":false}],\"multi_select\":false,\"allow_free_text\":true,\"allow_skip\":true},\"approval\":null{\"commands\":[{\"name\":\"\",\"description\":\"\",\"aliases\":[],\"args_hint\":\"\",\"category\":\"\",\"subcommands\":[]},{\"name\":\"\"method\":\"phone_action\",\"action\":{\"kind\":\"tap\",\"app\":\"\",\"element\":\"method\":\"report_phone_action\",\"params\":{\"app\":\"\",\"elements\":\"\",\"request_id\":\"\"method\":\"screen_request\",\"params\":{\"request_id\":\"\",\"picture\":true,\"method\":\"share_screen\",\"params\":{\"app\":\"\",\"request_id\":\"\"method\":\"respond\",\"params\":{\"choice\":\"\",\"conversation_id\":\"\",\"prompt_id\":\"\"method\":\"start_live\",\"params\":{\"offer_sdp\":\"\\r\\na=\"method\":\"look_at_screen\",\"params\":{\"method\":\"live_status\"\"method\":\"rename\",\"params\":{\"method\":\"delete\",\"params\":{\"method\":\"stop\"\"method\":\"search\",\"params\":{\"before_id\":,\"query\":\"{\"matches\":[{\"conversation_id\":\"\",\"message_id\":,\"role\":\"user\",\"timestamp_ms\":\"match_count\":1,\"snippet\":[{\"text\":\"\",\"matched\":false},{\"text\":\"\",\"matched\":true}\"method\":\"read_inbox\",\"params\":{\"through_id\":\"method\":\"prompt_closed\",\"params\":{\"prompt_id\":\"\",\"kind\":\"approval\",\"reason\":\"\"method\":\"prompt\",\"params\":{\"event_id\":\"\",\"prompt_id\":\"\",\"conversation_id\":\"\"method\":\"inbox\",\"params\":{\"card_id\":,\"title\":null,\"content\":\"\",\"created_at_ms\":\"is_read\":false,\"conversation_id\":null}\"method\":\"pending_message\",\"params\":{\"conversation_id\":\"\",\"client_message_id\":\"\"text\":\"\",\"is_queued\":false,\"removed\":false}\"method\":\"get_attachment\",\"params\":{\"id\":\"\",\"offset\":\"file_sha256\":\"\",\"method\":\"upload_offset\"\"method\":\"upload_chunk\",\"params\":{\"client_message_id\":\"\",\"offset\":{\"jsonrpc\":\"2.0\",\"result\":{\"next_offset\":\"attachments\":[{\"id\":\"\",\"name\":\"\",\"mime_type\":\"image/jpeg\",\"size_bytes\":\"inline_image\":true}],\"inline_image\":false,\"sha256\":\"\"method\":\"send\",\"params\":{\"can_control_phone\":true,\"can_show_screen\":true,\"client_message_id\":\"\",\"conversation_id\":\"\",\"from_live\":true,\"text\":\"{\"jsonrpc\":\"2.0\",\"result\":{\"conversation_id\":\"\",\"client_message_id\":\"\"deduplicated\":false},\"id\":\"method\":\"sync\",\"params\":{\"conversation_cursor\":\"\",\"inbox_revision\":\"known_prompt_ids\":[]},\"id\":{\"jsonrpc\":\"2.0\",\"method\":\"synced\",\"params\":{\"result\":{\"conversation_cursor\":\"\"inbox_revision\":0,\"reset_conversations\":false,\"deleted_conversation_ids\":[],\"closed_prompt_ids\":[],\"conversations\":[],\"prompts\":[],\"inbox\":[]}}\"method\":\"history\",\"params\":{\"after_id\":,\"conversation_id\":\"\",\"fingerprint\":\"v2:\"limit\":50},\"id\":{\"jsonrpc\":\"2.0\",\"result\":{\"conversation_id\":\"\",\"messages\":[{\"message_id\":\"role\":\"user\",\"content\":\"\",\"timestamp_ms\":\"steps\":[]}],\"has_more\":false,\"unchanged\":true,\"fingerprint\":\"v2:\"method\":\"visibility\",\"params\":{\"can_control_phone\":true,\"conversation_id\":\"\"previews\":[\"\"],\"screen_conversation_id\":\"\"method\":\"read_conversation\",\"params\":{\"conversation_id\":\"\",\"through_id\":{\"jsonrpc\":\"2.0\",\"method\":\"conversation_read\",\"params\":{\"conversation_id\":\"{\"jsonrpc\":\"2.0\",\"method\":\"conversation\",\"params\":{\"conversation_id\":\"\"action\":\"updated\",\"timestamp_ms\":17,\"title\":\"\",\"title_source\":\"llm\",\"latest_message_id\":,\"latest_message_preview\":\"\",\"last_read_message_id\":\"created_at_ms\":17,\"updated_at_ms\":17},{\"conversation_id\":\"\",\"title\":\"\",\"emoji\":\"{\"jsonrpc\":\"2.0\",\"method\":\"turn\",\"params\":{\"event_id\":\"\",\"conversation_id\":\"\"status\":\"started\",\"status\":\"finished\",\"timestamp_ms\":17,\"client_message_id\":\"{\"jsonrpc\":\"2.0\",\"method\":\"message\",\"params\":{\"event_id\":\"\",\"activity\":{\"steps\":[\"conversation_id\":\"\",\"role\":\"assistant\",\"content\":\"\",\"timestamp_ms\":17,\"message_id\":,\"client_message_id\":\"{\"jsonrpc\":\"2.0\",\"method\":\"activity\",\"params\":{\"steps\":[{\"jsonrpc\":\"2.0\",\"method\":\"step\",\"params\":{\"conversation_id\":\"\",\"step_id\":\"\"kind\":\"tool\",\"status\":\"running\",\"timestamp_ms\":17,\"tool_name\":\"\",\"arguments\":\"{\"kind\":\"thought\",\"status\":\"completed\",\"timestamp_ms\":17,\"duration_ms\":\"text\":\"\",\"result\":\"{\\\"\",\"error\":null{\"jsonrpc\":\"2.0\",\"method\":\"step_delta\",\"params\":{\"conversation_id\":\"\"step_id\":\"\",\"delta\":\" the \"}}{\"jsonrpc\":\"2.0\",\"method\":\"delta\",\"params\":{\"conversation_id\":\"\",\"delta\":\"\",\"timestamp_ms\":17,\"reset\":false}}";
const rpcMethodAck = 'ack';
const rpcMethodAddSpokenLines = 'add_spoken_lines';
const rpcMethodBeginPush = 'begin_push';
const rpcMethodCancelQueued = 'cancel_queued';
const rpcMethodCheckTelling = 'check_telling';
const rpcMethodClearPush = 'clear_push';
const rpcMethodCommands = 'commands';
const rpcMethodConfirmPush = 'confirm_push';
const rpcMethodDelete = 'delete';
const rpcMethodGetAttachment = 'get_attachment';
const rpcMethodHello = 'hello';
const rpcMethodHistory = 'history';
const rpcMethodLiveStatus = 'live_status';
const rpcMethodLookAtScreen = 'look_at_screen';
const rpcMethodPair = 'pair';
const rpcMethodReadConversation = 'read_conversation';
const rpcMethodReadInbox = 'read_inbox';
const rpcMethodRename = 'rename';
const rpcMethodReportPhoneAction = 'report_phone_action';
const rpcMethodRespond = 'respond';
const rpcMethodSearch = 'search';
const rpcMethodSend = 'send';
const rpcMethodShareScreen = 'share_screen';
const rpcMethodStartLive = 'start_live';
const rpcMethodStop = 'stop';
const rpcMethodSync = 'sync';
const rpcMethodUploadChunk = 'upload_chunk';
const rpcMethodUploadOffset = 'upload_offset';
const rpcMethodVisibility = 'visibility';

const rpcEventActivity = 'activity';
const rpcEventConversation = 'conversation';
const rpcEventConversationRead = 'conversation_read';
const rpcEventDelta = 'delta';
const rpcEventInbox = 'inbox';
const rpcEventMessage = 'message';
const rpcEventPendingMessage = 'pending_message';
const rpcEventPhoneAction = 'phone_action';
const rpcEventPrompt = 'prompt';
const rpcEventPromptClosed = 'prompt_closed';
const rpcEventScreenRequest = 'screen_request';
const rpcEventSpokenLines = 'spoken_lines';
const rpcEventStep = 'step';
const rpcEventStepDelta = 'step_delta';
const rpcEventSynced = 'synced';
const rpcEventTurn = 'turn';

const rpcReasonConflict = 'conflict';
const rpcReasonGatewayUnavailable = 'gateway_unavailable';
const rpcReasonInvalidParams = 'invalid_params';
const rpcReasonLiveNotSignedIn = 'live_not_signed_in';
const rpcReasonLiveRefused = 'live_refused';
const rpcReasonLiveTooSlow = 'live_too_slow';
const rpcReasonLiveUnavailable = 'live_unavailable';
const rpcReasonLiveUsedUp = 'live_used_up';
const rpcReasonNotFound = 'not_found';
const rpcReasonPairingUnavailable = 'pairing_unavailable';
const rpcReasonUnauthorized = 'unauthorized';
const rpcReasonUnsupportedProtocolVersion = 'unsupported_protocol_version';

const rpcErrorConflict = -32006;
const rpcErrorGatewayUnavailable = -32004;
const rpcErrorInvalidParams = -32602;
const rpcErrorLiveNotSignedIn = -32007;
const rpcErrorLiveRefused = -32009;
const rpcErrorLiveTooSlow = -32011;
const rpcErrorLiveUnavailable = -32010;
const rpcErrorLiveUsedUp = -32008;
const rpcErrorNotFound = -32005;
const rpcErrorPairingUnavailable = -32002;
const rpcErrorUnauthorized = -32003;
const rpcErrorUnsupportedProtocolVersion = -32001;
const rpcErrorMethodNotFound = -32601;
const rpcErrorParseError = -32700;

final class WireRequest<T> {
  const new _(this.method, this.params, this.decode);

  final String method;
  final Map<String, dynamic> params;
  final T Function(Map<String, dynamic>) decode;

  WireRequest<R> map<R>(R Function(T) convert) =>
      WireRequest._(method, params, (json) => convert(decode(json)));

  static WireRequest<AckResult> ack(AckParams params) =>
      WireRequest._(rpcMethodAck, params.toJson(), AckResult.fromJson);

  static WireRequest<AddSpokenLinesResult> addSpokenLines(
    AddSpokenLinesParams params,
  ) => WireRequest._(
    rpcMethodAddSpokenLines,
    params.toJson(),
    AddSpokenLinesResult.fromJson,
  );

  static WireRequest<BeginPushResult> beginPush(BeginPushParams params) =>
      WireRequest._(
        rpcMethodBeginPush,
        params.toJson(),
        BeginPushResult.fromJson,
      );

  static WireRequest<CancelQueuedResult> cancelQueued(
    CancelQueuedParams params,
  ) => WireRequest._(
    rpcMethodCancelQueued,
    params.toJson(),
    CancelQueuedResult.fromJson,
  );

  static WireRequest<CheckTellingResult> checkTelling(
    CheckTellingParams params,
  ) => WireRequest._(
    rpcMethodCheckTelling,
    params.toJson(),
    CheckTellingResult.fromJson,
  );

  static WireRequest<ClearPushResult> clearPush(ClearPushParams params) =>
      WireRequest._(
        rpcMethodClearPush,
        params.toJson(),
        ClearPushResult.fromJson,
      );

  static WireRequest<CommandsResult> commands(CommandsParams params) =>
      WireRequest._(
        rpcMethodCommands,
        params.toJson(),
        CommandsResult.fromJson,
      );

  static WireRequest<ConfirmPushResult> confirmPush(ConfirmPushParams params) =>
      WireRequest._(
        rpcMethodConfirmPush,
        params.toJson(),
        ConfirmPushResult.fromJson,
      );

  static WireRequest<DeleteResult> delete(DeleteParams params) =>
      WireRequest._(rpcMethodDelete, params.toJson(), DeleteResult.fromJson);

  static WireRequest<GetAttachmentResult> getAttachment(
    GetAttachmentParams params,
  ) => WireRequest._(
    rpcMethodGetAttachment,
    params.toJson(),
    GetAttachmentResult.fromJson,
  );

  static WireRequest<HelloResult> hello(HelloParams params) =>
      WireRequest._(rpcMethodHello, params.toJson(), HelloResult.fromJson);

  static WireRequest<HistoryResult> history(HistoryParams params) =>
      WireRequest._(rpcMethodHistory, params.toJson(), HistoryResult.fromJson);

  static WireRequest<LiveStatusResult> liveStatus(LiveStatusParams params) =>
      WireRequest._(
        rpcMethodLiveStatus,
        params.toJson(),
        LiveStatusResult.fromJson,
      );

  static WireRequest<LookAtScreenResult> lookAtScreen(
    LookAtScreenParams params,
  ) => WireRequest._(
    rpcMethodLookAtScreen,
    params.toJson(),
    LookAtScreenResult.fromJson,
  );

  static WireRequest<PairResult> pair(PairParams params) =>
      WireRequest._(rpcMethodPair, params.toJson(), PairResult.fromJson);

  static WireRequest<ReadConversationResult> readConversation(
    ReadConversationParams params,
  ) => WireRequest._(
    rpcMethodReadConversation,
    params.toJson(),
    ReadConversationResult.fromJson,
  );

  static WireRequest<ReadInboxResult> readInbox(ReadInboxParams params) =>
      WireRequest._(
        rpcMethodReadInbox,
        params.toJson(),
        ReadInboxResult.fromJson,
      );

  static WireRequest<RenameResult> rename(RenameParams params) =>
      WireRequest._(rpcMethodRename, params.toJson(), RenameResult.fromJson);

  static WireRequest<ReportPhoneActionResult> reportPhoneAction(
    ReportPhoneActionParams params,
  ) => WireRequest._(
    rpcMethodReportPhoneAction,
    params.toJson(),
    ReportPhoneActionResult.fromJson,
  );

  static WireRequest<RespondResult> respond(RespondParams params) =>
      WireRequest._(rpcMethodRespond, params.toJson(), RespondResult.fromJson);

  static WireRequest<SearchResult> search(SearchParams params) =>
      WireRequest._(rpcMethodSearch, params.toJson(), SearchResult.fromJson);

  static WireRequest<SendResult> send(SendParams params) =>
      WireRequest._(rpcMethodSend, params.toJson(), SendResult.fromJson);

  static WireRequest<ShareScreenResult> shareScreen(ShareScreenParams params) =>
      WireRequest._(
        rpcMethodShareScreen,
        params.toJson(),
        ShareScreenResult.fromJson,
      );

  static WireRequest<StartLiveResult> startLive(StartLiveParams params) =>
      WireRequest._(
        rpcMethodStartLive,
        params.toJson(),
        StartLiveResult.fromJson,
      );

  static WireRequest<StopResult> stop(StopParams params) =>
      WireRequest._(rpcMethodStop, params.toJson(), StopResult.fromJson);

  static WireRequest<SyncResult> sync(SyncParams params) =>
      WireRequest._(rpcMethodSync, params.toJson(), SyncResult.fromJson);

  static WireRequest<UploadChunkResult> uploadChunk(UploadChunkParams params) =>
      WireRequest._(
        rpcMethodUploadChunk,
        params.toJson(),
        UploadChunkResult.fromJson,
      );

  static WireRequest<UploadOffsetResult> uploadOffset(
    UploadOffsetParams params,
  ) => WireRequest._(
    rpcMethodUploadOffset,
    params.toJson(),
    UploadOffsetResult.fromJson,
  );
}

final class WireNotification {
  const new _(this.method, this.params);

  final String method;
  final Map<String, dynamic> params;

  factory visibility(VisibilityParams params) =>
      WireNotification._(rpcMethodVisibility, params.toJson());
}

T? dispatchWireEvent<T>(
  String method,
  Map<String, dynamic>? json, {

  required T Function(ActivityEventParams) activity,
  required T Function(ConversationEventParams) conversation,
  required T Function(ConversationReadEventParams) conversationRead,
  required T Function(DeltaEventParams) delta,
  required T Function(InboxCardWire) inbox,
  required T Function(MessageEventParams) message,
  required T Function(PendingMessageParams) pendingMessage,
  required T Function(PhoneActionEventParams) phoneAction,
  required T Function(PromptEventParams) prompt,
  required T Function(PromptClosedEventParams) promptClosed,
  required T Function(ScreenRequestEventParams) screenRequest,
  required T Function(SpokenLinesEventParams) spokenLines,
  required T Function(StepEventParams) step,
  required T Function(StepDeltaEventParams) stepDelta,
  required T Function(SyncedEventParams) synced,
  required T Function(TurnEventParams) turn,
  required T Function(String, Map<String, dynamic>) unknown,
}) => switch (method) {
  rpcEventActivity =>
    json == null ? null : activity(ActivityEventParams.fromJson(json)),
  rpcEventConversation =>
    json == null ? null : conversation(ConversationEventParams.fromJson(json)),
  rpcEventConversationRead =>
    json == null
        ? null
        : conversationRead(ConversationReadEventParams.fromJson(json)),
  rpcEventDelta => json == null ? null : delta(DeltaEventParams.fromJson(json)),
  rpcEventInbox => json == null ? null : inbox(InboxCardWire.fromJson(json)),
  rpcEventMessage =>
    json == null ? null : message(MessageEventParams.fromJson(json)),
  rpcEventPendingMessage =>
    json == null ? null : pendingMessage(PendingMessageParams.fromJson(json)),
  rpcEventPhoneAction =>
    json == null ? null : phoneAction(PhoneActionEventParams.fromJson(json)),
  rpcEventPrompt =>
    json == null ? null : prompt(PromptEventParams.fromJson(json)),
  rpcEventPromptClosed =>
    json == null ? null : promptClosed(PromptClosedEventParams.fromJson(json)),
  rpcEventScreenRequest =>
    json == null
        ? null
        : screenRequest(ScreenRequestEventParams.fromJson(json)),
  rpcEventSpokenLines =>
    json == null ? null : spokenLines(SpokenLinesEventParams.fromJson(json)),
  rpcEventStep => json == null ? null : step(StepEventParams.fromJson(json)),
  rpcEventStepDelta =>
    json == null ? null : stepDelta(StepDeltaEventParams.fromJson(json)),
  rpcEventSynced =>
    json == null ? null : synced(SyncedEventParams.fromJson(json)),
  rpcEventTurn => json == null ? null : turn(TurnEventParams.fromJson(json)),
  _ => unknown(method, json ?? const {}),
};
