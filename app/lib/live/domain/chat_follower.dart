import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/read_progress.dart';
import 'package:apollo/live/domain/spoken_text.dart';

const _finishedSilently = 'Hermes finished without an answer.';
const _failed = 'Something went wrong while Hermes worked on this.';
const _lost = 'Hermes stopped before it was done.';

/// Finds out from one chat's events which request each message from Hermes
/// belongs to, so that every request ends in one outcome.
///
/// Hermes works in turns, and one reply covers everything the user said during
/// the turn.
final class ChatFollower({
  required final void Function(LiveChatEvent) _emit,

  /// The chat counts as read up to this message.
  required final void Function(int messageId) _onReadThrough,

  /// No news comes of what Hermes sent with this event ID.
  required final void Function(String eventId) _onLeftUnread,
  required var int _lastMessageId,
  bool hasUnread = false,
}) {
  this {
    if (hasUnread) _read.add(_lastMessageId, isKnown: false);
  }

  final ReadProgress _read = ReadProgress();
  final _requests = <String, _Request>{};
  final _told = <int>{};
  final _eventIds = <String, Set<String>>{};

  /// Of the failure that is being followed, until news has come of it.
  String? _failureEventId;
  _Turn? _turn;

  /// The latest message known here. Anything newer was missed.
  int get lastMessageId => _lastMessageId;

  bool get isHermesWorking => _turn != null;

  /// What the user asked for in the turn that is going on.
  String? get currentRequest => _wordsOf([
    for (final messageId in _turn?.messageIds ?? const <String>{})
      ?_requests[messageId],
  ]);

  /// The request that lets Hermes use this phone. When another device adds to
  /// the turn, nobody at this phone may be waiting for it anymore.
  String? get phoneRequestId {
    final turn = _turn;
    final latest = turn?.latestMessageId;
    if (turn == null || latest == null) return null;
    final mayUsePhone = turn.isConfirmed && !turn.isStopping;
    return mayUsePhone && (_requests[latest]?.isOpen ?? false) ? latest : null;
  }

  /// The messages with an open request.
  Iterable<String> get openMessageIds => [
    for (final MapEntry(key: messageId, value: request) in _requests.entries)
      if (request.isOpen) messageId,
  ];

  bool isInTurn(String messageId) =>
      _turn?.messageIds.contains(messageId) ?? false;

  String? textOf(String messageId) => _requests[messageId]?.text;

  /// The events that the news [newsId] is about.
  Set<String> eventIdsOf(String newsId) => _eventIds[newsId] ?? const {};

  void addRequest(String requestId, {required String messageId, String? text}) {
    _requests[messageId] = _Request(requestId, text);
  }

  /// An answer isn't a message, but what comes of it is in the turn's reply.
  void addAnswer(String requestId) {
    addRequest(requestId, messageId: requestId);
    (_turn ??= _Turn()).messageIds.add(requestId);
  }

  void takeBackAnswer(String requestId) {
    _requests.remove(requestId);
    _turn?.messageIds.remove(requestId);
  }

  void failRequest(String messageId, String reason) {
    final request = _requests[messageId];
    if (request == null || !request.isOpen) return;
    _turn?.messageIds.remove(messageId);
    _fail([request], reason);
    _finish(request);
  }

  /// For a request that was stopped before Hermes started on it.
  void dropRequest(String messageId) {
    final request = _requests[messageId];
    if (request == null || !request.isOpen) return;
    _noteDropped(request);
    _finish(request);
  }

  /// Ends the use of the phone at once, however long Hermes takes to stop.
  void askToStop() => _turn?.isStopping = true;

  void startTurn(String? messageId) {
    final turn = _turn;
    if (turn != null && turn.isStartedBy(messageId)) {
      turn
        ..startedBy = messageId
        ..isConfirmed = true;
      return;
    }
    _endTurn(silently: _lost);
    _turn = _Turn(startedBy: messageId, isConfirmed: true);
  }

  void follow(ChatGatewayEvent event) {
    switch (event) {
      case ChatPendingMessageEvent(:final message, removed: true):
        dropRequest(message.clientMessageId);
      case ChatIncomingMessageEvent(:final message, :final eventId):
        if (eventId != null && message.serverMessageId != null) {
          _addEvent(eventId, newsId: '${message.serverMessageId}');
        }
        _onMessage(message);
      case ChatTurnEvent(status: ChatTurnStatus.started):
        startTurn(event.clientMessageId);
      case ChatTurnEvent(status: ChatTurnStatus.failed):
        _failureEventId = event.eventId;
        _onTurnEnded(event);
        if (_failureEventId case final eventId?) _onLeftUnread(eventId);
        _failureEventId = null;
      case ChatTurnEvent():
        _onTurnEnded(event);
      case _:
        break;
    }
  }

  /// The turn may end without a word from here on.
  void loseConnection() => _turn?.isConfirmed = false;

  /// Sorts out what happened without a connection. Requests in [waitingIds]
  /// are still to be done.
  void catchUp({
    required List<IncomingChatMessage> missed,
    required List<ChatGatewayEvent> since,
    required Set<String> waitingIds,
    required bool isHermesWorking,
  }) {
    if (since.whereType<ChatTurnEvent>().firstOrNull
        case ChatTurnEvent(
          status: ChatTurnStatus.started,
          clientMessageId: final messageId?,
        )
        when isInTurn(messageId)) {
      _turn?.isConfirmed = true;
    }
    missed.forEach(_onMessage);
    since.forEach(follow);
    if (isHermesWorking) {
      _turn?.isConfirmed = true;
    } else {
      _endTurn(silently: _lost);
    }
    for (final messageId in openMessageIds) {
      if (waitingIds.contains(messageId) || isInTurn(messageId)) continue;
      failRequest(messageId, _lost);
    }
  }

  void onTold(String newsId) {
    final messageId = int.tryParse(newsId);
    if (messageId == null) return;
    _read.markKnown(messageId);
    _advanceRead();
  }

  /// The voice still tells it. The chat may just be open during the call, and
  /// the voice can only answer questions about what it knows.
  void onReadThrough(int messageId) => _read.markReadThrough(messageId);

  /// The user knows what they said themselves.
  void onCallSaved(int messageId) => _markKnown(messageId);

  void onDeleted() {
    _turn = null;
    openMessageIds.forEach(dropRequest);
    for (final id in _read.markReadThrough(_lastMessageId)) {
      if (!_told.add(id)) _emit(NewsWithdrawn('$id'));
    }
  }

  void _onMessage(IncomingChatMessage message) {
    final id = message.serverMessageId;
    if (id != null && id > _lastMessageId) _lastMessageId = id;
    if (id != null && message.isOnlyTalk) {
      _markKnown(id);
    } else if (message.role == ChatMessageRole.user) {
      _onUserMessage(message);
    } else if (id != null && message.isUnfinished) {
      _markKnown(id);
    } else if (id != null) {
      _onReply(id, message);
    }
  }

  void _markKnown(int id) {
    _read.add(id, isKnown: true);
    _advanceRead();
  }

  void _onUserMessage(IncomingChatMessage message) {
    _closeReplyBefore();
    final ids = [?message.clientMessageId, ...message.mergedClientMessageIds];
    (_turn ??= _Turn())
      ..messageIds.addAll(ids)
      ..latestMessageId = ids.lastOrNull;
    if (message.serverMessageId case final id?) _markKnown(id);
  }

  /// Messages without an ID never get here. They are passing remarks from
  /// Hermes, such as that it is trying again.
  void _onReply(int id, IncomingChatMessage message) {
    if (_turn?.reply?.serverMessageId == id) {
      _turn?.reply = message;
      return;
    }
    if (_told.contains(id)) return;
    _read.add(id, isKnown: false);
    _closeReplyBefore();
    final turn = _turn;
    if (turn == null) {
      _tell(message, kind: NewsKind.unrequested);
      return;
    }
    turn.reply = message;
    if (!turn.isConfirmed) _endTurn(silently: _lost);
  }

  /// A turn has one reply, and nothing comes after it. So an earlier one was
  /// something else, unless the end of the turn was missed.
  void _closeReplyBefore() {
    final turn = _turn;
    final reply = turn?.reply;
    if (turn == null || reply == null) return;
    if (!turn.isConfirmed) {
      _endTurn(silently: _lost);
      return;
    }
    turn.reply = null;
    _tell(reply, kind: NewsKind.unrequested);
  }

  void _onTurnEnded(ChatTurnEvent event) {
    final messageId = event.clientMessageId;
    final hasFailed = event.status == ChatTurnStatus.failed;
    final reason = switch (event.status) {
      ChatTurnStatus.stopped => null,
      ChatTurnStatus.failed => _failed,
      _ => _finishedSilently,
    };
    if (messageId == null || _endsWholeTurn(messageId, hasFailed: hasFailed)) {
      _endTurn(silently: reason, hasFailed: hasFailed);
    } else if (reason == null) {
      dropRequest(messageId);
    } else {
      failRequest(messageId, reason);
    }
  }

  /// Something the user added can fail alone, while the turn goes on.
  bool _endsWholeTurn(String messageId, {required bool hasFailed}) {
    final turn = _turn;
    if (turn == null || !isInTurn(messageId)) return false;
    return !hasFailed || !turn.isConfirmed || turn.startedBy == messageId;
  }

  /// Without a reply, the requests fail with [silently]. When that is null too,
  /// the user stopped them.
  void _endTurn({required String? silently, bool hasFailed = false}) {
    final turn = _turn;
    if (turn == null) return;
    _turn = null;
    final requests = [
      for (final messageId in turn.messageIds) ?_requests[messageId],
    ];
    final open = [
      for (final request in requests)
        if (request.isOpen) request,
    ];
    final reply = turn.reply;
    if (reply != null) {
      _tell(reply, kind: _kindOf(requests, hasFailed), requests: requests);
    } else if (silently == null) {
      open.forEach(_noteDropped);
    } else if (open.isNotEmpty) {
      _fail(open, silently);
    }
    open.forEach(_finish);
  }

  static NewsKind _kindOf(List<_Request> requests, bool hasFailed) {
    if (hasFailed) return NewsKind.failure;
    return requests.isEmpty ? NewsKind.unrequested : NewsKind.result;
  }

  void _tell(
    IncomingChatMessage message, {
    required NewsKind kind,
    List<_Request> requests = const [],
  }) {
    final id = message.serverMessageId!;
    if (!_told.add(id)) return;
    _emitNews(
      News(
        id: '$id',
        kind: kind,
        text: _spoken(message),
        request: _wordsOf(requests),
      ),
    );
  }

  void _emitNews(News news) {
    if (_failureEventId case final eventId?) {
      _addEvent(eventId, newsId: news.id);
    }
    _failureEventId = null;
    _emit(NewsArrived(news));
  }

  void _addEvent(String eventId, {required String newsId}) =>
      (_eventIds[newsId] ??= {}).add(eventId);

  void _fail(List<_Request> requests, String reason) => _emitNews(
    News(
      id: 'failed-${requests.first.id}',
      kind: NewsKind.failure,
      text: reason,
      request: _wordsOf(requests),
    ),
  );

  void _noteDropped(_Request request) => _emit(
    ProgressNoted(
      request.text == null
          ? 'Hermes no longer works on this.'
          : 'Hermes no longer works on "${request.text}".',
    ),
  );

  void _finish(_Request request) {
    request.isOpen = false;
    _emit(RequestFinished(request.id));
  }

  void _advanceRead() {
    if (_read.advance() case final position?) _onReadThrough(position);
  }
}

String? _wordsOf(List<_Request> requests) {
  final texts = [for (final request in requests) ?request.text];
  return texts.isEmpty ? null : texts.join('; ');
}

String _spoken(IncomingChatMessage message) {
  final names = [for (final file in message.attachments) file.name];
  final text = [
    spokenText(message.content),
    if (names.length == 1) 'There is a file in the chat: ${names.single}.',
    if (names.length > 1) 'There are files in the chat: ${names.join(', ')}.',
  ].where((part) => part.isNotEmpty).join('\n');
  return text.isEmpty ? 'The answer is in the chat.' : text;
}

final class _Request(
  final String id,

  /// Null for an answer, which says little about what the user wanted.
  final String? text,
) {
  /// Until its outcome is known. The reply to a later retry still counts as
  /// the result.
  bool isOpen = true;
}

final class _Turn({
  var String? startedBy,

  /// Whether Hermes will say when this turn ends. If not, its reply is the end.
  var bool isConfirmed = false,
}) {
  this {
    if (startedBy case final messageId?) messageIds.add(messageId);
  }

  bool isStopping = false;

  /// What the user said last in it, here or on another device.
  String? latestMessageId = startedBy;

  /// What the reply will cover.
  final Set<String> messageIds = {};
  IncomingChatMessage? reply;

  /// Hermes repeats the start of a running turn after a reconnect.
  bool isStartedBy(String? messageId) => messageId == null
      ? startedBy == null && !isConfirmed
      : messageIds.contains(messageId);
}
