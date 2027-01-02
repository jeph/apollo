import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:apollo/shared/device_platform.dart';
import 'package:apollo/shared/utc_epoch.dart';

Map<String, dynamic>? tryAsStringKeyedMap(Object? value) =>
    value is Map<String, dynamic> ? value : null;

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
    deduplicated: wire.deduplicated,
    pending: wire.pending ?? false,
    attachments: _attachmentsFromWire(wire.attachments),
  );
}

RpcConversationSummary conversationSummaryFromWire(
  ConversationSummaryWire wire,
) {
  return RpcConversationSummary(
    conversationId: wire.conversationId,
    title: wire.title,
    emoji: wire.emoji,
    latestMessageId: wire.latestMessageId,
    lastReadMessageId: wire.lastReadMessageId,
    latestMessagePreview: wire.latestMessagePreview,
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

RpcQuestionPrompt _questionPromptFromWire(QuestionPromptWire wire) {
  return RpcQuestionPrompt(
    question: wire.question,
    choices: [
      for (final choice in wire.choices)
        RpcPromptChoice(label: choice.label, recommended: choice.recommended),
    ],
    multiSelect: wire.multiSelect,
  );
}

RpcApprovalPrompt _approvalPromptFromWire(ApprovalPromptWire wire) {
  return RpcApprovalPrompt(
    command: wire.command,
    reason: wire.reason,
    actions: [
      for (final action in wire.actions)
        RpcPromptAction(
          label: action.label,
          choice: action.choice,
          style: _promptActionStyleFromWire(action.style),
        ),
    ],
    timeoutSeconds: wire.timeoutSeconds,
  );
}

RpcModelPickerPrompt _modelPickerPromptFromWire(ModelPickerPromptWire wire) {
  return RpcModelPickerPrompt(
    currentModel: wire.currentModel,
    currentProviderName: wire.currentProviderName,
    providers: [
      for (final provider in wire.providers)
        RpcModelPickerProvider(
          slug: provider.slug,
          name: provider.name,
          isCurrent: provider.isCurrent,
          totalModels: provider.totalModels,
          planLine: provider.planLine,
          models: [
            for (final model in provider.models)
              RpcModelPickerModel(
                modelId: model.modelId,
                isCurrent: model.isCurrent,
                usageBadge: model.usageBadge,
              ),
          ],
        ),
    ],
  );
}

RpcChoicePickerPrompt _choicePickerPromptFromWire(ChoicePickerPromptWire wire) {
  return RpcChoicePickerPrompt(
    title: wire.title,
    subtitle: wire.subtitle,
    isOffer: wire.isOffer,
    choices: [
      for (final option in wire.choices)
        RpcChoicePickerOption(
          value: option.value,
          label: option.label,
          isCurrent: option.isCurrent,
        ),
    ],
  );
}

RpcSlashConfirmPrompt _slashConfirmPromptFromWire(SlashConfirmPromptWire wire) {
  return RpcSlashConfirmPrompt(
    title: wire.title,
    message: wire.message,
    actions: [
      for (final action in wire.actions)
        RpcPromptAction(
          label: action.label,
          choice: action.choice,
          style: _promptActionStyleFromWire(action.style),
        ),
    ],
  );
}

List<RpcSlashCommand> commandsFromWire(CommandsResult wire) {
  return [
    for (final command in wire.commands)
      RpcSlashCommand(
        name: command.name,
        description: command.description,
        aliases: command.aliases,
        argsHint: command.argsHint,
        subcommands: command.subcommands,
      ),
  ];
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

InboxCard _inboxCardFromWire(InboxCardWire wire, {String prefix = ''}) =>
    InboxCard(
      cardId: wire.cardId,
      title: wire.title,
      content: prefix.isEmpty ? wire.content : '$prefix${wire.content}',
      createdAt: fromUtcEpochMs(wire.createdAtMs),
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

LiveStatus liveStatusFromWire(LiveStatusResult wire) => LiveStatus(
  isSignedIn: wire.isSignedIn,
  voices: wire.voices,
  defaultVoice: wire.defaultVoice,
);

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
    WireStepKind.STATUS => RpcStepKind.status,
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
    durationMs: wire.durationMs,
    text: wire.text,
    toolName: wire.toolName,
    arguments: wire.arguments,
    result: wire.result,
    error: wire.error,
  );
}

RpcMessage historyMessageFromWire(HistoryMessageWire wire) {
  return RpcMessage(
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
    isUnfinished: wire.isUnfinished ?? false,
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
  sentAt: fromUtcEpochMs(match.timestampMs),
  matchCount: match.matchCount,
  snippet: [
    for (final part in match.snippet)
      SnippetPart(part.text, isMatch: part.matched),
  ],
);

RpcHistoryPage historyPageFromWire(HistoryResult wire) {
  return RpcHistoryPage(
    messages: wire.messages.map(historyMessageFromWire).toList(growable: false),
    hasMore: wire.hasMore,
    unchanged: wire.unchanged,
  );
}

ConversationServerEvent conversationServerEventFromWire(
  ConversationEventParams wire,
) {
  return ConversationServerEvent(
    conversationId: wire.conversationId,
    action: switch (wire.action) {
      WireConversationAction.UPDATED => RpcConversationAction.updated,
      WireConversationAction.DELETED => RpcConversationAction.deleted,
    },
    timestampMs: wire.timestampMs,
    title: wire.title,
    emoji: wire.emoji,
    latestMessageId: wire.latestMessageId,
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
    clientMessageId: wire.clientMessageId,
    error: wire.error,
  );
}

MessageServerEvent messageServerEventFromWire(MessageEventParams wire) {
  return MessageServerEvent(
    eventId: wire.eventId,
    conversationId: wire.conversationId,
    message: RpcMessage(
      messageId: wire.messageId,
      role: _messageRoleFromWire(wire.role),
      content: wire.content,
      timestampMs: wire.timestampMs,
      clientMessageId: wire.clientMessageId,
      steps: wire.activity?.steps
          .map(activityStepFromWire)
          .toList(growable: false),
      mergedClientMessageIds: wire.mergedClientMessageIds ?? const [],
      steeringLines: wire.steeringLines ?? const [],
      spokenLines: _spokenLinesFromWire(wire.spokenLines),
      attachments: _attachmentsFromWire(wire.attachments),
      isUnfinished: wire.isUnfinished ?? false,
    ),
  );
}

DeltaServerEvent deltaServerEventFromWire(DeltaEventParams wire) {
  return DeltaServerEvent(
    conversationId: wire.conversationId,
    delta: wire.delta,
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

RespondParams promptResponseToWire(
  ChatPromptResponse response, {
  required String promptId,
  required String conversationId,
}) {
  RespondParams params({
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  }) => RespondParams(
    promptId: promptId,
    conversationId: conversationId,
    choice: choice,
    choices: choices,
    provider: provider,
    text: text,
    skip: skip,
    cancel: cancel,
  );
  return switch (response) {
    ChatSingleChoiceResponse(:final choice) ||
    ChatApprovalDecisionResponse(:final choice) => params(choice: choice),
    ChatMultiChoiceResponse(:final choices) => params(choices: choices),
    ChatFreeTextResponse(:final text) => params(text: text.trim()),
    ChatSkipQuestionResponse() => params(skip: true),
    ChatModelSelectionResponse(:final provider, :final modelId) => params(
      provider: provider,
      choice: modelId,
    ),
    ChatCancelPromptResponse() => params(cancel: true),
  };
}

WireDevicePlatform devicePlatformToWire(DevicePlatform platform) =>
    switch (platform) {
      DevicePlatform.android => WireDevicePlatform.ANDROID,
      DevicePlatform.macos => WireDevicePlatform.MACOS,
      DevicePlatform.windows => WireDevicePlatform.WINDOWS,
    };

WireScreenError screenErrorToWire(ScreenCaptureFailure reason) {
  return switch (reason) {
    ScreenCaptureFailure.closed => WireScreenError.CLOSED,
    ScreenCaptureFailure.denied => WireScreenError.DENIED,
    ScreenCaptureFailure.blocked => WireScreenError.BLOCKED,
    ScreenCaptureFailure.failed => WireScreenError.FAILED,
  };
}

ReportAndroidActionParams androidActionReportToWire(
  String requestId,
  AndroidActionResult result,
) => ReportAndroidActionParams(
  requestId: requestId,
  app: result.app,
  target: _shortened(result.target, maxAndroidTargetLength),
  elements: result.elements,
);

ReportAndroidActionParams androidFailureReportToWire(
  String requestId,
  AndroidControlFailure failure,
) => ReportAndroidActionParams(
  requestId: requestId,
  app: failure.app,
  elements: failure.elements,
  error: _androidControlErrorToWire(failure.error),
  detail: _shortened(failure.detail, maxAndroidDetailLength),
);

/// Counts characters like Python does, which never splits a surrogate pair.
String? _shortened(String? text, int maxLength) =>
    text == null || text.length <= maxLength
    ? text
    : String.fromCharCodes(text.runes.take(maxLength));

WireAndroidControlError _androidControlErrorToWire(AndroidControlError error) =>
    switch (error) {
      AndroidControlError.closed => WireAndroidControlError.CLOSED,
      AndroidControlError.stopped => WireAndroidControlError.STOPPED,
      AndroidControlError.off => WireAndroidControlError.OFF,
      AndroidControlError.expired => WireAndroidControlError.EXPIRED,
      AndroidControlError.forbidden => WireAndroidControlError.FORBIDDEN,
      AndroidControlError.stale => WireAndroidControlError.STALE,
      AndroidControlError.notFound => WireAndroidControlError.NOT_FOUND,
      AndroidControlError.failed => WireAndroidControlError.FAILED,
      AndroidControlError.interrupted => WireAndroidControlError.INTERRUPTED,
    };

AndroidAction _androidActionFromWire(AndroidActionWire wire) => switch (wire) {
  AndroidActionWire(kind: WireAndroidActionKind.OPEN_APP, :final app?) =>
    OpenAppAction(app),
  AndroidActionWire(kind: WireAndroidActionKind.OPEN_LINK, :final link?) =>
    OpenLinkAction(link),
  AndroidActionWire(
    kind: WireAndroidActionKind.TAP,
    :final element?,
    x: null,
    y: null,
    :final gesture?,
  ) =>
    TapElementAction(element, _tapGestureFromWire(gesture)),
  AndroidActionWire(
    kind: WireAndroidActionKind.TAP,
    element: null,
    :final x?,
    :final y?,
    :final gesture?,
  ) =>
    TapPointAction((x: x, y: y), _tapGestureFromWire(gesture)),
  AndroidActionWire(
    kind: WireAndroidActionKind.TYPE,
    :final text?,
    :final replace?,
    :final submit?,
  ) =>
    TypeTextAction(
      text,
      element: wire.element,
      replace: replace,
      submit: submit,
    ),
  AndroidActionWire(kind: WireAndroidActionKind.SCROLL, :final direction?) =>
    ScrollAction(_scrollDirectionFromWire(direction), element: wire.element),
  AndroidActionWire(
    kind: WireAndroidActionKind.SWIPE,
    :final x?,
    :final y?,
    :final toX?,
    :final toY?,
    :final hold?,
  ) =>
    SwipeAction(from: (x: x, y: y), to: (x: toX, y: toY), hold: hold),
  AndroidActionWire(
    kind: WireAndroidActionKind.PINCH,
    x: null,
    y: null,
    :final scalePercent?,
    :final rotation?,
  ) =>
    PinchAction(
      element: wire.element,
      point: null,
      scalePercent: scalePercent,
      rotation: rotation,
    ),
  AndroidActionWire(
    kind: WireAndroidActionKind.PINCH,
    element: null,
    :final x?,
    :final y?,
    :final scalePercent?,
    :final rotation?,
  ) =>
    PinchAction(
      element: null,
      point: (x: x, y: y),
      scalePercent: scalePercent,
      rotation: rotation,
    ),
  AndroidActionWire(kind: WireAndroidActionKind.PRESS_KEY, :final key?) =>
    PressKeyAction(_androidKeyFromWire(key)),
  AndroidActionWire(
    kind: WireAndroidActionKind.PERFORM,
    :final element?,
    :final name?,
  ) =>
    PerformElementAction(element, name, value: wire.value),
  _ => throw const FormatException('Incomplete Android action'),
};

TapGesture _tapGestureFromWire(WireTapGesture gesture) => switch (gesture) {
  WireTapGesture.TAP => TapGesture.tap,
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

AndroidKey _androidKeyFromWire(WireAndroidKey key) => switch (key) {
  WireAndroidKey.BACK => AndroidKey.back,
  WireAndroidKey.HOME => AndroidKey.home,
  WireAndroidKey.RECENTS => AndroidKey.recents,
  WireAndroidKey.ENTER => AndroidKey.enter,
  WireAndroidKey.NOTIFICATIONS => AndroidKey.notifications,
  WireAndroidKey.QUICK_SETTINGS => AndroidKey.quickSettings,
};

/// Hermes waits minutes for an answer, so an action that can't be read still
/// has to get one.
Iterable<RpcServerEvent> _unreadableEvent(String method, Object? params) =>
    switch (params) {
      {
        'request_id': final String requestId,
        'conversation_id': final String conversationId,
      }
          when method == rpcEventAndroidAction =>
        [
          AndroidActionServerEvent(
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
          noticeSeen: (wire) => [NoticeSeenServerEvent(wire.eventId)],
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
          androidAction: (wire) => [
            AndroidActionServerEvent(
              requestId: wire.requestId,
              conversationId: wire.conversationId,
              action: _androidActionFromWire(wire.action),
            ),
          ],
          prompt: (wire) => [promptServerEventFromWire(wire)],
          promptClosed: (wire) => [PromptClosedServerEvent(wire.promptId)],
          screenRequest: (wire) => [
            ScreenRequestServerEvent(
              requestId: wire.requestId,
              conversationId: wire.conversationId,
              picture: wire.picture ?? true,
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
    return RpcTransportException(details, errorCode: code);
  }

  final RpcErrorData(:reason, :protocolVersion, :resetsAtMs) = errorData;
  return switch (reason) {
    rpcReasonUnsupportedProtocolVersion when protocolVersion != null =>
      UnsupportedProtocolVersionException(
        details,
        protocolVersion: protocolVersion,
      ),
    rpcReasonPairingUnavailable => PairingUnavailableException(details),
    rpcReasonUnauthorized => UnauthorizedRpcException(details),
    rpcReasonGatewayUnavailable => GatewayUnavailableRpcException(details),
    rpcReasonNotFound => NotFoundRpcException(details),
    rpcReasonConflict => ConflictRpcException(details),
    rpcReasonInvalidParams => InvalidRpcParamsException(details),
    rpcReasonLiveNotSignedIn => LiveNotSignedInRpcException(details),
    rpcReasonLiveUsedUp when resetsAtMs != null => LiveUsedUpRpcException(
      details,
      resetsAt: fromUtcEpochMs(resetsAtMs),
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
