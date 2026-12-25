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
}

enum RpcTurnStatus { started, finished, stopped, failed }

enum RpcMessageRole { user, assistant }

enum RpcConversationAction { updated, deleted }

enum RpcStepKind { thought, tool }

enum RpcStepStatus { running, completed, failed }

@immutable
final class RpcConversationSummary {
  const new({
    required this.conversationId,
    required this.updatedAtMs,
    required this.latestMessageId,
    required this.latestMessagePreview,
    this.title,
    this.emoji,
    this.lastReadMessageId,
  });

  final String conversationId;
  final String? title;
  final String? emoji;
  final int latestMessageId;
  final int? lastReadMessageId;
  final String latestMessagePreview;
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
    updatedAtMs,
  );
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
}

@immutable
final class RpcPromptAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final RpcPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcPromptAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);
}

@immutable
final class RpcApprovalPrompt {
  new({
    required this.command,
    required List<RpcPromptAction> actions,
    this.reason,
    this.timeoutSeconds,
  }) : actions = List<RpcPromptAction>.unmodifiable(actions);

  final String command;
  final String? reason;
  final List<RpcPromptAction> actions;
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
}

@immutable
final class RpcModelPickerModel {
  const new({required this.modelId, this.isCurrent = false, this.usageBadge});

  final String modelId;
  final bool isCurrent;
  final String? usageBadge;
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
}

@immutable
final class RpcChoicePickerOption {
  const new({required this.value, required this.label, this.isCurrent = false});

  final String value;
  final String label;
  final bool isCurrent;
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
}

@immutable
final class RpcSlashConfirmPrompt {
  new({
    required this.title,
    required this.message,
    required List<RpcPromptAction> actions,
  }) : actions = List<RpcPromptAction>.unmodifiable(actions);

  final String title;
  final String message;
  final List<RpcPromptAction> actions;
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
}

@immutable
final class SyncSnapshot {
  new({
    required List<RpcConversationSummary> conversations,
    required this.conversationCursor,
    required this.inboxRevision,
    required this.resetConversations,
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

  final String conversationCursor;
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
}

@immutable
final class RpcActivityStep {
  const new({
    required this.stepId,
    required this.kind,
    required this.status,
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
    durationMs,
    text,
    toolName,
    arguments,
    result,
    error,
  );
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
}

@immutable
final class ConversationReadServerEvent extends RpcServerEvent {
  const new({required this.conversationId, required this.throughId});

  final String conversationId;
  final int throughId;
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
    this.updatedAtMs,
  });

  final String conversationId;
  final RpcConversationAction action;
  final int timestampMs;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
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
    updatedAtMs,
  );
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
