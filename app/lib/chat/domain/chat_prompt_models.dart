import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:meta/meta.dart';

enum ChatPromptKind { question, approval }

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
final class ChatActivePrompt {
  new({
    required String promptId,
    required String conversationId,
    required this.kind,
    required DateTime timestamp,
    this.question,
    this.approval,
  }) : promptId = validatePromptId(promptId),
       conversationId = validateConversationId(conversationId),
       timestamp = timestamp.toUtc();

  final String promptId;
  final String conversationId;
  final ChatPromptKind kind;
  final DateTime timestamp;
  final ChatQuestionPrompt? question;
  final ChatApprovalPrompt? approval;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatActivePrompt &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.kind == kind &&
            other.timestamp == timestamp &&
            other.question == question &&
            other.approval == approval);
  }

  @override
  int get hashCode => Object.hash(
    promptId,
    conversationId,
    kind,
    timestamp,
    question,
    approval,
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
    List<ChatActivePrompt> prompts = const [],
  }) : conversations = List<ChatConversationSummary>.unmodifiable(
         conversations,
       ),
       prompts = List<ChatActivePrompt>.unmodifiable(prompts);

  final List<ChatConversationSummary> conversations;
  final List<ChatActivePrompt> prompts;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! ChatSyncSnapshot ||
        other.conversations.length != conversations.length ||
        other.prompts.length != prompts.length) {
      return false;
    }
    for (var i = 0; i < conversations.length; i++) {
      if (other.conversations[i] != conversations[i]) {
        return false;
      }
    }
    for (var i = 0; i < prompts.length; i++) {
      if (other.prompts[i] != prompts[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(conversations), Object.hashAll(prompts));
}
