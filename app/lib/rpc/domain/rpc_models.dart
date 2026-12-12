import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:meta/meta.dart';

@immutable
final class HelloInfo {
  const new({
    required this.protocolVersion,
    required this.pluginVersion,
    required this.minProtocolVersion,
    required this.maxProtocolVersion,
  });

  final int protocolVersion;
  final String pluginVersion;
  final int minProtocolVersion;
  final int maxProtocolVersion;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is HelloInfo &&
            other.protocolVersion == protocolVersion &&
            other.pluginVersion == pluginVersion &&
            other.minProtocolVersion == minProtocolVersion &&
            other.maxProtocolVersion == maxProtocolVersion);
  }

  @override
  int get hashCode => Object.hash(
    protocolVersion,
    pluginVersion,
    minProtocolVersion,
    maxProtocolVersion,
  );

  @override
  String toString() =>
      'HelloInfo(protocolVersion: $protocolVersion, '
      'pluginVersion: $pluginVersion, '
      'minProtocolVersion: $minProtocolVersion, '
      'maxProtocolVersion: $maxProtocolVersion)';
}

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

@immutable
final class SendReceipt {
  const new({
    required this.conversationId,
    required this.clientMessageId,
    required this.deduplicated,
  });

  final String conversationId;
  final String clientMessageId;
  final bool deduplicated;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SendReceipt &&
            other.conversationId == conversationId &&
            other.clientMessageId == clientMessageId &&
            other.deduplicated == deduplicated);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, clientMessageId, deduplicated);

  @override
  String toString() =>
      'SendReceipt(conversationId: $conversationId, '
      'clientMessageId: $clientMessageId, deduplicated: $deduplicated)';
}

@immutable
final class StopReceipt {
  const new({required this.conversationId, required this.stopped});

  final String conversationId;
  final bool stopped;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StopReceipt &&
            other.conversationId == conversationId &&
            other.stopped == stopped);
  }

  @override
  int get hashCode => Object.hash(conversationId, stopped);

  @override
  String toString() =>
      'StopReceipt(conversationId: $conversationId, stopped: $stopped)';
}

enum RpcTurnStatus { started, finished, stopped, failed }

enum RpcMessageRole { user, assistant }

enum RpcConversationTitleSource { derived, llm, user }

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
    this.titleSource,
    this.latestMessageId,
  });

  final String conversationId;
  final String? title;
  final RpcConversationTitleSource? titleSource;
  final int? latestMessageId;
  final int createdAtMs;
  final int updatedAtMs;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RpcConversationSummary &&
            other.conversationId == conversationId &&
            other.title == title &&
            other.titleSource == titleSource &&
            other.latestMessageId == latestMessageId &&
            other.createdAtMs == createdAtMs &&
            other.updatedAtMs == updatedAtMs);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    title,
    titleSource,
    latestMessageId,
    createdAtMs,
    updatedAtMs,
  );

  @override
  String toString() =>
      'RpcConversationSummary(conversationId: $conversationId, '
      'title: $title, titleSource: $titleSource, '
      'latestMessageId: $latestMessageId, updatedAtMs: $updatedAtMs)';
}

@immutable
final class SyncSnapshot {
  new({required List<RpcConversationSummary> conversations})
    : conversations = List<RpcConversationSummary>.unmodifiable(conversations);

  final List<RpcConversationSummary> conversations;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! SyncSnapshot ||
        other.conversations.length != conversations.length) {
      return false;
    }
    for (var i = 0; i < conversations.length; i++) {
      if (other.conversations[i] != conversations[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(conversations);

  @override
  String toString() => 'SyncSnapshot(conversations: ${conversations.length})';
}

@immutable
final class RenameReceipt {
  const new({
    required this.conversationId,
    required this.title,
    required this.titleSource,
  });

  final String conversationId;
  final String title;
  final RpcConversationTitleSource titleSource;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RenameReceipt &&
            other.conversationId == conversationId &&
            other.title == title &&
            other.titleSource == titleSource);
  }

  @override
  int get hashCode => Object.hash(conversationId, title, titleSource);

  @override
  String toString() =>
      'RenameReceipt(conversationId: $conversationId, title: $title, '
      'titleSource: $titleSource)';
}

@immutable
final class DeleteReceipt {
  const new({required this.conversationId, required this.deleted});

  final String conversationId;
  final bool deleted;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DeleteReceipt &&
            other.conversationId == conversationId &&
            other.deleted == deleted);
  }

  @override
  int get hashCode => Object.hash(conversationId, deleted);

  @override
  String toString() =>
      'DeleteReceipt(conversationId: $conversationId, deleted: $deleted)';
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
    List<RpcActivityStep> steps = const [],
  }) : steps = List<RpcActivityStep>.unmodifiable(steps);

  final int messageId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final String? clientMessageId;
  final List<RpcActivityStep> steps;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! RpcHistoryMessage ||
        other.messageId != messageId ||
        other.role != role ||
        other.content != content ||
        other.timestampMs != timestampMs ||
        other.clientMessageId != clientMessageId ||
        other.steps.length != steps.length) {
      return false;
    }
    for (var i = 0; i < steps.length; i++) {
      if (other.steps[i] != steps[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    role,
    content,
    timestampMs,
    clientMessageId,
    Object.hashAll(steps),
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
    required this.conversationId,
    required List<RpcHistoryMessage> messages,
    required this.hasMore,
    required this.unchanged,
    required this.fingerprint,
  }) : messages = List<RpcHistoryMessage>.unmodifiable(messages);

  final String conversationId;
  final List<RpcHistoryMessage> messages;
  final bool hasMore;
  final bool unchanged;
  final String fingerprint;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! RpcHistoryPage ||
        other.conversationId != conversationId ||
        other.hasMore != hasMore ||
        other.unchanged != unchanged ||
        other.fingerprint != fingerprint ||
        other.messages.length != messages.length) {
      return false;
    }
    for (var i = 0; i < messages.length; i++) {
      if (other.messages[i] != messages[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    Object.hashAll(messages),
    hasMore,
    unchanged,
    fingerprint,
  );

  @override
  String toString() =>
      'RpcHistoryPage(conversationId: $conversationId, '
      'messages: ${messages.length}, hasMore: $hasMore, '
      'unchanged: $unchanged, fingerprint: $fingerprint)';
}

@immutable
sealed class RpcServerEvent {
  const new();

  String get method;
}

@immutable
final class TurnServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.status,
    required this.timestampMs,
    this.clientMessageId,
    this.error,
  });

  final String conversationId;
  final RpcTurnStatus status;
  final int timestampMs;
  final String? clientMessageId;
  final String? error;

  @override
  String get method => rpcEventTurn;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TurnServerEvent &&
            other.conversationId == conversationId &&
            other.status == status &&
            other.timestampMs == timestampMs &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, status, timestampMs, clientMessageId, error);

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
    this.messageId,
    this.clientMessageId,
  });

  final String conversationId;
  final RpcMessageRole role;
  final String content;
  final int timestampMs;
  final int? messageId;
  final String? clientMessageId;

  @override
  String get method => rpcEventMessage;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MessageServerEvent &&
            other.conversationId == conversationId &&
            other.role == role &&
            other.content == content &&
            other.timestampMs == timestampMs &&
            other.messageId == messageId &&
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
  );

  @override
  String toString() =>
      'MessageServerEvent(conversationId: $conversationId, role: $role, '
      'timestampMs: $timestampMs, messageId: $messageId, '
      'clientMessageId: $clientMessageId)';
}

@immutable
final class DeltaServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.delta,
    required this.timestampMs,
    this.reset = false,
  });

  final String conversationId;
  final String delta;
  final int timestampMs;
  final bool reset;

  @override
  String get method => rpcEventDelta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DeltaServerEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.timestampMs == timestampMs &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, timestampMs, reset);

  @override
  String toString() =>
      'DeltaServerEvent(conversationId: $conversationId, '
      'timestampMs: $timestampMs, reset: $reset)';
}

@immutable
final class StepServerEvent extends RpcServerEvent {
  const new({required this.conversationId, required this.step});

  final String conversationId;
  final RpcActivityStep step;

  @override
  String get method => rpcEventStep;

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
final class ConversationServerEvent extends RpcServerEvent {
  const new({
    required this.conversationId,
    required this.action,
    required this.timestampMs,
    this.title,
    this.titleSource,
    this.latestMessageId,
    this.createdAtMs,
    this.updatedAtMs,
  });

  final String conversationId;
  final RpcConversationAction action;
  final int timestampMs;
  final String? title;
  final RpcConversationTitleSource? titleSource;
  final int? latestMessageId;
  final int? createdAtMs;
  final int? updatedAtMs;

  @override
  String get method => rpcEventConversation;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ConversationServerEvent &&
            other.conversationId == conversationId &&
            other.action == action &&
            other.timestampMs == timestampMs &&
            other.title == title &&
            other.titleSource == titleSource &&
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
    titleSource,
    latestMessageId,
    createdAtMs,
    updatedAtMs,
  );

  @override
  String toString() =>
      'ConversationServerEvent(conversationId: $conversationId, '
      'action: $action, title: $title, timestampMs: $timestampMs)';
}

@immutable
final class UnknownServerEvent extends RpcServerEvent {
  new({required this.method, required Map<String, Object?> params})
    : params = Map<String, Object?>.unmodifiable(params);

  @override
  final String method;
  final Map<String, Object?> params;
}

@immutable
final class RelayConnectionTarget {
  new({required this.relayUri, required String mailboxId, String? deviceId})
    : mailboxId = mailboxId.trim(),
      deviceId = deviceId?.trim() {
    if (this.mailboxId.isEmpty) {
      throw ArgumentError.value(mailboxId, 'mailboxId', 'must not be empty');
    }
    if (this.deviceId != null && this.deviceId!.isEmpty) {
      throw ArgumentError.value(
        deviceId,
        'deviceId',
        'must not be blank when provided',
      );
    }
  }

  final Uri relayUri;
  final String mailboxId;
  final String? deviceId;

  Uri toWebSocketUri() {
    final wsScheme = switch (relayUri.scheme.toLowerCase()) {
      'http' || 'ws' => 'ws',
      'https' || 'wss' => 'wss',
      final other => throw ArgumentError.value(
        other,
        'relayUri.scheme',
        'must be ws, wss, http, or https',
      ),
    };

    final basePath = relayUri.path.endsWith('/')
        ? relayUri.path.substring(0, relayUri.path.length - 1)
        : relayUri.path;
    final fullPath = '$basePath$relayAppPathPrefix/$mailboxId';
    final queryParameters = deviceId == null
        ? null
        : <String, String>{relayDeviceIdQueryParam: deviceId!};

    return relayUri.replace(
      scheme: wsScheme,
      path: fullPath,
      queryParameters: queryParameters,
    );
  }
}
