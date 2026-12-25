import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class const PairCredentials({
  required final String deviceId,
  required final String deviceSecret,
  required final String previewKey,
}) {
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
final class const LiveStatus({
  required final bool? isSignedIn,
  required final List<String> voices,
  required final String defaultVoice,
});

@immutable
final class const SendReceipt({
  required final bool deduplicated,
  final bool pending = false,
  final List<ChatAttachment> attachments = const [],
}) {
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
final class const RpcConversationSummary({
  required final String conversationId,
  required final int updatedAtMs,
  required final int latestMessageId,
  required final String latestMessagePreview,
  final String? title,
  final String? emoji,
  final int? lastReadMessageId,
}) {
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
final class const RpcPromptChoice({
  required final String label,
  final bool recommended = false,
}) {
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
final class const RpcPromptAction({
  required final String label,
  required final String choice,
  required final RpcPromptActionStyle style,
}) {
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
final class const RpcModelPickerModel({
  required final String modelId,
  final bool isCurrent = false,
  final String? usageBadge,
});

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
final class const RpcChoicePickerOption({
  required final String value,
  required final String label,
  final bool isCurrent = false,
});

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
final class const RpcActivePrompt({
  required final String promptId,
  required final String conversationId,
  required final RpcPromptKind kind,
  required final int timestampMs,
  final RpcQuestionPrompt? question,
  final RpcApprovalPrompt? approval,
  final RpcModelPickerPrompt? modelPicker,
  final RpcChoicePickerPrompt? choicePicker,
  final RpcSlashConfirmPrompt? slashConfirm,
}) {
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
final class const RpcActivityStep({
  required final String stepId,
  required final RpcStepKind kind,
  required final RpcStepStatus status,
  final int? durationMs,
  final String? text,
  final String? toolName,
  final String? arguments,
  final String? result,
  final String? error,
}) {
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
sealed class const RpcServerEvent({final String? eventId});

@immutable
final class const PendingMessageServerEvent({
  required final String conversationId,
  required final String clientMessageId,
  required final String text,
  required final bool isQueued,
  required final bool removed,
  required final List<ChatAttachment> attachments,
}) extends RpcServerEvent;

@immutable
final class const InboxServerEvent({
  required final InboxCard card,
  super.eventId,
}) extends RpcServerEvent;

@immutable
final class const TurnServerEvent({
  required final String conversationId,
  required final RpcTurnStatus status,
  required final int timestampMs,
  final String? clientMessageId,
  final String? error,
  super.eventId,
}) extends RpcServerEvent {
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
final class const MessageServerEvent({
  required final String conversationId,
  required final RpcMessageRole role,
  required final String content,
  required final int timestampMs,
  final List<RpcActivityStep>? steps,
  final int? messageId,
  final String? clientMessageId,
  final List<ChatAttachment> attachments = const [],
  final List<String> mergedClientMessageIds = const [],
  final List<int> steeringLines = const [],
  final List<SpokenLine> spokenLines = const [],
  super.eventId,
}) extends RpcServerEvent {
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
final class const SpokenLinesServerEvent({
  required final String conversationId,
  required final int messageId,
  required final List<SpokenLine> lines,
}) extends RpcServerEvent;

@immutable
final class const DeltaServerEvent({
  required final String conversationId,
  required final String delta,
  final bool reset = false,
}) extends RpcServerEvent {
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
final class const StepServerEvent({
  required final String conversationId,
  required final RpcActivityStep step,
}) extends RpcServerEvent {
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
final class const StepDeltaServerEvent({
  required final String conversationId,
  required final String stepId,
  required final String delta,
}) extends RpcServerEvent {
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
final class const ConversationReadServerEvent({
  required final String conversationId,
  required final int throughId,
}) extends RpcServerEvent;

@immutable
final class const ConversationServerEvent({
  required final String conversationId,
  required final RpcConversationAction action,
  required final int timestampMs,
  final String? title,
  final String? emoji,
  final int? latestMessageId,
  final int? updatedAtMs,
}) extends RpcServerEvent {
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
final class const PromptServerEvent({
  required final RpcActivePrompt prompt,
  super.eventId,
}) extends RpcServerEvent {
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
final class const PromptClosedServerEvent(final String promptId)
    extends RpcServerEvent {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PromptClosedServerEvent && other.promptId == promptId);

  @override
  int get hashCode => promptId.hashCode;
}

@immutable
final class const ScreenRequestServerEvent({
  required final String requestId,
  required final String conversationId,
  required final bool picture,
}) extends RpcServerEvent;

final class const PhoneActionServerEvent({
  required final String requestId,
  required final String conversationId,

  /// Null when Apollo can't tell what to do.
  required final PhoneAction? action,
}) extends RpcServerEvent;

@immutable
final class const RelayConnectionTarget._(
  final Uri relayUri,
  final String mailboxId,
  final String _identityParam,
  final String _identity,
  final String? relayPassword,
) {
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

  Uri toWebSocketUri() => relayUri.replace(
    path: '${relayUri.path}$relayAppPathPrefix/$mailboxId',
    queryParameters: {_identityParam: _identity},
  );
}
