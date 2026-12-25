import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class PairCredentials {
  const new({
    required this.deviceId,
    required this.deviceSecret,
    required this.previewKey,
  });

  final String deviceId;
  final String deviceSecret;
  final String previewKey;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PairCredentials &&
            other.deviceId == deviceId &&
            other.deviceSecret == deviceSecret &&
            other.previewKey == previewKey);
  }

  @override
  int get hashCode => Object.hash(deviceId, deviceSecret, previewKey);

  @override
  String toString() => 'PairCredentials(deviceId: $deviceId)';
}

/// `isSignedIn` is null when Hermes can't tell.
@immutable
final class LiveStatus {
  const new({
    required this.isSignedIn,
    required this.voices,
    required this.defaultVoice,
  });

  final bool? isSignedIn;
  final List<String> voices;
  final String defaultVoice;
}

@immutable
final class SendReceipt {
  const new({
    required this.deduplicated,
    this.pending = false,
    this.attachments = const [],
  });

  final bool deduplicated;
  final bool pending;
  final List<ChatAttachment> attachments;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SendReceipt &&
            other.deduplicated == deduplicated &&
            other.pending == pending &&
            listsEqual(attachments, other.attachments));
  }

  @override
  int get hashCode =>
      Object.hash(deduplicated, pending, Object.hashAll(attachments));

  @override
  String toString() =>
      'SendReceipt(deduplicated: $deduplicated, pending: $pending, '
      'attachments: ${attachments.length})';
}

enum RpcTurnStatus { started, finished, stopped, failed }

enum RpcMessageRole { user, assistant }

enum RpcConversationAction { created, updated, deleted }

enum RpcStepKind { thought, tool }

enum RpcStepStatus { running, completed, failed }

@immutable
final class RpcConversationSummary {
  const new({
    required this.conversationId,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.lastReadMessageId,
    this.latestMessagePreview,
  });

  final String conversationId;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final int? lastReadMessageId;
  final String? latestMessagePreview;
  final int createdAtMs;
  final int updatedAtMs;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcConversationSummary &&
            other.conversationId == conversationId &&
            other.title == title &&
            other.emoji == emoji &&
            other.latestMessageId == latestMessageId &&
            other.lastReadMessageId == lastReadMessageId &&
            other.latestMessagePreview == latestMessagePreview &&
            other.createdAtMs == createdAtMs &&
            other.updatedAtMs == updatedAtMs);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    createdAtMs,
    updatedAtMs,
  );

  @override
  String toString() =>
      'RpcConversationSummary(conversationId: $conversationId, '
      'title: $title, emoji: $emoji, latestMessageId: $latestMessageId, '
      'updatedAtMs: $updatedAtMs)';
}

enum RpcPromptKind {
  question,
  approval,
  modelPicker,
  choicePicker,
  slashConfirm,
}

enum RpcPromptActionStyle { primary, secondary, danger }

@immutable
final class RpcPromptChoice {
  const new({required this.label, this.recommended = false});

  final String label;
  final bool recommended;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcPromptChoice &&
            other.label == label &&
            other.recommended == recommended);
  }

  @override
  int get hashCode => Object.hash(label, recommended);

  @override
  String toString() =>
      'RpcPromptChoice(label: $label, recommended: $recommended)';
}

@immutable
final class RpcQuestionPrompt {
  new({
    required this.question,
    List<RpcPromptChoice> choices = const [],
    this.multiSelect = false,
  }) : choices = List<RpcPromptChoice>.unmodifiable(choices);

  final String question;
  final List<RpcPromptChoice> choices;
  final bool multiSelect;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcQuestionPrompt &&
            other.question == question &&
            other.multiSelect == multiSelect &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode =>
      Object.hash(question, Object.hashAll(choices), multiSelect);

  @override
  String toString() =>
      'RpcQuestionPrompt(choices: ${choices.length}, '
      'multiSelect: $multiSelect)';
}

@immutable
final class RpcApprovalAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final RpcPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcApprovalAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);

  @override
  String toString() =>
      'RpcApprovalAction(label: $label, choice: $choice, style: $style)';
}

@immutable
final class RpcApprovalPrompt {
  new({
    required this.command,
    required List<RpcApprovalAction> actions,
    this.reason,
    this.timeoutSeconds,
  }) : actions = List<RpcApprovalAction>.unmodifiable(actions);

  final String command;
  final String? reason;
  final List<RpcApprovalAction> actions;
  final int? timeoutSeconds;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcApprovalPrompt &&
            other.command == command &&
            other.reason == reason &&
            other.timeoutSeconds == timeoutSeconds &&
            listsEqual(other.actions, actions));
  }

  @override
  int get hashCode =>
      Object.hash(command, reason, Object.hashAll(actions), timeoutSeconds);

  @override
  String toString() =>
      'RpcApprovalPrompt(reason: $reason, actions: ${actions.length}, '
      'timeoutSeconds: $timeoutSeconds)';
}

@immutable
final class RpcModelPickerModel {
  const new({
    required this.modelId,
    required this.label,
    this.isCurrent = false,
    this.usageBadge,
  });

  final String modelId;
  final String label;
  final bool isCurrent;
  final String? usageBadge;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcModelPickerModel &&
            other.modelId == modelId &&
            other.label == label &&
            other.isCurrent == isCurrent &&
            other.usageBadge == usageBadge);
  }

  @override
  int get hashCode => Object.hash(modelId, label, isCurrent, usageBadge);

  @override
  String toString() =>
      'RpcModelPickerModel(modelId: $modelId, isCurrent: $isCurrent)';
}

@immutable
final class RpcModelPickerProvider {
  new({
    required this.slug,
    required this.name,
    required this.totalModels,
    List<RpcModelPickerModel> models = const [],
    this.isCurrent = false,
    this.planLine,
  }) : models = List<RpcModelPickerModel>.unmodifiable(models);

  final String slug;
  final String name;
  final bool isCurrent;
  final int totalModels;
  final String? planLine;
  final List<RpcModelPickerModel> models;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcModelPickerProvider &&
            other.slug == slug &&
            other.name == name &&
            other.isCurrent == isCurrent &&
            other.totalModels == totalModels &&
            other.planLine == planLine &&
            listsEqual(other.models, models));
  }

  @override
  int get hashCode => Object.hash(
    slug,
    name,
    isCurrent,
    totalModels,
    planLine,
    Object.hashAll(models),
  );

  @override
  String toString() =>
      'RpcModelPickerProvider(slug: $slug, models: ${models.length}, '
      'isCurrent: $isCurrent)';
}

@immutable
final class RpcModelPickerPrompt {
  new({
    required List<RpcModelPickerProvider> providers,
    this.currentModel,
    this.currentProviderName,
  }) : providers = List<RpcModelPickerProvider>.unmodifiable(providers);

  final String? currentModel;
  final String? currentProviderName;
  final List<RpcModelPickerProvider> providers;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcModelPickerPrompt &&
            other.currentModel == currentModel &&
            other.currentProviderName == currentProviderName &&
            listsEqual(other.providers, providers));
  }

  @override
  int get hashCode =>
      Object.hash(currentModel, currentProviderName, Object.hashAll(providers));

  @override
  String toString() =>
      'RpcModelPickerPrompt(currentModel: $currentModel, '
      'providers: ${providers.length})';
}

@immutable
final class RpcChoicePickerOption {
  const new({required this.value, required this.label, this.isCurrent = false});

  final String value;
  final String label;
  final bool isCurrent;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcChoicePickerOption &&
            other.value == value &&
            other.label == label &&
            other.isCurrent == isCurrent);
  }

  @override
  int get hashCode => Object.hash(value, label, isCurrent);

  @override
  String toString() =>
      'RpcChoicePickerOption(value: $value, isCurrent: $isCurrent)';
}

@immutable
final class RpcChoicePickerPrompt {
  new({
    required this.title,
    required List<RpcChoicePickerOption> choices,
    this.subtitle,
    this.isOffer = false,
  }) : choices = List<RpcChoicePickerOption>.unmodifiable(choices);

  final String title;
  final String? subtitle;
  final List<RpcChoicePickerOption> choices;
  final bool isOffer;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcChoicePickerPrompt &&
            other.title == title &&
            other.subtitle == subtitle &&
            other.isOffer == isOffer &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode =>
      Object.hash(title, subtitle, Object.hashAll(choices), isOffer);

  @override
  String toString() =>
      'RpcChoicePickerPrompt(title: $title, choices: ${choices.length}, '
      'isOffer: $isOffer)';
}

@immutable
final class RpcSlashConfirmAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final RpcPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcSlashConfirmAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);

  @override
  String toString() =>
      'RpcSlashConfirmAction(label: $label, choice: $choice, style: $style)';
}

@immutable
final class RpcSlashConfirmPrompt {
  new({
    required this.title,
    required this.message,
    required List<RpcSlashConfirmAction> actions,
  }) : actions = List<RpcSlashConfirmAction>.unmodifiable(actions);

  final String title;
  final String message;
  final List<RpcSlashConfirmAction> actions;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcSlashConfirmPrompt &&
            other.title == title &&
            other.message == message &&
            listsEqual(other.actions, actions));
  }

  @override
  int get hashCode => Object.hash(title, message, Object.hashAll(actions));

  @override
  String toString() =>
      'RpcSlashConfirmPrompt(title: $title, actions: ${actions.length})';
}

@immutable
final class RpcSlashCommand {
  new({
    required this.name,
    required this.description,
    List<String> aliases = const [],
    this.argsHint,
    List<String> subcommands = const [],
  }) : aliases = List<String>.unmodifiable(aliases),
       subcommands = List<String>.unmodifiable(subcommands);

  final String name;
  final String description;
  final List<String> aliases;
  final String? argsHint;
  final List<String> subcommands;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcSlashCommand &&
            other.name == name &&
            other.description == description &&
            other.argsHint == argsHint &&
            listsEqual(other.aliases, aliases) &&
            listsEqual(other.subcommands, subcommands));
  }

  @override
  int get hashCode => Object.hash(
    name,
    description,
    Object.hashAll(aliases),
    argsHint,
    Object.hashAll(subcommands),
  );

  @override
  String toString() =>
      'RpcSlashCommand(name: $name, aliases: ${aliases.length}, '
      'subcommands: ${subcommands.length})';
}

@immutable
final class RpcActivePrompt {
  const new({
    required this.promptId,
    required this.conversationId,
    required this.kind,
    required this.timestampMs,
    this.question,
    this.approval,
    this.modelPicker,
    this.choicePicker,
    this.slashConfirm,
  });

  final String promptId;
  final String conversationId;
  final RpcPromptKind kind;
  final int timestampMs;
  final RpcQuestionPrompt? question;
  final RpcApprovalPrompt? approval;
  final RpcModelPickerPrompt? modelPicker;
  final RpcChoicePickerPrompt? choicePicker;
  final RpcSlashConfirmPrompt? slashConfirm;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcActivePrompt &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.kind == kind &&
            other.timestampMs == timestampMs &&
            other.question == question &&
            other.approval == approval &&
            other.modelPicker == modelPicker &&
            other.choicePicker == choicePicker &&
            other.slashConfirm == slashConfirm);
  }

  @override
  int get hashCode => Object.hash(
    promptId,
    conversationId,
    kind,
    timestampMs,
    question,
    approval,
    modelPicker,
    choicePicker,
    slashConfirm,
  );

  @override
  String toString() =>
      'RpcActivePrompt(promptId: $promptId, conversationId: $conversationId, '
      'kind: $kind, timestampMs: $timestampMs)';
}

@immutable
final class SyncSnapshot {
  new({
    required List<RpcConversationSummary> conversations,
    this.conversationCursor,
    this.inboxRevision = 0,
    this.resetConversations = true,
    this.continuation,
    List<String> deletedConversationIds = const [],
    List<String> closedPromptIds = const [],
    List<RpcActivePrompt> prompts = const [],
    List<InboxCard> inbox = const [],
  }) : conversations = List<RpcConversationSummary>.unmodifiable(conversations),
       prompts = List<RpcActivePrompt>.unmodifiable(prompts),
       inbox = List<InboxCard>.unmodifiable(inbox),
       deletedConversationIds = List.unmodifiable(deletedConversationIds),
       closedPromptIds = List.unmodifiable(closedPromptIds);

  final String? conversationCursor;
  final int inboxRevision;
  final bool resetConversations;
  final int? continuation;
  final List<String> deletedConversationIds;
  final List<String> closedPromptIds;

  final List<RpcConversationSummary> conversations;
  final List<RpcActivePrompt> prompts;
  final List<InboxCard> inbox;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is SyncSnapshot &&
        conversationCursor == other.conversationCursor &&
        inboxRevision == other.inboxRevision &&
        resetConversations == other.resetConversations &&
        continuation == other.continuation &&
        listsEqual(deletedConversationIds, other.deletedConversationIds) &&
        listsEqual(closedPromptIds, other.closedPromptIds) &&
        listsEqual(conversations, other.conversations) &&
        listsEqual(prompts, other.prompts) &&
        listsEqual(inbox, other.inbox);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(conversations),
    Object.hashAll(prompts),
    Object.hashAll(inbox),
    conversationCursor,
    inboxRevision,
    resetConversations,
    continuation,
    Object.hashAll(deletedConversationIds),
    Object.hashAll(closedPromptIds),
  );

  @override
  String toString() =>
      'SyncSnapshot(conversations: ${conversations.length}, '
      'prompts: ${prompts.length}, inbox: ${inbox.length})';
}

@immutable
final class RpcActivityStep {
  const new({
    required this.stepId,
    required this.kind,
    required this.status,
    required this.timestampMs,
    this.durationMs,
    this.text,
    this.toolName,
    this.arguments,
    this.result,
    this.error,
  });

  final String stepId;
  final RpcStepKind kind;
  final RpcStepStatus status;
  final int timestampMs;
  final int? durationMs;
  final String? text;
  final String? toolName;
  final String? arguments;
  final String? result;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcActivityStep &&
            other.stepId == stepId &&
            other.kind == kind &&
            other.status == status &&
            other.timestampMs == timestampMs &&
            other.durationMs == durationMs &&
            other.text == text &&
            other.toolName == toolName &&
            other.arguments == arguments &&
            other.result == result &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    stepId,
    kind,
    status,
    timestampMs,
    durationMs,
    text,
    toolName,
    arguments,
    result,
    error,
  );

  @override
  String toString() =>
      'RpcActivityStep(stepId: $stepId, kind: $kind, status: $status, '
      'toolName: $toolName, durationMs: $durationMs)';
}

@immutable
final class RpcHistoryMessage {
  new({
    required this.messageId,
    required this.role,
    required this.content,
    required this.timestampMs,
    this.clientMessageId,
    List<String> mergedClientMessageIds = const [],
    List<int> steeringLines = const [],
    List<SpokenLine> spokenLines = const [],
    List<RpcActivityStep> steps = const [],
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments),
       mergedClientMessageIds = List.unmodifiable(mergedClientMessageIds),
       steeringLines = List.unmodifiable(steeringLines),
       spokenLines = List.unmodifiable(spokenLines),
       steps = List<RpcActivityStep>.unmodifiable(steps);

  final int messageId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final String? clientMessageId;
  final List<String> mergedClientMessageIds;
  final List<int> steeringLines;
  final List<SpokenLine> spokenLines;
  final List<RpcActivityStep> steps;
  final List<ChatAttachment> attachments;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcHistoryMessage &&
            other.messageId == messageId &&
            other.role == role &&
            other.content == content &&
            other.timestampMs == timestampMs &&
            other.clientMessageId == clientMessageId &&
            listsEqual(mergedClientMessageIds, other.mergedClientMessageIds) &&
            listsEqual(steeringLines, other.steeringLines) &&
            listsEqual(spokenLines, other.spokenLines) &&
            listsEqual(attachments, other.attachments) &&
            listsEqual(other.steps, steps));
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    role,
    content,
    timestampMs,
    clientMessageId,
    Object.hashAll(steps),
    Object.hashAll(mergedClientMessageIds),
    Object.hashAll(steeringLines),
    Object.hashAll(spokenLines),
    Object.hashAll(attachments),
  );

  @override
  String toString() =>
      'RpcHistoryMessage(messageId: $messageId, role: $role, '
      'timestampMs: $timestampMs, clientMessageId: $clientMessageId, '
      'steps: ${steps.length})';
}

@immutable
final class RpcHistoryPage {
  new({
    required List<RpcHistoryMessage> messages,
    required this.hasMore,
    required this.unchanged,
  }) : messages = List<RpcHistoryMessage>.unmodifiable(messages);

  final List<RpcHistoryMessage> messages;
  final bool hasMore;
  final bool unchanged;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcHistoryPage &&
            other.hasMore == hasMore &&
            other.unchanged == unchanged &&
            listsEqual(other.messages, messages));
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(messages), hasMore, unchanged);

  @override
  String toString() =>
      'RpcHistoryPage(messages: ${messages.length}, hasMore: $hasMore, '
      'unchanged: $unchanged)';
}

@immutable
sealed class RpcServerEvent {
  const new({this.eventId});

  final String? eventId;
}

@immutable
final class PendingMessageServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.clientMessageId,
    required this.text,
    required this.isQueued,
    required this.removed,
    required this.attachments,
  });

  final String conversationId;
  final String clientMessageId;
  final String text;
  final bool isQueued;
  final bool removed;
  final List<ChatAttachment> attachments;
}

@immutable
final class InboxServerEvent extends RpcServerEvent {
  const new({required this.card, super.eventId});

  final InboxCard card;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InboxServerEvent &&
          other.eventId == eventId &&
          other.card == card);

  @override
  int get hashCode => Object.hash(card, eventId);
}

@immutable
final class TurnServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.status,
    required this.timestampMs,
    this.clientMessageId,
    this.error,
    super.eventId,
  });

  final String conversationId;
  final RpcTurnStatus status;
  final int timestampMs;
  final String? clientMessageId;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TurnServerEvent &&
            other.eventId == eventId &&
            other.conversationId == conversationId &&
            other.status == status &&
            other.timestampMs == timestampMs &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    status,
    timestampMs,
    clientMessageId,
    error,
    eventId,
  );

  @override
  String toString() =>
      'TurnServerEvent(conversationId: $conversationId, status: $status, '
      'timestampMs: $timestampMs, clientMessageId: $clientMessageId, '
      'error: $error)';
}

@immutable
final class MessageServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.role,
    required this.content,
    required this.timestampMs,
    this.steps,
    this.messageId,
    this.clientMessageId,
    this.attachments = const [],
    this.mergedClientMessageIds = const [],
    this.steeringLines = const [],
    this.spokenLines = const [],
    super.eventId,
  });

  final String conversationId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final int? messageId;
  final String? clientMessageId;
  final List<ChatAttachment> attachments;
  final List<String> mergedClientMessageIds;
  final List<int> steeringLines;
  final List<SpokenLine> spokenLines;

  final List<RpcActivityStep>? steps;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MessageServerEvent &&
            listsEqual(steps, other.steps) &&
            other.eventId == eventId &&
            other.conversationId == conversationId &&
            other.role == role &&
            other.content == content &&
            other.timestampMs == timestampMs &&
            other.messageId == messageId &&
            listsEqual(attachments, other.attachments) &&
            listsEqual(mergedClientMessageIds, other.mergedClientMessageIds) &&
            listsEqual(steeringLines, other.steeringLines) &&
            listsEqual(spokenLines, other.spokenLines) &&
            other.clientMessageId == clientMessageId);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    role,
    content,
    timestampMs,
    messageId,
    clientMessageId,
    eventId,
    Object.hashAll(attachments),
    steps == null ? null : Object.hashAll(steps!),
    Object.hashAll(mergedClientMessageIds),
    Object.hashAll(steeringLines),
    Object.hashAll(spokenLines),
  );

  @override
  String toString() =>
      'MessageServerEvent(conversationId: $conversationId, role: $role, '
      'timestampMs: $timestampMs, messageId: $messageId, '
      'clientMessageId: $clientMessageId)';
}

@immutable
final class SpokenLinesServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.messageId,
    required this.lines,
  });

  final String conversationId;
  final int messageId;
  final List<SpokenLine> lines;

  @override
  bool operator ==(Object other) =>
      other is SpokenLinesServerEvent &&
      other.conversationId == conversationId &&
      other.messageId == messageId &&
      listsEqual(lines, other.lines);

  @override
  int get hashCode =>
      Object.hash(conversationId, messageId, Object.hashAll(lines));
}

@immutable
final class DeltaServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.delta,
    this.reset = false,
  });

  final String conversationId;
  final String delta;
  final bool reset;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DeltaServerEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, reset);

  @override
  String toString() =>
      'DeltaServerEvent(conversationId: $conversationId, reset: $reset)';
}

@immutable
final class StepServerEvent extends RpcServerEvent {
  const new({required this.conversationId, required this.step});

  final String conversationId;
  final RpcActivityStep step;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StepServerEvent &&
            other.conversationId == conversationId &&
            other.step == step);
  }

  @override
  int get hashCode => Object.hash(conversationId, step);

  @override
  String toString() =>
      'StepServerEvent(conversationId: $conversationId, step: $step)';
}

@immutable
final class StepDeltaServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.stepId,
    required this.delta,
  });

  final String conversationId;
  final String stepId;
  final String delta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StepDeltaServerEvent &&
            other.conversationId == conversationId &&
            other.stepId == stepId &&
            other.delta == delta);
  }

  @override
  int get hashCode => Object.hash(conversationId, stepId, delta);

  @override
  String toString() =>
      'StepDeltaServerEvent(conversationId: $conversationId, '
      'stepId: $stepId)';
}

@immutable
final class ConversationReadServerEvent extends RpcServerEvent {
  const new({required this.conversationId, required this.throughId});

  final String conversationId;
  final int throughId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ConversationReadServerEvent &&
          other.conversationId == conversationId &&
          other.throughId == throughId);

  @override
  int get hashCode => Object.hash(conversationId, throughId);

  @override
  String toString() =>
      'ConversationReadServerEvent(conversationId: $conversationId, '
      'throughId: $throughId)';
}

@immutable
final class ConversationServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.action,
    required this.timestampMs,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.createdAtMs,
    this.updatedAtMs,
  });

  final String conversationId;
  final RpcConversationAction action;
  final int timestampMs;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final int? createdAtMs;
  final int? updatedAtMs;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ConversationServerEvent &&
            other.conversationId == conversationId &&
            other.action == action &&
            other.timestampMs == timestampMs &&
            other.title == title &&
            other.emoji == emoji &&
            other.latestMessageId == latestMessageId &&
            other.createdAtMs == createdAtMs &&
            other.updatedAtMs == updatedAtMs);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    action,
    timestampMs,
    title,
    emoji,
    latestMessageId,
    createdAtMs,
    updatedAtMs,
  );

  @override
  String toString() =>
      'ConversationServerEvent(conversationId: $conversationId, '
      'action: $action, title: $title, emoji: $emoji, '
      'timestampMs: $timestampMs)';
}

@immutable
final class PromptServerEvent extends RpcServerEvent {
  const new({required this.prompt, super.eventId});

  final RpcActivePrompt prompt;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PromptServerEvent &&
            other.eventId == eventId &&
            other.prompt == prompt);
  }

  @override
  int get hashCode => Object.hash(prompt, eventId);

  @override
  String toString() => 'PromptServerEvent(prompt: $prompt)';
}

@immutable
final class PromptClosedServerEvent extends RpcServerEvent {
  const new(this.promptId);

  final String promptId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PromptClosedServerEvent && other.promptId == promptId);

  @override
  int get hashCode => promptId.hashCode;

  @override
  String toString() => 'PromptClosedServerEvent(promptId: $promptId)';
}

@immutable
final class ScreenRequestServerEvent extends RpcServerEvent {
  const new({
    required this.requestId,
    required this.conversationId,
    required this.picture,
  });

  final String requestId;
  final String conversationId;
  final bool picture;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScreenRequestServerEvent &&
          other.requestId == requestId &&
          other.conversationId == conversationId &&
          other.picture == picture);

  @override
  int get hashCode => Object.hash(requestId, conversationId, picture);

  @override
  String toString() =>
      'ScreenRequestServerEvent(requestId: $requestId, '
      'conversationId: $conversationId, picture: $picture)';
}

final class PhoneActionServerEvent extends RpcServerEvent {
  const new({
    required this.requestId,
    required this.conversationId,
    required this.action,
  });

  final String requestId;
  final String conversationId;

  /// Null when Apollo can't tell what to do.
  final PhoneAction? action;
}

@immutable
final class RelayConnectionTarget {
  const new device({
    required Uri relayUri,
    required String mailboxId,
    required String deviceId,
    String? relayPassword,
  }) : this._(
         relayUri,
         mailboxId,
         relayDeviceIdQueryParam,
         deviceId,
         relayPassword,
       );

  const new pairing({
    required Uri relayUri,
    required String mailboxId,
    required String challengeId,
    String? relayPassword,
  }) : this._(
         relayUri,
         mailboxId,
         relayChallengeIdQueryParam,
         challengeId,
         relayPassword,
       );

  const new _(
    this.relayUri,
    this.mailboxId,
    this._identityParam,
    this._identity,
    this.relayPassword,
  );

  final Uri relayUri;
  final String mailboxId;
  final String? relayPassword;
  final String _identityParam;
  final String _identity;

  Uri toWebSocketUri() => relayUri.replace(
    path: '${relayUri.path}$relayAppPathPrefix/$mailboxId',
    queryParameters: {_identityParam: _identity},
  );
}
