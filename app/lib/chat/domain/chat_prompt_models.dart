import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum ChatPromptKind {
  question,
  approval,
  modelPicker,
  choicePicker,
  slashConfirm;

  bool get isHermesWaiting => this == question || this == approval;

  String get waitingLabel => this == approval
      ? waitingForApprovalActivityLabel
      : waitingForAnswerActivityLabel;
}

enum ChatPromptActionStyle { primary, secondary, danger }

@immutable
final class const ChatPromptChoice({
  required final String label,
  final bool recommended = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [label, recommended];

  @override
  String toString() =>
      'ChatPromptChoice(label: $label, recommended: $recommended)';
}

@immutable
sealed class const ChatPromptContent() with ValueEquality;

@immutable
final class ChatQuestionPrompt extends ChatPromptContent {
  new({
    required this.question,
    List<ChatPromptChoice> choices = const [],
    this.multiSelect = false,
  }) : choices = List<ChatPromptChoice>.unmodifiable(choices);

  final String question;
  final List<ChatPromptChoice> choices;
  final bool multiSelect;

  bool get isMultipleChoice => multiSelect && choices.isNotEmpty;

  bool get acceptsText => !isMultipleChoice;

  @override
  List<Object?> get fields => [question, multiSelect, choices];

  @override
  String toString() =>
      'ChatQuestionPrompt(choices: ${choices.length}, '
      'multiSelect: $multiSelect)';
}

@immutable
final class const ChatPromptAction({
  required final String label,
  required final String choice,
  required final ChatPromptActionStyle style,
}) with ValueEquality {
  @override
  List<Object?> get fields => [label, choice, style];

  @override
  String toString() =>
      'ChatPromptAction(label: $label, choice: $choice, style: $style)';
}

@immutable
final class ChatApprovalPrompt extends ChatPromptContent {
  new({
    required this.command,
    required List<ChatPromptAction> actions,
    this.reason,
    this.timeoutSeconds,
  }) : actions = List<ChatPromptAction>.unmodifiable(actions);

  final String command;
  final String? reason;
  final List<ChatPromptAction> actions;
  final int? timeoutSeconds;

  @override
  List<Object?> get fields => [command, reason, timeoutSeconds, actions];

  @override
  String toString() =>
      'ChatApprovalPrompt(reason: $reason, actions: ${actions.length}, '
      'timeoutSeconds: $timeoutSeconds)';
}

@immutable
final class const ChatModelPickerModel({
  required final String modelId,
  final bool isCurrent = false,
  final String? usageBadge,
}) with ValueEquality {
  @override
  List<Object?> get fields => [modelId, isCurrent, usageBadge];
}

@immutable
final class ChatModelPickerProvider with ValueEquality {
  new({
    required this.slug,
    required this.name,
    required this.totalModels,
    List<ChatModelPickerModel> models = const [],
    this.isCurrent = false,
    this.planLine,
  }) : models = List<ChatModelPickerModel>.unmodifiable(models);

  final String slug;
  final String name;
  final bool isCurrent;
  final int totalModels;
  final String? planLine;
  final List<ChatModelPickerModel> models;

  @override
  List<Object?> get fields => [
    slug,
    name,
    isCurrent,
    totalModels,
    planLine,
    models,
  ];
}

@immutable
final class ChatModelPickerPrompt extends ChatPromptContent {
  new({
    required List<ChatModelPickerProvider> providers,
    this.currentModel,
    this.currentProviderName,
  }) : providers = List<ChatModelPickerProvider>.unmodifiable(providers);

  final String? currentModel;
  final String? currentProviderName;
  final List<ChatModelPickerProvider> providers;

  @override
  List<Object?> get fields => [currentModel, currentProviderName, providers];
}

@immutable
final class const ChatChoicePickerOption({
  required final String value,
  required final String label,
  final bool isCurrent = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [value, label, isCurrent];
}

@immutable
final class ChatChoicePickerPrompt extends ChatPromptContent {
  new({
    required this.title,
    required List<ChatChoicePickerOption> choices,
    this.subtitle,
    this.isOffer = false,
  }) : choices = List<ChatChoicePickerOption>.unmodifiable(choices);

  final String title;
  final String? subtitle;
  final List<ChatChoicePickerOption> choices;
  final bool isOffer;

  @override
  List<Object?> get fields => [title, subtitle, isOffer, choices];
}

@immutable
final class ChatSlashConfirmPrompt extends ChatPromptContent {
  new({
    required this.title,
    required this.message,
    required List<ChatPromptAction> actions,
  }) : actions = List<ChatPromptAction>.unmodifiable(actions);

  final String title;
  final String message;
  final List<ChatPromptAction> actions;

  @override
  List<Object?> get fields => [title, message, actions];
}

@immutable
final class ChatActivePrompt with ValueEquality {
  new({
    required this.promptId,
    required this.conversationId,
    required DateTime timestamp,
    required this.content,
  }) : timestamp = timestamp.toUtc();

  final String promptId;
  final String conversationId;
  final DateTime timestamp;
  final ChatPromptContent content;

  ChatPromptKind get kind => switch (content) {
    ChatQuestionPrompt() => ChatPromptKind.question,
    ChatApprovalPrompt() => ChatPromptKind.approval,
    ChatModelPickerPrompt() => ChatPromptKind.modelPicker,
    ChatChoicePickerPrompt() => ChatPromptKind.choicePicker,
    ChatSlashConfirmPrompt() => ChatPromptKind.slashConfirm,
  };

  @override
  List<Object?> get fields => [promptId, conversationId, timestamp, content];

  @override
  String toString() =>
      'ChatActivePrompt(promptId: $promptId, conversationId: $conversationId, '
      'kind: $kind, timestamp: $timestamp)';
}

@immutable
sealed class const ChatPromptResponse() with ValueEquality;

@immutable
final class const ChatSingleChoiceResponse(final String choice)
    extends ChatPromptResponse {
  @override
  List<Object?> get fields => [choice];
}

@immutable
final class ChatMultiChoiceResponse extends ChatPromptResponse {
  new(List<String> choices) : choices = List<String>.unmodifiable(choices);

  final List<String> choices;

  @override
  List<Object?> get fields => [choices];
}

@immutable
final class const ChatFreeTextResponse(final String text)
    extends ChatPromptResponse {
  @override
  List<Object?> get fields => [text];
}

@immutable
final class const ChatSkipQuestionResponse() extends ChatPromptResponse {
  @override
  List<Object?> get fields => const [];
}

@immutable
final class const ChatApprovalDecisionResponse({
  required final String choice,
  required final String label,
}) extends ChatPromptResponse {
  @override
  List<Object?> get fields => [choice, label];
}

@immutable
final class const ChatModelSelectionResponse({
  required final String provider,
  required final String modelId,
}) extends ChatPromptResponse {
  @override
  List<Object?> get fields => [provider, modelId];
}

@immutable
final class const ChatCancelPromptResponse() extends ChatPromptResponse {
  @override
  List<Object?> get fields => const [];
}

@immutable
final class ChatSyncSnapshot {
  new({
    required List<Conversation> conversations,
    required this.conversationCursor,
    required this.inboxRevision,
    required this.resetConversations,
    this.continuation,
    List<String> deletedConversationIds = const [],
    List<String> closedPromptIds = const [],
    List<ChatActivePrompt> prompts = const [],
    List<InboxCard> inbox = const [],
  }) : conversations = List<Conversation>.unmodifiable(conversations),
       prompts = List<ChatActivePrompt>.unmodifiable(prompts),
       inbox = List<InboxCard>.unmodifiable(inbox),
       deletedConversationIds = List.unmodifiable(deletedConversationIds),
       closedPromptIds = List.unmodifiable(closedPromptIds);

  final String conversationCursor;
  final int inboxRevision;
  final bool resetConversations;
  final int? continuation;
  final List<String> deletedConversationIds;
  final List<String> closedPromptIds;

  final List<Conversation> conversations;
  final List<ChatActivePrompt> prompts;
  final List<InboxCard> inbox;
}
