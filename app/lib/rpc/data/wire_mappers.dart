import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

Map<String, dynamic>? tryAsStringKeyedMap(Object? value) =>
    value is Map<String, dynamic> ? value : null;

HelloInfo helloInfoFromWire(HelloResult wire) {
  return HelloInfo(
    protocolVersion: wire.protocolVersion,
    pluginVersion: wire.pluginVersion,
    minProtocolVersion: wire.minProtocolVersion,
    maxProtocolVersion: wire.maxProtocolVersion,
    canStartLive: wire.canStartLive ?? false,
  );
}

PairCredentials pairCredentialsFromWire(PairResult wire) {
  return PairCredentials(
    deviceId: wire.deviceId,
    deviceSecret: wire.deviceSecret,
    previewKey: wire.previewKey,
  );
}

List<ChatAttachment> _attachmentsFromWire(List<AttachmentWire>? files) {
  if (files == null || files.isEmpty) return const [];
  if (files.length > maxAttachmentCount) {
    throw const FormatException('Too many attachments');
  }
  var total = 0;
  return List.unmodifiable(
    files.map((file) {
      final attachment = ChatAttachment(
        id: file.id,
        name: file.name,
        mimeType: file.mimeType,
        sizeBytes: file.sizeBytes,
        inlineImage: file.inlineImage ?? false,
      );
      total += file.sizeBytes;
      if (!attachment.isValid || total > maxAttachmentBytes) {
        throw const FormatException('Invalid attachment metadata');
      }
      return attachment;
    }),
  );
}

SendReceipt sendReceiptFromWire(SendResult wire) {
  return SendReceipt(
    conversationId: wire.conversationId,
    clientMessageId: wire.clientMessageId,
    deduplicated: wire.deduplicated,
    pending: wire.pending ?? false,
    attachments: _attachmentsFromWire(wire.attachments),
  );
}

StopReceipt stopReceiptFromWire(StopResult wire) {
  return StopReceipt(
    conversationId: wire.conversationId,
    stopped: wire.stopped,
  );
}

RpcConversationTitleSource _titleSourceFromWire(WireTitleSource source) {
  return switch (source) {
    WireTitleSource.DERIVED => RpcConversationTitleSource.derived,
    WireTitleSource.LLM => RpcConversationTitleSource.llm,
    WireTitleSource.USER => RpcConversationTitleSource.user,
  };
}

RpcConversationSummary conversationSummaryFromWire(
  ConversationSummaryWire wire,
) {
  return RpcConversationSummary(
    conversationId: wire.conversationId,
    title: wire.title,
    emoji: wire.emoji,
    titleSource: wire.titleSource == null
        ? null
        : _titleSourceFromWire(wire.titleSource!),
    latestMessageId: wire.latestMessageId,
    lastReadMessageId: wire.lastReadMessageId,
    latestMessagePreview: wire.latestMessagePreview,
    createdAtMs: wire.createdAtMs,
    updatedAtMs: wire.updatedAtMs,
  );
}

RpcPromptKind _promptKindFromWire(WirePromptKind kind) {
  return switch (kind) {
    WirePromptKind.QUESTION => RpcPromptKind.question,
    WirePromptKind.APPROVAL => RpcPromptKind.approval,
    WirePromptKind.MODEL_PICKER => RpcPromptKind.modelPicker,
    WirePromptKind.CHOICE_PICKER => RpcPromptKind.choicePicker,
    WirePromptKind.SLASH_CONFIRM => RpcPromptKind.slashConfirm,
  };
}

RpcPromptActionStyle _promptActionStyleFromWire(WirePromptActionStyle style) {
  return switch (style) {
    WirePromptActionStyle.PRIMARY => RpcPromptActionStyle.primary,
    WirePromptActionStyle.SECONDARY => RpcPromptActionStyle.secondary,
    WirePromptActionStyle.DANGER => RpcPromptActionStyle.danger,
  };
}

RpcPromptCloseReason _promptCloseReasonFromWire(WirePromptCloseReason reason) {
  return switch (reason) {
    WirePromptCloseReason.ANSWERED => RpcPromptCloseReason.answered,
    WirePromptCloseReason.SKIPPED => RpcPromptCloseReason.skipped,
    WirePromptCloseReason.TIMED_OUT => RpcPromptCloseReason.timedOut,
    WirePromptCloseReason.CANCELLED => RpcPromptCloseReason.cancelled,
  };
}

RpcQuestionPrompt _questionPromptFromWire(QuestionPromptWire wire) {
  return RpcQuestionPrompt(
    question: wire.question,
    choices: wire.choices
        .map(
          (choice) => RpcPromptChoice(
            label: choice.label,
            recommended: choice.recommended,
          ),
        )
        .toList(growable: false),
    multiSelect: wire.multiSelect,
    allowFreeText: wire.allowFreeText,
    allowSkip: wire.allowSkip,
  );
}

RpcApprovalPrompt _approvalPromptFromWire(ApprovalPromptWire wire) {
  return RpcApprovalPrompt(
    command: wire.command,
    reason: wire.reason,
    actions: wire.actions
        .map(
          (action) => RpcApprovalAction(
            label: action.label,
            choice: action.choice,
            style: _promptActionStyleFromWire(action.style),
          ),
        )
        .toList(growable: false),
    smartDenied: wire.smartDenied,
    timeoutSeconds: wire.timeoutSeconds,
  );
}

RpcModelPickerPrompt _modelPickerPromptFromWire(ModelPickerPromptWire wire) {
  return RpcModelPickerPrompt(
    currentModel: wire.currentModel,
    currentProvider: wire.currentProvider,
    currentProviderName: wire.currentProviderName,
    timeoutSeconds: wire.timeoutSeconds,
    providers: wire.providers
        .map(
          (provider) => RpcModelPickerProvider(
            slug: provider.slug,
            name: provider.name,
            isCurrent: provider.isCurrent,
            totalModels: provider.totalModels,
            planLine: provider.planLine,
            models: provider.models
                .map(
                  (model) => RpcModelPickerModel(
                    modelId: model.modelId,
                    label: model.label,
                    isCurrent: model.isCurrent,
                    usageBadge: model.usageBadge,
                  ),
                )
                .toList(growable: false),
          ),
        )
        .toList(growable: false),
  );
}

RpcChoicePickerPrompt _choicePickerPromptFromWire(ChoicePickerPromptWire wire) {
  return RpcChoicePickerPrompt(
    title: wire.title,
    subtitle: wire.subtitle,
    allowCancel: wire.allowCancel,
    isOffer: wire.isOffer,
    timeoutSeconds: wire.timeoutSeconds,
    choices: wire.choices
        .map(
          (option) => RpcChoicePickerOption(
            value: option.value,
            label: option.label,
            isCurrent: option.isCurrent,
          ),
        )
        .toList(growable: false),
  );
}

RpcSlashConfirmPrompt _slashConfirmPromptFromWire(SlashConfirmPromptWire wire) {
  return RpcSlashConfirmPrompt(
    title: wire.title,
    message: wire.message,
    timeoutSeconds: wire.timeoutSeconds,
    actions: wire.actions
        .map(
          (action) => RpcSlashConfirmAction(
            label: action.label,
            choice: action.choice,
            style: _promptActionStyleFromWire(action.style),
          ),
        )
        .toList(growable: false),
  );
}

List<RpcSlashCommand> commandsFromWire(CommandsResult wire) {
  return wire.commands
      .map(
        (command) => RpcSlashCommand(
          name: command.name,
          description: command.description,
          aliases: command.aliases,
          argsHint: command.argsHint,
          category: command.category,
          subcommands: command.subcommands,
        ),
      )
      .toList(growable: false);
}

RpcActivePrompt activePromptFromWire(PromptEventParams wire) {
  return RpcActivePrompt(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    kind: _promptKindFromWire(wire.kind),
    timestampMs: wire.timestampMs,
    question: wire.question == null
        ? null
        : _questionPromptFromWire(wire.question!),
    approval: wire.approval == null
        ? null
        : _approvalPromptFromWire(wire.approval!),
    modelPicker: wire.modelPicker == null
        ? null
        : _modelPickerPromptFromWire(wire.modelPicker!),
    choicePicker: wire.choicePicker == null
        ? null
        : _choicePickerPromptFromWire(wire.choicePicker!),
    slashConfirm: wire.slashConfirm == null
        ? null
        : _slashConfirmPromptFromWire(wire.slashConfirm!),
  );
}

PromptServerEvent promptServerEventFromWire(PromptEventParams wire) {
  return PromptServerEvent(
    prompt: activePromptFromWire(wire),
    eventId: wire.eventId,
  );
}

PromptClosedServerEvent promptClosedServerEventFromWire(
  PromptClosedEventParams wire,
) {
  return PromptClosedServerEvent(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    kind: _promptKindFromWire(wire.kind),
    reason: _promptCloseReasonFromWire(wire.reason),
    timestampMs: wire.timestampMs,
  );
}

RespondReceipt respondReceiptFromWire(RespondResult wire) {
  return RespondReceipt(
    promptId: wire.promptId,
    conversationId: wire.conversationId,
    accepted: wire.accepted,
    reason: _promptCloseReasonFromWire(wire.reason),
  );
}

InboxCard _inboxCardFromWire(InboxCardWire wire, {String prefix = ''}) =>
    InboxCard(
      cardId: wire.cardId,
      title: wire.title,
      content: prefix.isEmpty ? wire.content : '$prefix${wire.content}',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        wire.createdAtMs,
        isUtc: true,
      ),
      isRead: wire.isRead,
      conversationId: switch (wire.conversationId) {
        final id? when isValidConversationId(id) => id,
        _ => null,
      },
    );

SyncSnapshot syncSnapshotFromWire(
  SyncResult wire, {
  String prefix = '',
  List<String>? closedPromptIds,
}) {
  return SyncSnapshot(
    conversationCursor: wire.conversationCursor,
    inboxRevision: wire.inboxRevision,
    resetConversations: wire.resetConversations,
    continuation: wire.continuation,
    deletedConversationIds: wire.deletedConversationIds,
    closedPromptIds: closedPromptIds ?? wire.closedPromptIds,
    conversations: wire.conversations
        .map(conversationSummaryFromWire)
        .toList(growable: false),
    prompts: wire.prompts.map(activePromptFromWire).toList(growable: false),
    inbox: prefix.isEmpty
        ? wire.inbox.map(_inboxCardFromWire).toList(growable: false)
        : [_inboxCardFromWire(wire.inbox.single, prefix: prefix)],
  );
}

StartedLiveCall startedLiveCallFromWire(StartLiveResult wire) =>
    StartedLiveCall(callId: wire.callId, answerSdp: wire.answerSdp);

LiveStatus liveStatusFromWire(LiveStatusResult wire) => LiveStatus(
  isSignedIn: wire.isSignedIn,
  voices: wire.voices,
  defaultVoice: wire.defaultVoice,
);

RenameReceipt renameReceiptFromWire(RenameResult wire) {
  return RenameReceipt(
    conversationId: wire.conversationId,
    title: wire.title,
    titleSource: _titleSourceFromWire(wire.titleSource),
  );
}

DeleteReceipt deleteReceiptFromWire(DeleteResult wire) {
  return DeleteReceipt(
    conversationId: wire.conversationId,
    deleted: wire.deleted,
  );
}

RpcMessageRole _messageRoleFromWire(WireMessageRole role) {
  return switch (role) {
    WireMessageRole.USER => RpcMessageRole.user,
    WireMessageRole.ASSISTANT => RpcMessageRole.assistant,
  };
}

RpcStepKind _stepKindFromWire(WireStepKind kind) {
  return switch (kind) {
    WireStepKind.THOUGHT => RpcStepKind.thought,
    WireStepKind.TOOL => RpcStepKind.tool,
  };
}

RpcStepStatus _stepStatusFromWire(WireStepStatus status) {
  return switch (status) {
    WireStepStatus.RUNNING => RpcStepStatus.running,
    WireStepStatus.COMPLETED => RpcStepStatus.completed,
    WireStepStatus.FAILED => RpcStepStatus.failed,
  };
}

RpcActivityStep activityStepFromWire(ActivityStepWire wire) {
  return RpcActivityStep(
    stepId: wire.stepId,
    kind: _stepKindFromWire(wire.kind),
    status: _stepStatusFromWire(wire.status),
    timestampMs: wire.timestampMs,
    durationMs: wire.durationMs,
    text: wire.text,
    toolName: wire.toolName,
    arguments: wire.arguments,
    result: wire.result,
    error: wire.error,
  );
}

RpcHistoryMessage historyMessageFromWire(HistoryMessageWire wire) {
  return RpcHistoryMessage(
    messageId: wire.messageId,
    role: _messageRoleFromWire(wire.role),
    content: wire.content,
    timestampMs: wire.timestampMs,
    clientMessageId: wire.clientMessageId,
    steps: wire.steps.map(activityStepFromWire).toList(growable: false),
    mergedClientMessageIds: wire.mergedClientMessageIds ?? const [],
    steeringLines: wire.steeringLines ?? const [],
    spokenLines: _spokenLinesFromWire(wire.spokenLines),
    attachments: _attachmentsFromWire(wire.attachments),
  );
}

MessageMatchPage messageMatchPageFromWire(SearchResult wire) => (
  matches: [for (final match in wire.matches) _messageMatchFromWire(match)],
  hasMore: wire.hasMore ?? false,
);

MessageMatch _messageMatchFromWire(ConversationMatchWire match) => MessageMatch(
  conversationId: match.conversationId,
  messageId: match.messageId,
  role: switch (match.role) {
    WireMessageRole.USER => ChatMessageRole.user,
    WireMessageRole.ASSISTANT => ChatMessageRole.assistant,
  },
  sentAt: DateTime.fromMillisecondsSinceEpoch(match.timestampMs, isUtc: true),
  matchCount: match.matchCount,
  snippet: [
    for (final part in match.snippet)
      SnippetPart(part.text, isMatch: part.matched),
  ],
);

RpcHistoryPage historyPageFromWire(HistoryResult wire) {
  return RpcHistoryPage(
    conversationId: wire.conversationId,
    messages: wire.messages.map(historyMessageFromWire).toList(growable: false),
    hasMore: wire.hasMore,
    unchanged: wire.unchanged,
    fingerprint: wire.fingerprint,
  );
}

ConversationServerEvent conversationServerEventFromWire(
  ConversationEventParams wire,
) {
  return ConversationServerEvent(
    conversationId: wire.conversationId,
    action: switch (wire.action) {
      WireConversationAction.CREATED => RpcConversationAction.created,
      WireConversationAction.UPDATED => RpcConversationAction.updated,
      WireConversationAction.DELETED => RpcConversationAction.deleted,
    },
    timestampMs: wire.timestampMs,
    title: wire.title,
    emoji: wire.emoji,
    titleSource: wire.titleSource == null
        ? null
        : _titleSourceFromWire(wire.titleSource!),
    latestMessageId: wire.latestMessageId,
    createdAtMs: wire.createdAtMs,
    updatedAtMs: wire.updatedAtMs,
  );
}

TurnServerEvent turnServerEventFromWire(TurnEventParams wire) {
  return TurnServerEvent(
    eventId: wire.eventId,
    conversationId: wire.conversationId,
    status: switch (wire.status) {
      WireTurnStatus.STARTED => RpcTurnStatus.started,
      WireTurnStatus.FINISHED => RpcTurnStatus.finished,
      WireTurnStatus.STOPPED => RpcTurnStatus.stopped,
      WireTurnStatus.FAILED => RpcTurnStatus.failed,
    },
    timestampMs: wire.timestampMs,
    clientMessageId: wire.clientMessageId,
    error: wire.error,
  );
}

MessageServerEvent messageServerEventFromWire(MessageEventParams wire) {
  return MessageServerEvent(
    steps: wire.activity?.steps
        .map(activityStepFromWire)
        .toList(growable: false),
    eventId: wire.eventId,
    conversationId: wire.conversationId,
    role: _messageRoleFromWire(wire.role),
    content: wire.content,
    timestampMs: wire.timestampMs,
    messageId: wire.messageId,
    clientMessageId: wire.clientMessageId,
    attachments: _attachmentsFromWire(wire.attachments),
    mergedClientMessageIds: wire.mergedClientMessageIds ?? const [],
    steeringLines: wire.steeringLines ?? const [],
    spokenLines: _spokenLinesFromWire(wire.spokenLines),
  );
}

DeltaServerEvent deltaServerEventFromWire(DeltaEventParams wire) {
  return DeltaServerEvent(
    conversationId: wire.conversationId,
    delta: wire.delta,
    timestampMs: wire.timestampMs,
    reset: wire.reset,
  );
}

StepServerEvent stepServerEventFromWire(StepEventParams wire) {
  return StepServerEvent(
    conversationId: wire.conversationId,
    step: RpcActivityStep(
      stepId: wire.stepId,
      kind: _stepKindFromWire(wire.kind),
      status: _stepStatusFromWire(wire.status),
      timestampMs: wire.timestampMs,
      durationMs: wire.durationMs,
      text: wire.text,
      toolName: wire.toolName,
      arguments: wire.arguments,
      result: wire.result,
      error: wire.error,
    ),
  );
}

SaidLineWire saidLineToWire(SaidLine line) => SaidLineWire(
  speaker: line.isUser ? WireSpeaker.USER : WireSpeaker.VOICE,
  text: line.text,
  cutOff: line.isCutOff ? true : null,
);

SpokenLineWire spokenLineToWire(SpokenLine line) => SpokenLineWire(
  speaker: line.isUser ? WireSpeaker.USER : WireSpeaker.VOICE,
  text: line.text,
  isRequest: line.isRequest ? true : null,
);

List<SpokenLine> _spokenLinesFromWire(List<SpokenLineWire>? lines) => [
  for (final line in lines ?? const <SpokenLineWire>[])
    (
      isUser: line.speaker == WireSpeaker.USER,
      isRequest: line.isRequest ?? false,
      text: line.text,
    ),
];

SpokenTurnWire spokenTurnToWire(SpokenTurn turn) => SpokenTurnWire(
  speaker: turn.isUser ? WireSpeaker.USER : WireSpeaker.VOICE,
  text: turn.text,
);

WireScreenError screenErrorToWire(ScreenCaptureFailure reason) {
  return switch (reason) {
    ScreenCaptureFailure.closed => WireScreenError.CLOSED,
    ScreenCaptureFailure.denied => WireScreenError.DENIED,
    ScreenCaptureFailure.blocked => WireScreenError.BLOCKED,
    ScreenCaptureFailure.failed => WireScreenError.FAILED,
  };
}

ReportPhoneActionParams phoneActionReportToWire(
  String requestId,
  PhoneActionResult result,
) => ReportPhoneActionParams(
  requestId: requestId,
  app: result.app,
  target: _shortened(result.target, maxPhoneTargetLength),
  elements: result.elements,
);

ReportPhoneActionParams phoneFailureReportToWire(
  String requestId,
  PhoneControlFailure failure,
) => ReportPhoneActionParams(
  requestId: requestId,
  app: failure.app,
  elements: failure.elements,
  error: _phoneErrorToWire(failure.error),
  detail: _shortened(failure.detail, maxPhoneDetailLength),
);

/// Counts characters like Python does, which never splits a surrogate pair.
String? _shortened(String? text, int maxLength) =>
    text == null || text.length <= maxLength
    ? text
    : String.fromCharCodes(text.runes.take(maxLength));

WirePhoneError _phoneErrorToWire(PhoneControlError error) => switch (error) {
  PhoneControlError.closed => WirePhoneError.CLOSED,
  PhoneControlError.stopped => WirePhoneError.STOPPED,
  PhoneControlError.off => WirePhoneError.OFF,
  PhoneControlError.expired => WirePhoneError.EXPIRED,
  PhoneControlError.forbidden => WirePhoneError.FORBIDDEN,
  PhoneControlError.stale => WirePhoneError.STALE,
  PhoneControlError.notFound => WirePhoneError.NOT_FOUND,
  PhoneControlError.failed => WirePhoneError.FAILED,
  PhoneControlError.interrupted => WirePhoneError.INTERRUPTED,
};

PhoneAction _phoneActionFromWire(PhoneActionWire wire) => switch (wire) {
  PhoneActionWire(kind: WirePhoneActionKind.OPEN_APP, :final app?) =>
    OpenAppAction(app),
  PhoneActionWire(kind: WirePhoneActionKind.OPEN_LINK, :final link?) =>
    OpenLinkAction(link),
  PhoneActionWire(
    kind: WirePhoneActionKind.TAP,
    :final element?,
    x: null,
    y: null,
  ) =>
    TapElementAction(element, _tapGestureFromWire(wire.gesture)),
  PhoneActionWire(
    kind: WirePhoneActionKind.TAP,
    element: null,
    :final x?,
    :final y?,
  ) =>
    TapPointAction((x: x, y: y), _tapGestureFromWire(wire.gesture)),
  PhoneActionWire(kind: WirePhoneActionKind.TYPE, :final text?) =>
    TypeTextAction(
      text,
      element: wire.element,
      replace: wire.replace ?? false,
      submit: wire.submit ?? false,
    ),
  PhoneActionWire(kind: WirePhoneActionKind.SCROLL, :final direction?) =>
    ScrollAction(_scrollDirectionFromWire(direction), element: wire.element),
  PhoneActionWire(
    kind: WirePhoneActionKind.SWIPE,
    :final x?,
    :final y?,
    :final toX?,
    :final toY?,
  ) =>
    SwipeAction(
      from: (x: x, y: y),
      to: (x: toX, y: toY),
      hold: wire.hold ?? false,
    ),
  PhoneActionWire(kind: WirePhoneActionKind.PRESS_KEY, :final key?) =>
    PressKeyAction(_phoneKeyFromWire(key)),
  PhoneActionWire(
    kind: WirePhoneActionKind.PERFORM,
    :final element?,
    :final name?,
  ) =>
    PerformElementAction(element, name, value: wire.value),
  _ => throw const FormatException('Incomplete phone action'),
};

TapGesture _tapGestureFromWire(WireTapGesture? gesture) => switch (gesture) {
  null || WireTapGesture.TAP => TapGesture.tap,
  WireTapGesture.DOUBLE_TAP => TapGesture.doubleTap,
  WireTapGesture.LONG_PRESS => TapGesture.longPress,
};

ScrollDirection _scrollDirectionFromWire(WireScrollDirection direction) =>
    switch (direction) {
      WireScrollDirection.UP => ScrollDirection.up,
      WireScrollDirection.DOWN => ScrollDirection.down,
      WireScrollDirection.LEFT => ScrollDirection.left,
      WireScrollDirection.RIGHT => ScrollDirection.right,
    };

PhoneKey _phoneKeyFromWire(WirePhoneKey key) => switch (key) {
  WirePhoneKey.BACK => PhoneKey.back,
  WirePhoneKey.HOME => PhoneKey.home,
  WirePhoneKey.RECENTS => PhoneKey.recents,
  WirePhoneKey.ENTER => PhoneKey.enter,
  WirePhoneKey.NOTIFICATIONS => PhoneKey.notifications,
  WirePhoneKey.QUICK_SETTINGS => PhoneKey.quickSettings,
};

/// Hermes waits minutes for an answer, so an action that can't be read still
/// has to get one.
Iterable<RpcServerEvent> _unreadableEvent(String method, Object? params) =>
    switch (params) {
      {
        'request_id': final String requestId,
        'conversation_id': final String conversationId,
      }
          when method == rpcEventPhoneAction =>
        [
          PhoneActionServerEvent(
            requestId: requestId,
            conversationId: conversationId,
            action: null,
          ),
        ],
      _ => const [],
    };

Iterable<RpcServerEvent> parseServerEvents({
  required String method,
  required Object? rawParams,
}) {
  try {
    return dispatchWireEvent<Iterable<RpcServerEvent>>(
          method,
          tryAsStringKeyedMap(rawParams),
          activity: (wire) => wire.steps.map(stepServerEventFromWire),
          conversation: (wire) => [conversationServerEventFromWire(wire)],
          conversationRead: (wire) => [
            ConversationReadServerEvent(
              conversationId: wire.conversationId,
              throughId: wire.throughId,
            ),
          ],
          delta: (wire) => [deltaServerEventFromWire(wire)],
          inbox: (wire) => [
            InboxServerEvent(
              card: _inboxCardFromWire(wire),
              eventId: wire.eventId,
            ),
          ],
          message: (wire) => [messageServerEventFromWire(wire)],
          pendingMessage: (wire) => [
            PendingMessageServerEvent(
              conversationId: wire.conversationId,
              clientMessageId: wire.clientMessageId,
              text: wire.text,
              isQueued: wire.isQueued,
              removed: wire.removed,
              attachments: _attachmentsFromWire(wire.attachments),
            ),
          ],
          phoneAction: (wire) => [
            PhoneActionServerEvent(
              requestId: wire.requestId,
              conversationId: wire.conversationId,
              action: _phoneActionFromWire(wire.action),
            ),
          ],
          prompt: (wire) => [promptServerEventFromWire(wire)],
          promptClosed: (wire) => [promptClosedServerEventFromWire(wire)],
          screenRequest: (wire) => [
            ScreenRequestServerEvent(
              requestId: wire.requestId,
              conversationId: wire.conversationId,
              picture: wire.picture ?? true,
              elements: wire.elements ?? false,
            ),
          ],
          spokenLines: (wire) => [
            SpokenLinesServerEvent(
              conversationId: wire.conversationId,
              messageId: wire.messageId,
              lines: _spokenLinesFromWire(wire.lines),
            ),
          ],
          step: (wire) => [stepServerEventFromWire(wire)],
          synced: (_) => const [],
          stepDelta: (wire) => [
            StepDeltaServerEvent(
              conversationId: wire.conversationId,
              stepId: wire.stepId,
              delta: wire.delta,
            ),
          ],
          turn: (wire) => [turnServerEventFromWire(wire)],
          unknown: (method, params) => [
            UnknownServerEvent(method: method, params: params),
          ],
        ) ??
        const [];
  } on Object {
    return _unreadableEvent(method, rawParams);
  }
}

SyncResult? syncedFromWire(Object? params) => _tryParseJson(
  tryAsStringKeyedMap(params),
  SyncedEventParams.fromJson,
)?.result;

ApolloRpcException mapRpcErrorToDomain({
  required int code,
  required String message,
  required Object? data,
  String? failureMessage,
}) {
  final errorData = _tryParseJson(
    tryAsStringKeyedMap(data),
    RpcErrorData.fromJson,
  );
  final details = failureMessage ?? errorData?.details ?? message;
  if (errorData == null) {
    if (code == rpcErrorInvalidParams) {
      return InvalidRpcParamsException(details);
    }
    if (code == rpcErrorMethodNotFound) {
      return UnknownMethodRpcException(details);
    }
    return RpcTransportException(details, errorCode: code);
  }

  return switch (errorData.reason) {
    rpcReasonUnsupportedProtocolVersion => UnsupportedProtocolVersionException(
      details,
      minProtocolVersion: errorData.minProtocolVersion,
      maxProtocolVersion: errorData.maxProtocolVersion,
    ),
    rpcReasonPairingUnavailable => PairingUnavailableException(details),
    rpcReasonUnauthorized => UnauthorizedRpcException(details),
    rpcReasonGatewayUnavailable => GatewayUnavailableRpcException(details),
    rpcReasonNotFound => NotFoundRpcException(details),
    rpcReasonConflict => ConflictRpcException(details),
    rpcReasonInvalidParams => InvalidRpcParamsException(details),
    rpcReasonLiveNotSignedIn => LiveNotSignedInRpcException(details),
    rpcReasonLiveUsedUp => LiveUsedUpRpcException(
      details,
      resetsAt: switch (errorData.resetsAtMs) {
        null => null,
        final resetsAtMs => DateTime.fromMillisecondsSinceEpoch(
          resetsAtMs,
          isUtc: true,
        ),
      },
      providerMessage: errorData.providerMessage,
    ),
    rpcReasonLiveRefused => LiveRefusedRpcException(
      details,
      providerMessage: errorData.providerMessage,
    ),
    rpcReasonLiveUnavailable => LiveUnavailableRpcException(details),
    rpcReasonLiveTooSlow => LiveTooSlowRpcException(details),
    _ => RpcTransportException(details, errorCode: code),
  };
}

T? _tryParseJson<T>(
  Map<String, dynamic>? json,
  T? Function(Map<String, dynamic> json) parse,
) {
  if (json == null) {
    return null;
  }
  try {
    return parse(json);
  } on Object {
    return null;
  }
}
