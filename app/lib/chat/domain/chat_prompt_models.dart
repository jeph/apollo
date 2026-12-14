import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

enum ChatPromptKind {
  question,
  approval,
  modelPicker,
  choicePicker,
  slashConfirm;

  bool get isTurnBound => this == question || this == approval;

  String get waitingLabel => this == approval
      ? waitingForApprovalActivityLabel
      : waitingForAnswerActivityLabel;
}

enum ChatPromptActionStyle { primary, secondary, danger }

enum ChatPromptCloseReason { answered, skipped, timedOut, cancelled }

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
final class ChatQuestionPrompt {
  new({
    required this.question,
    List<ChatPromptChoice> choices = const [],
    this.multiSelect = false,
    this.allowFreeText = true,
    this.allowSkip = true,
  }) : choices = List<ChatPromptChoice>.unmodifiable(choices);

  final String question;
  final List<ChatPromptChoice> choices;
  final bool multiSelect;
  final bool allowFreeText;
  final bool allowSkip;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! ChatQuestionPrompt ||
        other.question != question ||
        other.multiSelect != multiSelect ||
        other.allowFreeText != allowFreeText ||
        other.allowSkip != allowSkip ||
        other.choices.length != choices.length) {
      return false;
    }
    for (var i = 0; i < choices.length; i++) {
      if (other.choices[i] != choices[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    question,
    Object.hashAll(choices),
    multiSelect,
    allowFreeText,
    allowSkip,
  );

  @override
  String toString() =>
      'ChatQuestionPrompt(choices: ${choices.length}, '
      'multiSelect: $multiSelect, allowFreeText: $allowFreeText, '
      'allowSkip: $allowSkip)';
}

@immutable
final class ChatApprovalAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final ChatPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatApprovalAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);

  @override
  String toString() =>
      'ChatApprovalAction(label: $label, choice: $choice, style: $style)';
}

@immutable
final class ChatApprovalPrompt {
  new({
    required this.command,
    required List<ChatApprovalAction> actions,
    this.reason,
    this.timeoutSeconds,
  }) : actions = List<ChatApprovalAction>.unmodifiable(actions);

  final String command;
  final String? reason;
  final List<ChatApprovalAction> actions;
  final int? timeoutSeconds;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! ChatApprovalPrompt ||
        other.command != command ||
        other.reason != reason ||
        other.timeoutSeconds != timeoutSeconds ||
        other.actions.length != actions.length) {
      return false;
    }
    for (var i = 0; i < actions.length; i++) {
      if (other.actions[i] != actions[i]) {
        return false;
      }
    }
    return true;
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
        (other is ChatModelPickerModel &&
            other.modelId == modelId &&
            other.label == label &&
            other.isCurrent == isCurrent &&
            other.usageBadge == usageBadge);
  }

  @override
  int get hashCode => Object.hash(modelId, label, isCurrent, usageBadge);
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

  int get displayModelCount => totalModels > 0 ? totalModels : models.length;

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
final class ChatModelPickerPrompt {
  new({
    required List<ChatModelPickerProvider> providers,
    this.currentModel,
    this.currentProvider,
    this.currentProviderName,
    this.timeoutSeconds,
  }) : providers = List<ChatModelPickerProvider>.unmodifiable(providers);

  final String? currentModel;
  final String? currentProvider;
  final String? currentProviderName;
  final List<ChatModelPickerProvider> providers;
  final int? timeoutSeconds;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatModelPickerPrompt &&
            other.currentModel == currentModel &&
            other.currentProvider == currentProvider &&
            other.currentProviderName == currentProviderName &&
            other.timeoutSeconds == timeoutSeconds &&
            listsEqual(other.providers, providers));
  }

  @override
  int get hashCode => Object.hash(
    currentModel,
    currentProvider,
    currentProviderName,
    Object.hashAll(providers),
    timeoutSeconds,
  );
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
final class ChatChoicePickerPrompt {
  new({
    required this.title,
    required List<ChatChoicePickerOption> choices,
    this.subtitle,
    this.allowCancel = true,
    this.isOffer = false,
    this.timeoutSeconds,
  }) : choices = List<ChatChoicePickerOption>.unmodifiable(choices);

  final String title;
  final String? subtitle;
  final List<ChatChoicePickerOption> choices;
  final bool allowCancel;
  final bool isOffer;
  final int? timeoutSeconds;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatChoicePickerPrompt &&
            other.title == title &&
            other.subtitle == subtitle &&
            other.allowCancel == allowCancel &&
            other.isOffer == isOffer &&
            other.timeoutSeconds == timeoutSeconds &&
            listsEqual(other.choices, choices));
  }

  @override
  int get hashCode => Object.hash(
    title,
    subtitle,
    Object.hashAll(choices),
    allowCancel,
    isOffer,
    timeoutSeconds,
  );
}

@immutable
final class ChatSlashConfirmAction {
  const new({required this.label, required this.choice, required this.style});

  final String label;
  final String choice;
  final ChatPromptActionStyle style;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSlashConfirmAction &&
            other.label == label &&
            other.choice == choice &&
            other.style == style);
  }

  @override
  int get hashCode => Object.hash(label, choice, style);
}

@immutable
final class ChatSlashConfirmPrompt {
  new({
    required this.title,
    required this.message,
    required List<ChatSlashConfirmAction> actions,
    this.timeoutSeconds,
  }) : actions = List<ChatSlashConfirmAction>.unmodifiable(actions);

  final String title;
  final String message;
  final List<ChatSlashConfirmAction> actions;
  final int? timeoutSeconds;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSlashConfirmPrompt &&
            other.title == title &&
            other.message == message &&
            other.timeoutSeconds == timeoutSeconds &&
            listsEqual(other.actions, actions));
  }

  @override
  int get hashCode =>
      Object.hash(title, message, Object.hashAll(actions), timeoutSeconds);
}

@immutable
final class ChatActivePrompt {
  new({
    required String promptId,
    required String conversationId,
    required this.kind,
    required DateTime timestamp,
    this.question,
    this.approval,
    this.modelPicker,
    this.choicePicker,
    this.slashConfirm,
  }) : promptId = validatePromptId(promptId),
       conversationId = validateConversationId(conversationId),
       timestamp = timestamp.toUtc();

  final String promptId;
  final String conversationId;
  final ChatPromptKind kind;
  final DateTime timestamp;
  final ChatQuestionPrompt? question;
  final ChatApprovalPrompt? approval;
  final ChatModelPickerPrompt? modelPicker;
  final ChatChoicePickerPrompt? choicePicker;
  final ChatSlashConfirmPrompt? slashConfirm;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatActivePrompt &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.kind == kind &&
            other.timestamp == timestamp &&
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
    timestamp,
    question,
    approval,
    modelPicker,
    choicePicker,
    slashConfirm,
  );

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
    if (identical(this, other)) {
      return true;
    }
    if (other is! ChatMultiChoiceResponse ||
        other.choices.length != choices.length) {
      return false;
    }
    for (var i = 0; i < choices.length; i++) {
      if (other.choices[i] != choices[i]) {
        return false;
      }
    }
    return true;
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
final class ChatChoiceSelectionResponse extends ChatPromptResponse {
  const new(this.value);

  final String value;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatChoiceSelectionResponse && other.value == value);
  }

  @override
  int get hashCode => value.hashCode;
}

@immutable
final class ChatSlashConfirmDecisionResponse extends ChatPromptResponse {
  const new(this.choice);

  final String choice;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSlashConfirmDecisionResponse && other.choice == choice);
  }

  @override
  int get hashCode => choice.hashCode;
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
final class ChatRespondReceipt {
  new({
    required String promptId,
    required String conversationId,
    required this.accepted,
    required this.reason,
  }) : promptId = validatePromptId(promptId),
       conversationId = validateConversationId(conversationId);

  final String promptId;
  final String conversationId;
  final bool accepted;
  final ChatPromptCloseReason reason;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatRespondReceipt &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.accepted == accepted &&
            other.reason == reason);
  }

  @override
  int get hashCode => Object.hash(promptId, conversationId, accepted, reason);
}

@immutable
final class ChatSyncSnapshot {
  new({
    required List<ChatConversationSummary> conversations,
    this.conversationCursor,
    this.inboxRevision = 0,
    this.resetConversations = true,
    this.continuation,
    List<String> deletedConversationIds = const [],
    List<String> closedPromptIds = const [],
    List<ChatActivePrompt> prompts = const [],
    List<InboxCard> inbox = const [],
  }) : conversations = List<ChatConversationSummary>.unmodifiable(
         conversations,
       ),
       prompts = List<ChatActivePrompt>.unmodifiable(prompts),
       inbox = List<InboxCard>.unmodifiable(inbox),
       deletedConversationIds = List.unmodifiable(deletedConversationIds),
       closedPromptIds = List.unmodifiable(closedPromptIds);

  final String? conversationCursor;
  final int inboxRevision;
  final bool resetConversations;
  final int? continuation;
  final List<String> deletedConversationIds;
  final List<String> closedPromptIds;

  final List<ChatConversationSummary> conversations;
  final List<ChatActivePrompt> prompts;
  final List<InboxCard> inbox;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ChatSyncSnapshot &&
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
