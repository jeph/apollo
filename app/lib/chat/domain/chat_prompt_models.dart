import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/collections/list_equality.dart';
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
final class ChatPromptChoice {
  const new({required this.label, this.recommended = false});

  final String label;
  final bool recommended;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatPromptChoice &&
            other.label == label &&
            other.recommended == recommended);
  }

  @override
  int get hashCode => Object.hash(label, recommended);

  @override
  String toString() =>
      'ChatPromptChoice(label: $label, recommended: $recommended)';
}

@immutable
sealed class ChatPromptContent;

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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatQuestionPrompt &&
            other.question == question &&
            other.multiSelect == multiSelect &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode =>
      Object.hash(question, Object.hashAll(choices), multiSelect);

  @override
  String toString() =>
      'ChatQuestionPrompt(choices: ${choices.length}, '
      'multiSelect: $multiSelect)';
}

@immutable
final class ChatPromptAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final ChatPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatPromptAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);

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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatApprovalPrompt &&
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
      'ChatApprovalPrompt(reason: $reason, actions: ${actions.length}, '
      'timeoutSeconds: $timeoutSeconds)';
}

@immutable
final class ChatModelPickerModel {
  const new({required this.modelId, this.isCurrent = false, this.usageBadge});

  final String modelId;
  final bool isCurrent;
  final String? usageBadge;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatModelPickerModel &&
            other.modelId == modelId &&
            other.isCurrent == isCurrent &&
            other.usageBadge == usageBadge);
  }

  @override
  int get hashCode => Object.hash(modelId, isCurrent, usageBadge);
}

@immutable
final class ChatModelPickerProvider {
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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatModelPickerProvider &&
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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatModelPickerPrompt &&
            other.currentModel == currentModel &&
            other.currentProviderName == currentProviderName &&
            listsEqual(other.providers, providers));
  }

  @override
  int get hashCode =>
      Object.hash(currentModel, currentProviderName, Object.hashAll(providers));
}

@immutable
final class ChatChoicePickerOption {
  const new({required this.value, required this.label, this.isCurrent = false});

  final String value;
  final String label;
  final bool isCurrent;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatChoicePickerOption &&
            other.value == value &&
            other.label == label &&
            other.isCurrent == isCurrent);
  }

  @override
  int get hashCode => Object.hash(value, label, isCurrent);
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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatChoicePickerPrompt &&
            other.title == title &&
            other.subtitle == subtitle &&
            other.isOffer == isOffer &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode =>
      Object.hash(title, subtitle, Object.hashAll(choices), isOffer);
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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSlashConfirmPrompt &&
            other.title == title &&
            other.message == message &&
            listsEqual(other.actions, actions));
  }

  @override
  int get hashCode => Object.hash(title, message, Object.hashAll(actions));
}

@immutable
final class ChatActivePrompt {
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
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatActivePrompt &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.timestamp == timestamp &&
            other.content == content);
  }

  @override
  int get hashCode => Object.hash(promptId, conversationId, timestamp, content);

  @override
  String toString() =>
      'ChatActivePrompt(promptId: $promptId, conversationId: $conversationId, '
      'kind: $kind, timestamp: $timestamp)';
}

@immutable
sealed class ChatPromptResponse {
  const new();
}

@immutable
final class ChatSingleChoiceResponse extends ChatPromptResponse {
  const new(this.choice);

  final String choice;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSingleChoiceResponse && other.choice == choice);
  }

  @override
  int get hashCode => choice.hashCode;
}

@immutable
final class ChatMultiChoiceResponse extends ChatPromptResponse {
  new(List<String> choices) : choices = List<String>.unmodifiable(choices);

  final List<String> choices;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatMultiChoiceResponse &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode => Object.hashAll(choices);
}

@immutable
final class ChatFreeTextResponse extends ChatPromptResponse {
  const new(this.text);

  final String text;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatFreeTextResponse && other.text == text);
  }

  @override
  int get hashCode => text.hashCode;
}

@immutable
final class ChatSkipQuestionResponse extends ChatPromptResponse {
  const new();

  @override
  bool operator ==(Object other) => other is ChatSkipQuestionResponse;

  @override
  int get hashCode => 0;
}

@immutable
final class ChatApprovalDecisionResponse extends ChatPromptResponse {
  const new({required this.choice, required this.label});

  final String choice;
  final String label;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatApprovalDecisionResponse &&
            other.choice == choice &&
            other.label == label);
  }

  @override
  int get hashCode => Object.hash(choice, label);
}

@immutable
final class ChatModelSelectionResponse extends ChatPromptResponse {
  const new({required this.provider, required this.modelId});

  final String provider;
  final String modelId;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatModelSelectionResponse &&
            other.provider == provider &&
            other.modelId == modelId);
  }

  @override
  int get hashCode => Object.hash(provider, modelId);
}

@immutable
final class ChatCancelPromptResponse extends ChatPromptResponse {
  const new();

  @override
  bool operator ==(Object other) => other is ChatCancelPromptResponse;

  @override
  int get hashCode => 1;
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
