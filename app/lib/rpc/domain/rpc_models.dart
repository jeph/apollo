import 'dart:typed_data';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class const PairCredentials({
  required final String deviceId,
  required final String deviceSecret,
  required final String previewKey,
}) with ValueEquality {
  @override
  List<Object?> get fields => [deviceId, deviceSecret, previewKey];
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
}) with ValueEquality {
  @override
  List<Object?> get fields => [deduplicated, pending, attachments];
}

enum RpcTurnStatus { started, finished, stopped, failed }

enum RpcMessageRole { user, assistant }

enum RpcConversationAction { updated, deleted }

enum RpcStepKind { thought, tool, status }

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
}) with ValueEquality {
  @override
  List<Object?> get fields => [
    conversationId,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    updatedAtMs,
  ];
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
}) with ValueEquality {
  @override
  List<Object?> get fields => [label, recommended];
}

@immutable
final class RpcQuestionPrompt with ValueEquality {
  new({
    required this.question,
    List<RpcPromptChoice> choices = const [],
    this.multiSelect = false,
  }) : choices = List<RpcPromptChoice>.unmodifiable(choices);

  final String question;
  final List<RpcPromptChoice> choices;
  final bool multiSelect;

  @override
  List<Object?> get fields => [question, multiSelect, choices];
}

@immutable
final class const RpcPromptAction({
  required final String label,
  required final String choice,
  required final RpcPromptActionStyle style,
}) with ValueEquality {
  @override
  List<Object?> get fields => [label, choice, style];
}

@immutable
final class RpcApprovalPrompt with ValueEquality {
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
  List<Object?> get fields => [command, reason, timeoutSeconds, actions];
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
final class RpcSlashCommand with ValueEquality {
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
  List<Object?> get fields => [
    name,
    description,
    argsHint,
    aliases,
    subcommands,
  ];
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
}) with ValueEquality {
  @override
  List<Object?> get fields => [
    promptId,
    conversationId,
    kind,
    timestampMs,
    question,
    approval,
    modelPicker,
    choicePicker,
    slashConfirm,
  ];
}

@immutable
final class SyncSnapshot with ValueEquality {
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
  List<Object?> get fields => [
    conversationCursor,
    inboxRevision,
    resetConversations,
    continuation,
    deletedConversationIds,
    closedPromptIds,
    conversations,
    prompts,
    inbox,
  ];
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
}) with ValueEquality {
  @override
  List<Object?> get fields => [
    stepId,
    kind,
    status,
    durationMs,
    text,
    toolName,
    arguments,
    result,
    error,
  ];
}

@immutable
final class RpcMessage with ValueEquality {
  new({
    required this.role,
    required this.content,
    required this.timestampMs,
    this.messageId,
    this.clientMessageId,
    List<String> mergedClientMessageIds = const [],
    List<int> steeringLines = const [],
    List<SpokenLine> spokenLines = const [],
    List<RpcActivityStep>? steps,
    List<ChatAttachment> attachments = const [],
    this.isUnfinished = false,
  }) : attachments = List.unmodifiable(attachments),
       mergedClientMessageIds = List.unmodifiable(mergedClientMessageIds),
       steeringLines = List.unmodifiable(steeringLines),
       spokenLines = List.unmodifiable(spokenLines),
       steps = steps == null ? null : List.unmodifiable(steps);

  final int? messageId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final String? clientMessageId;
  final List<String> mergedClientMessageIds;
  final List<int> steeringLines;
  final List<SpokenLine> spokenLines;
  final List<RpcActivityStep>? steps;
  final List<ChatAttachment> attachments;
  final bool isUnfinished;

  @override
  List<Object?> get fields => [
    isUnfinished,
    messageId,
    role,
    content,
    timestampMs,
    clientMessageId,
    mergedClientMessageIds,
    steeringLines,
    spokenLines,
    attachments,
    steps,
  ];
}

@immutable
final class RpcHistoryPage with ValueEquality {
  new({
    required List<RpcMessage> messages,
    required this.hasMore,
    required this.unchanged,
  }) : messages = List<RpcMessage>.unmodifiable(messages);

  final List<RpcMessage> messages;
  final bool hasMore;
  final bool unchanged;

  @override
  List<Object?> get fields => [hasMore, unchanged, messages];
}

@immutable
sealed class const RpcServerEvent({final String? eventId});

@immutable
final class const NoticeSeenServerEvent(final String seenId)
    extends RpcServerEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [seenId];
}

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
  final String? clientMessageId,
  final String? error,
  super.eventId,
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [
    eventId,
    conversationId,
    status,
    clientMessageId,
    error,
  ];
}

@immutable
final class const MessageServerEvent({
  required final String conversationId,
  required final RpcMessage message,
  super.eventId,
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [eventId, conversationId, message];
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
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, delta, reset];
}

@immutable
final class const StepServerEvent({
  required final String conversationId,
  required final RpcActivityStep step,
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, step];
}

@immutable
final class const StepDeltaServerEvent({
  required final String conversationId,
  required final String stepId,
  required final String delta,
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, stepId, delta];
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
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [
    conversationId,
    action,
    timestampMs,
    title,
    emoji,
    latestMessageId,
    updatedAtMs,
  ];
}

@immutable
final class const PromptServerEvent({
  required final RpcActivePrompt prompt,
  super.eventId,
}) extends RpcServerEvent with ValueEquality {
  @override
  List<Object?> get fields => [eventId, prompt];
}

@immutable
final class const PromptClosedServerEvent(final String promptId)
    extends RpcServerEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [promptId];
}

@immutable
final class const ScreenRequestServerEvent({
  required final String requestId,
  required final String conversationId,
  required final bool picture,
}) extends RpcServerEvent;

final class const AndroidActionServerEvent({
  required final String requestId,
  required final String conversationId,

  /// Null when Apollo can't tell what to do.
  required final AndroidAction? action,
}) extends RpcServerEvent;

@immutable
final class RelayConnectionTarget {
  new device({
    required this.relayUri,
    required this.mailboxId,
    required this.psk,
    required this.pluginPublicKey,
    required String deviceId,
    this.relayPassword,
  }) : _identity = {relayDeviceIdQueryParam: deviceId};

  new pairing({
    required this.relayUri,
    required this.mailboxId,
    required this.psk,
    required this.pluginPublicKey,
    required String challengeId,
    this.relayPassword,
  }) : _identity = {relayChallengeIdQueryParam: challengeId};

  final Uri relayUri;
  final String mailboxId;
  final Uint8List psk;
  final Uint8List pluginPublicKey;
  final String? relayPassword;
  final Map<String, String> _identity;

  Uri toWebSocketUri() => relayUri.replace(
    path: '${relayUri.path}$relayAppPathPrefix/$mailboxId',
    queryParameters: _identity,
  );
}
