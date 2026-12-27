import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/live/domain/call_transcript.dart';
import 'package:apollo/live/domain/chat_follower.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/progress_notes.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/spoken_question.dart';
import 'package:apollo/live/domain/spoken_requests.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:apollo/shared/collections/list_equality.dart';

const _retryDelay = Duration(seconds: 2);

/// How long a request may be neither here nor with Hermes, between two events.
const _settleDelay = Duration(seconds: 3);

final class HermesLiveChat._({
  required final ChatService _service,
  required final ChatIdGenerator _idGenerator,
  @override required final String conversationId,
  required final Timer Function(Duration, void Function()) _startTimer,
  required final String Function(ActivityStep step) _describeStep,
  required Conversation? conversation,
}) implements LiveChat, CallInChat {
  this {
    _service.call = this;
    _follower = ChatFollower(
      emit: _emit,
      onReadThrough: (messageId) =>
          unawaited(_service.markRead(conversationId, messageId)),
      onLeftUnread: (eventId) => unawaited(_service.leaveUnread(eventId)),
      lastMessageId: conversation?.latestMessageId ?? 0,
      hasUnread: conversation?.hasUnread ?? false,
    );
    _spoken = SpokenRequests(
      startTimer: _startTimer,
      onStop: (words) => _stopping = _stop(words),
      onScreenNeeded: (question) => _emit(ScreenNeeded(question)),
      onScreenLeft: () => _emit(const ScreenLeft()),
    );
    _progress = ProgressNotes(
      startTimer: _startTimer,
      onNote: (text) => _emit(ProgressNoted(text)),
    );
    if (_isHermesWorking) {
      _follower.startTurn(_service.turnMessageIdFor(conversationId));
    }
    if (!_isConnected) _missedEvents = [];
    _subscriptions = [
      _service.appliedEvents.listen(_onEvent),
      _service.connectionStates.listen((_) => _onConnectionState()),
      _service.watchConnectionSnapshot().listen((_) => _showOutage()),
      _service.watchOutbox(conversationId).listen(_onOutbox),
      _service.readPositions.listen(_onReadPositions),
      _service.watchDeletedConversations().listen(_onDeleted),
      _service.watchOpenPrompts().listen((_) => _showPrompts()),
      _service.watchRespondingPromptIds().listen((_) => _showApproval()),
      _service.conversationSyncChanges.listen((_) => _showPrompts()),
    ];
    _showPrompts();
  }

  /// Goes on in the given chat, or in a new one.
  static Future<HermesLiveChat> open({
    required ChatService service,
    required ChatIdGenerator idGenerator,
    required String? conversationId,
    required Timer Function(Duration, void Function()) startTimer,
    required String Function(ActivityStep step) describeStep,
  }) async => HermesLiveChat._(
    service: service,
    idGenerator: idGenerator,
    conversationId: conversationId ?? idGenerator.nextConversationId(),
    startTimer: startTimer,
    describeStep: describeStep,
    conversation: conversationId == null
        ? null
        : await service.watchConversation(conversationId).first,
  );

  late final ChatFollower _follower;
  late final SpokenRequests _spoken;
  late final ProgressNotes _progress;
  late final List<StreamSubscription<void>> _subscriptions;

  final _events = StreamController<LiveChatEvent>();
  final _handOvers = <Future<String?>>{};

  /// What was said but isn't in the chat, because it was no request to Hermes.
  final _unsavedLines = <SpokenLine>[];

  /// What is on its way to the chat.
  final _asking = <SpokenRequest>[];
  List<SpokenLine> _talk = const [];
  bool _hasAskedHermes = false;
  bool _isDeleted = false;
  final _isSavedAlone = Completer<bool>();
  Map<String, OutboxMessage> _unsent = const {};

  /// Held back while it isn't known what happened before them.
  List<ChatGatewayEvent>? _missedEvents;
  int _catchUps = 0;
  Timer? _retry;
  Timer? _settling;

  ChatActivePrompt? _question;
  bool _isQuestionTold = false;
  ChatActivePrompt? _approvalPrompt;
  LiveApproval? _approval;
  String? _approvalError;

  /// A new one after each answer that didn't get through, because the same news
  /// is only told once.
  String? _approvalNewsId;
  final _promptEventIds = <String, String>{};
  int _failedAnswers = 0;

  PhoneTask? _phoneTask;

  Future<void>? _stopping;
  int _stops = 0;

  /// Requests reach Hermes in the order they were made, also when looking at
  /// the screen takes longer for the first.
  Future<void> _earlierRequest = Future.value();

  String? _outageId;
  int _outages = 0;

  @override
  Stream<LiveChatEvent> get events => _events.stream;

  @override
  Future<bool> get isSavedAlone => _isSavedAlone.future;

  bool get _isConnected =>
      _service.connectionState == ChatGatewayConnectionState.connected;

  bool get _isHermesWorking =>
      _service.activeTurnConversations.contains(conversationId);

  @override
  void hear(
    VoiceEvent event, {
    required bool isTellingNews,
    required ScreenInCall? screen,
  }) {
    _spoken.hear(event, isTellingNews: isTellingNews, screen: screen);
    _showTalk();
  }

  void _showTalk() {
    final talk = [
      ..._unsavedLines,
      for (final request in _asking) ...request.lines,
      ..._spoken.rest,
    ];
    if (listsEqual(talk, _talk)) return;
    _talk = talk;
    _emit(TalkChanged(talk));
  }

  @override
  Future<String?> handOver({
    required String requestId,
    required String text,
    required PhoneAccess access,
    required LookFirst lookFirst,
  }) async {
    final handOver = _handOver(
      requestId,
      text,
      access: access,
      lookFirst: lookFirst,
    );
    _handOvers.add(handOver);
    try {
      return await handOver;
    } finally {
      _handOvers.remove(handOver);
      _showTalk();
    }
  }

  Future<String?> _handOver(
    String requestId,
    String handedOver, {
    required PhoneAccess access,
    required LookFirst lookFirst,
  }) async {
    final stopsBefore = _stops;
    final taken = await _spoken.take(handedOver);
    if (taken == null) {
      await _stopping;
      _emit(RequestFinished(requestId));
      return null;
    }
    _asking.add(taken.request);
    try {
      return await _ask(requestId, taken, access, lookFirst, stopsBefore);
    } finally {
      _asking.remove(taken.request);
    }
  }

  Future<String?> _ask(
    String requestId,
    TakenRequest taken,
    PhoneAccess access,
    LookFirst lookFirst,
    int stopsBefore,
  ) async {
    final (:request, :needsScreen) = taken;
    if (!needsScreen &&
        await _answerQuestion(requestId, request.sinceQuestion)) {
      _unsavedLines.addAll(request.lines.where((line) => !line.isRequest));
      return null;
    }
    final earlier = _earlierRequest;
    final done = Completer<void>();
    // Android's question can stay open for long, so nothing waits for that.
    if (!needsScreen) _earlierRequest = done.future;
    try {
      final answer = await lookFirst(request.latest, needsScreen: needsScreen);
      if (answer is ForHermes) await earlier;
      final isStopped = _stops > stopsBefore;
      if (answer is ForHermes && !isStopped) {
        return await _send(requestId, request, access);
      }
      if (!isStopped) _keepUnasked(request, answer);
      if (answer is SeenOnScreen && !isStopped) {
        _emit(NewsArrived(_newsFromScreen(requestId, request.latest, answer)));
      }
      _emit(RequestFinished(requestId));
      return null;
    } finally {
      done.complete();
    }
  }

  void _keepUnasked(SpokenRequest request, LookAnswer answer) {
    for (final line in request.lines) {
      _unsavedLines.add(spokenLine(line.text, isUser: line.isUser));
    }
    if (answer case SeenOnScreen(:final text)) {
      _unsavedLines.add(spokenLine(text, isUser: false));
    }
  }

  @override
  SpokenBefore takeSpokenBefore(String text) {
    final (:context, :lines) = _spoken.takeRest();
    final before = [..._unsavedLines, ...lines];
    _unsavedLines.clear();
    if (before.isEmpty) return (context: context, lines: const []);
    return (
      context: context,
      lines: newestLines([
        ...before,
        if (text.isNotEmpty) (isUser: true, isRequest: true, text: text),
      ]),
    );
  }

  @override
  void followTyped(OutboxMessage message) {
    final OutboxMessage(clientMessageId: messageId, :text) = message;
    final names = [for (final file in message.attachments) file.name];
    final request = [
      text,
      ...names,
    ].where((part) => part.isNotEmpty).join(', ');
    _hasAskedHermes = true;
    _follower.addRequest(messageId, messageId: messageId, text: request);
    _emit(RequestTyped(messageId: messageId, text: request));
    _showTalk();
    _showOutage();
  }

  Future<String> _send(
    String requestId,
    SpokenRequest request,
    PhoneAccess access,
  ) async {
    final lines = newestLines([..._unsavedLines, ...request.lines]);
    _unsavedLines.clear();
    _hasAskedHermes = true;
    final message = await _service.enqueueMessage(
      conversationId: conversationId,
      rawText: request.text,
      canShowScreen: access.canShowScreen,
      canControlPhone: access.canControlPhone,
      fromLive: true,
      callContext: request.context,
      spokenLines: lines,
    );
    final messageId = message.clientMessageId;
    _follower.addRequest(requestId, messageId: messageId, text: request.text);
    _showOutage();
    unawaited(_service.flushOutbox(userInitiated: true));
    return messageId;
  }

  News _newsFromScreen(String requestId, String request, SeenOnScreen seen) =>
      News(
        id: 'screen-$requestId',
        kind: NewsKind.result,
        text: seen.text,
        request: request,
      );

  /// Only once the voice has asked it. Before that, the user can't have meant
  /// the question.
  Future<bool> _answerQuestion(String requestId, List<String> said) async {
    final prompt = _question;
    final question = prompt?.content;
    if (prompt == null || question is! ChatQuestionPrompt) return false;
    if (!_isQuestionTold || !_isOpen(prompt)) return false;
    final answer = answerTo(question, said);
    if (answer == null) return false;
    _follower.addAnswer(requestId);
    final isAccepted = await _respond(prompt.promptId, answer);
    if (!isAccepted) _follower.takeBackAnswer(requestId);
    return isAccepted;
  }

  Future<bool> _respond(String promptId, ChatPromptResponse response) async {
    try {
      return await _service.respondToPrompt(
        promptId: promptId,
        response: response,
      );
    } on ChatException {
      return false;
    }
  }

  Future<void> _stop(String? words) async {
    _stops++;
    _emit(const StopAsked());
    _follower.askToStop();
    _showPhoneTask();
    final isOneOnItsWay = await _holdBackUnsent();
    if (isOneOnItsWay) await _service.waitForSend(conversationId);
    try {
      final hasStopped = await _service.stopTurn(conversationId);
      _emit(
        ProgressNoted(
          hasStopped ? 'Hermes has stopped.' : 'Hermes had nothing to stop.',
        ),
      );
      if (!hasStopped || !_follower.isHermesWorking) await _settle();
    } on ChatException {
      _onStopFailed(words);
    }
  }

  Future<bool> _holdBackUnsent() async {
    var isOneOnItsWay = false;
    final open = _follower.openMessageIds.toSet();
    for (final message in await _service.watchOutbox(conversationId).first) {
      final messageId = message.clientMessageId;
      if (!open.contains(messageId)) continue;
      if (await _service.cancelUnsent(messageId)) {
        _follower.dropRequest(messageId);
      } else {
        isOneOnItsWay = true;
      }
    }
    _showOutage();
    return isOneOnItsWay;
  }

  void _onStopFailed(String? words) {
    if (_follower.openMessageIds.isEmpty && !_follower.isHermesWorking) {
      _emit(
        const ProgressNoted(
          "Hermes can't be reached, but nothing seems to be going on.",
        ),
      );
      return;
    }
    _emit(
      NewsArrived(
        News(
          id: 'stop-$_stops',
          kind: NewsKind.failure,
          text: "Hermes can't be reached, so what it is doing goes on.",
          request: words,
        ),
      ),
    );
  }

  @override
  Future<void> answerApproval(String promptId, String choice) async {
    final approval = _approval;
    if (approval == null || approval.promptId != promptId) return;
    if (approval.isSubmitting || !_isOpen(_approvalPrompt)) return;
    final action = approval.prompt.actions
        .where((action) => action.choice == choice)
        .firstOrNull;
    if (action == null) return;
    _approvalError = null;
    try {
      await _service.respondToPrompt(
        promptId: promptId,
        response: ChatApprovalDecisionResponse(
          choice: choice,
          label: action.label,
        ),
      );
    } on ChatException catch (error) {
      if (_approvalPrompt case final prompt? when prompt.promptId == promptId) {
        _approvalError = error.message;
        final newsId = _approvalNewsId = '$promptId-${++_failedAnswers}';
        if (_promptEventIds[promptId] case final eventId?) {
          _promptEventIds[newsId] = eventId;
        }
        _emit(NewsArrived(_newsOf(prompt, id: newsId)));
      }
    }
    _showPrompts();
  }

  @override
  void report(NewsReport report) {
    final (:newsId, :outcome) = report;
    final eventIds = _follower.eventIdsOf(newsId);
    if (outcome == NewsOutcome.leftUnread) {
      for (final eventId in [...eventIds, ?_promptEventIds[newsId]]) {
        unawaited(_service.leaveUnread(eventId));
      }
      return;
    }
    for (final eventId in eventIds) {
      unawaited(_service.acknowledgeTold(eventId));
    }
    if (newsId == _question?.promptId) _isQuestionTold = true;
    _follower.onTold(newsId);
  }

  @override
  Future<void> close() async {
    _service.call = null;
    _spoken.release();
    // Whoever handed it over learns about a failure.
    await [
      for (final handOver in _handOvers) handOver.then((_) {}, onError: (_) {}),
    ].wait;
    _saveRest();
    _progress.stop();
    _retry?.cancel();
    _settling?.cancel();
    _catchUps++;
    await [for (final subscription in _subscriptions) subscription.cancel()]
        .wait;
    unawaited(_events.close());
  }

  void _saveRest() {
    if (_isSavedAlone.isCompleted) return;
    final lines = [..._unsavedLines, ..._spoken.takeRest().lines];
    if (!_hasAskedHermes) return _isSavedAlone.complete(_saveCall(lines));
    _isSavedAlone.complete(false);
    if (lines.isEmpty) return;
    unawaited(_service.addEndOfCall(conversationId, newestLines(lines)));
  }

  Future<bool> _saveCall(List<SpokenLine> lines) async {
    if (_isDeleted || !lines.any((line) => line.isUser)) return false;
    final mayMissReply = _missedEvents != null || _follower.isHermesWorking;
    var isSaved = false;
    for (var start = 0; start < lines.length; start += maxLines) {
      final messageId = await _service.addCall(
        conversationId,
        _idGenerator.nextClientMessageId(),
        lines.sublist(start, math.min(start + maxLines, lines.length)),
      );
      if (messageId == null) return isSaved;
      isSaved = true;
      if (!mayMissReply) _follower.onCallSaved(messageId);
    }
    return isSaved;
  }

  void _emit(LiveChatEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _onEvent(ChatGatewayEvent event) {
    if (event is ChatConnectionLostEvent) {
      _onConnectionLost();
      return;
    }
    if (event case ChatPromptEvent(:final prompt, :final eventId?)) {
      _promptEventIds[prompt.promptId] = eventId;
    }
    if (_conversationOf(event) != conversationId) return;
    if (event is ChatStepEvent) {
      _showStep(event.step);
      return;
    }
    if (event is ChatTurnEvent) _progress.stop();
    final missedEvents = _missedEvents;
    if (missedEvents == null) {
      _follower.follow(event);
      _showPhoneTask();
    } else {
      missedEvents.add(event);
    }
  }

  void _showStep(ActivityStep step) {
    if (step.kind != ActivityStepKind.tool) return;
    if (step.status != ActivityStepStatus.running) return;
    _progress.show(_describeStep(step));
  }

  void _onConnectionLost() {
    _progress.stop();
    _follower.loseConnection();
    _showPhoneTask();
    _missedEvents = [];
    _catchUps++;
    if (_isConnected) unawaited(_catchUp());
  }

  void _onConnectionState() {
    if (_isConnected && _missedEvents != null) unawaited(_catchUp());
  }

  /// For requests that Hermes has, but says nothing about.
  Future<void> _settle() async {
    if (_missedEvents != null || _follower.openMessageIds.isEmpty) return;
    _missedEvents = [];
    await _catchUp();
  }

  Future<void> _catchUp() async {
    _retry?.cancel();
    final attempt = ++_catchUps;
    final List<IncomingChatMessage> messages;
    try {
      messages = await _service.fetchMessagesAfter(
        conversationId,
        _follower.lastMessageId,
      );
    } on ChatException {
      if (attempt == _catchUps && _isConnected) {
        _retry = _startTimer(_retryDelay, () => unawaited(_catchUp()));
      }
      return;
    }
    final outbox = await _service.watchOutbox(conversationId).first;
    final since = _missedEvents;
    if (attempt != _catchUps || since == null) return;
    _missedEvents = null;
    final known = {
      for (final event in since)
        if (event is ChatIncomingMessageEvent) event.message.serverMessageId,
    };
    _follower.catchUp(
      missed: [
        for (final message in messages)
          if (!known.contains(message.serverMessageId)) message,
      ],
      since: since,
      waitingIds: {
        for (final message in outbox) message.clientMessageId,
        ..._pendingIds,
      },
      isHermesWorking: _isHermesWorking,
    );
    _showPhoneTask();
  }

  void _showPhoneTask() {
    final id = _follower.phoneRequestId;
    final task = id == null ? null : (id: id, conversationId: conversationId);
    if (task == _phoneTask) return;
    _phoneTask = task;
    _emit(PhoneTaskChanged(task));
  }

  Iterable<String> get _pendingIds => _service
      .pendingMessages(conversationId)
      .map((message) => message.clientMessageId);

  bool get _isAnyUnaccounted => _follower.openMessageIds.any(
    (messageId) =>
        !_unsent.containsKey(messageId) &&
        !_follower.isInTurn(messageId) &&
        !_pendingIds.contains(messageId),
  );

  void _onOutbox(List<OutboxMessage> messages) {
    _unsent = {
      for (final message in messages)
        if (message.status != OutboxMessageStatus.failed)
          message.clientMessageId: message,
    };
    for (final message in messages) {
      if (message.status != OutboxMessageStatus.failed) continue;
      _follower.failRequest(
        message.clientMessageId,
        "This didn't reach Hermes. It can be sent again from the chat.",
      );
    }
    _showOutage();
    if (!_isAnyUnaccounted) return;
    _settling?.cancel();
    _settling = _startTimer(_settleDelay, () {
      if (_isAnyUnaccounted && _isConnected) unawaited(_settle());
    });
  }

  void _showOutage() {
    final waiting = _follower.openMessageIds
        .where(_unsent.containsKey)
        .firstOrNull;
    final outageId = _outageId;
    final connection = _service.connectionSnapshot;
    if (outageId != null && (waiting == null || connection.isConnected)) {
      _outageId = null;
      _emit(NewsWithdrawn(outageId));
    }
    if (_outageId != null || waiting == null || !connection.hasFailed) return;
    final id = _outageId = 'outage-${++_outages}';
    _emit(
      NewsArrived(
        News(
          id: id,
          kind: NewsKind.failure,
          text:
              "Hermes can't be reached right now. It gets the request as soon "
              'as the connection is back.',
          request: _follower.textOf(waiting),
        ),
      ),
    );
  }

  void _onReadPositions(Map<String, int> positions) {
    if (positions[conversationId] case final position?) {
      _follower.onReadThrough(position);
    }
  }

  void _onDeleted(String deletedId) {
    if (deletedId != conversationId) return;
    _isDeleted = true;
    _follower.onDeleted();
    _showPhoneTask();
  }

  ChatActivePrompt? _oldest(ChatPromptKind kind) => _service
      .openPromptsFor(conversationId)
      .where((prompt) => prompt.kind == kind)
      .firstOrNull;

  bool _isOpen(ChatActivePrompt? prompt) => _service
      .openPromptsFor(conversationId)
      .any((open) => open.promptId == prompt?.promptId);

  /// One of each can show at once: the voice asks the question, and only a tap
  /// answers the approval.
  void _showPrompts() {
    final question = _oldest(ChatPromptKind.question);
    if (_replaceNews(_question, question, newsId: _question?.promptId)) {
      _question = question;
      _isQuestionTold = false;
      if (question != null) _spoken.onQuestion();
    }
    final approval = _oldest(ChatPromptKind.approval);
    if (_replaceNews(_approvalPrompt, approval, newsId: _approvalNewsId)) {
      _approvalPrompt = approval;
      _approvalNewsId = approval?.promptId;
      _approvalError = null;
    }
    _showApproval();
  }

  /// Without a connection the app knows no prompts, although they still wait.
  bool _replaceNews(
    ChatActivePrompt? previous,
    ChatActivePrompt? next, {
    required String? newsId,
  }) {
    if (next?.promptId == previous?.promptId) return false;
    if (next == null && !_service.conversationsSynced) return false;
    if (newsId != null) _emit(NewsWithdrawn(newsId));
    if (next != null) _emit(NewsArrived(_newsOf(next, id: next.promptId)));
    return true;
  }

  News _newsOf(ChatActivePrompt prompt, {required String id}) {
    final question = prompt.content;
    final request = _follower.currentRequest;
    if (question is! ChatQuestionPrompt) {
      return News.approval(id: id, request: request);
    }
    return News(
      id: id,
      kind: NewsKind.question,
      text: spokenQuestion(question),
      request: request,
    );
  }

  void _showApproval() {
    final prompt = _isOpen(_approvalPrompt) ? _approvalPrompt : null;
    final approval = prompt?.content;
    final next = prompt == null || approval is! ChatApprovalPrompt
        ? null
        : (
            promptId: prompt.promptId,
            prompt: approval,
            isSubmitting: _service.respondingPromptIds.contains(
              prompt.promptId,
            ),
            error: _approvalError,
          );
    if (next == _approval) return;
    _approval = next;
    // The answer is on its way, so nothing needs to be said about it.
    if (_approvalNewsId case final newsId? when next?.isSubmitting ?? false) {
      _emit(NewsWithdrawn(newsId));
    }
    _emit(ApprovalChanged(next));
  }
}

String? _conversationOf(ChatGatewayEvent event) => switch (event) {
  ChatPendingMessageEvent(:final message) => message.conversationId,
  ChatIncomingMessageEvent(:final message) => message.conversationId,
  ChatTurnEvent(:final conversationId) => conversationId,
  ChatStepEvent(:final conversationId) => conversationId,
  _ => null,
};
