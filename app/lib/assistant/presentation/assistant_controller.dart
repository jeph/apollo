import 'dart:async';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/spoken_text.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/domain/phone_control_preferences.dart';
import 'package:flutter/foundation.dart';

enum AssistantProblem {
  microphone,
  language,
  speech,
  recordingTooLong,
  screenAccess,
  unsent,
}

/// The UTF-16 range `start..end` of `text` is being spoken. `text` is the reply
/// without Markdown, so the range does not index the message's own content.
typedef SpokenReply = ({String messageId, String text, int start, int end});

/// A chat to open in Apollo, or a new one, and what to tell the user there.
typedef AssistantAppRequest = ({String? conversationId, String? notice});

typedef _Draft = ({
  String text,
  List<OutgoingAttachment> attachments,
  bool dictated,
});

typedef _Look = ({bool coversNavigationBar, OrbPlace? seat});
typedef _Frame = ({
  AssistantMood mood,
  String? title,
  AppearanceMode appearance,
  _Look look,
  BubbleLook? live,
  LiveApproval? approval,
  ScreenSharing? sharing,
});

final class _Question {
  new({
    required this.chat,
    required this.earlierIds,
    required this.readReplyAloud,
  });

  final ChatController chat;
  final Set<String> earlierIds;
  bool readReplyAloud;
  bool started = false;
}

/// A chat that was left while Hermes had yet to answer a question from here.
final class _Errand {
  new({required this.chat, required this.question, required this.delivery})
    : _wasWorking = chat.isActiveConversationWorking;

  final ChatController chat;
  final _Question? question;
  final Future<void> delivery;
  bool _wasWorking;
  bool _hasEnded = false;

  /// Whether a turn ended. Without a connection that isn't known yet.
  bool get hasEnded => _hasEnded;

  bool get needsConnection =>
      chat.isActiveConversationWorking ||
      (question != null && !chat.isConnected);

  void follow() {
    final isWorking = chat.isActiveConversationWorking;
    if (isWorking && !_wasWorking) question?.started = true;
    if (!isWorking && _wasWorking && chat.isConnected) {
      _hasEnded = true;
    }
    _wasWorking = isWorking;
  }

  void end() => _hasEnded = true;

  void dispose() => unawaited(delivery.whenComplete(chat.dispose));
}

/// Speakers still play the end of a reply after it was stopped, and Bluetooth
/// ones for longest. The microphone would take that for the user.
const _replyFadesWithin = Duration(milliseconds: 300);

final _queueCommand = RegExp(r'^\s*/queue\s');

final class AssistantController extends ChangeNotifier {
  new({
    required this._createChat,
    required this._platform,
    required this._input,
    required this._output,
    required this._recorder,
    required this._preferences,
    required this._isPaired,
    required this.shelf,
    required this._appearance,
    required PhoneControlPlatform phoneControl,
    required PhoneControlPreferencesRepository phoneControlPreferences,
    this._live,
  }) {
    _chat = _createChat()..addListener(_scheduleUpdate);
    _phone = PhoneBridge(
      requests: _chat.phoneRequests,
      control: phoneControl,
      preferences: phoneControlPreferences,
      capture: _platform.capture,
      currentTask: () => _phoneTask,
      screenAccess: () =>
          (isWanted: _mayShowScreen, isAllowed: _hasScreenAccess),
      loadScreenAccess: _loadPreferences,
      onChanged: _changed,
    );
    _deletions = _chat.deletedConversations.listen(_unshelve);
    _live?.addListener(_changed);
    _appearance.addListener(_render);
  }

  final ChatController Function() _createChat;
  final AssistantPlatform _platform;
  final SpeechInput _input;
  final SpeechOutput _output;
  final VoiceRecorder _recorder;
  final AssistantPreferencesRepository _preferences;
  final bool Function() _isPaired;
  final ChatShelf shelf;
  final AppearanceController _appearance;

  /// Null while Live mode isn't offered.
  final AssistantLive? _live;
  final _appRequests = StreamController<AssistantAppRequest>.broadcast(
    sync: true,
  );

  StreamSubscription<AssistantEvent>? _events;
  late final PhoneBridge _phone;
  late final StreamSubscription<String> _deletions;
  late ChatController _chat;
  String? _lastId;
  Future<void> _delivery = Future.value();

  /// What was not sent yet in the chats that are not open, by their id. The one
  /// of the new chat has none.
  Map<Object?, _Draft> _drafts = {};
  bool _updateScheduled = false;
  bool _isDisposed = false;

  bool _isOpen = false;
  bool _isOpeningLive = false;
  bool _asksInApp = false;
  int _openings = 0;
  int _asked = 0;
  AssistantPlace _place = AssistantPlace.chat;
  AssistantProblem? _problem;
  bool _sendWhenQuiet = defaultAssistantPreferences.sendWhenQuiet;
  bool _readAloud = defaultAssistantPreferences.readAloud;
  String? _replyVoice = defaultAssistantPreferences.voice;
  bool _mayShowScreen = false;
  bool _hasScreenAccess = false;
  bool _mayOfferScreenAccess = false;
  _Look? _look;
  _Frame? _rendered;

  /// Listening, speaking or, when neither, null.
  AssistantMood? _voice;
  int _voiceAttempt = 0;
  final _soundLevel = ValueNotifier<double?>(null);
  StreamSubscription<Object>? _speech;
  VoiceRecording? _recording;
  Timer? _recordingLimit;
  SpokenReply? _spokenReply;

  /// The draft that dictated words are added to.
  String _typed = '';
  String _heard = '';
  bool _dictated = false;

  /// Whether the words are sent once they are all heard. Null while listening
  /// may go on until the user is quiet.
  bool? _sendsWords;

  final _questions = <_Question>[];
  final _errands = <_Errand>[];

  /// What was asked here, in that order and in any chat.
  final _askedMessageIds = <String>{};

  /// Those of them that were said in a Live call.
  final _spokenMessageIds = <String>{};
  bool _wasWorking = false;
  bool _isStopping = false;
  ValueListenable<List<ActivityStep>>? _liveSteps;

  /// The chat that a tap on the bubble brings back while none has news. Null
  /// when that is a question Hermes doesn't have yet.
  String? get lastConversationId {
    if (_edgeChat.activeConversationId case final id? when shelf.contains(id)) {
      return id;
    }
    final page = _chat.page;
    return _question != null ||
            page.draft.isNotEmpty ||
            page.draftAttachments.isNotEmpty
        ? null
        : _lastId ?? _newestId;
  }

  /// The newest chat of the row, or of all until one was used here.
  String? get _newestId => _chat.conversations
      .where((chat) => !shelf.wasUsed || shelf.contains(chat.id))
      .firstOrNull
      ?.id;

  /// Replaced for every new chat. The old one is disposed.
  ChatController get chat => _chat;

  /// The assistant gesture was used in Apollo, which should start a new chat.
  /// Or a Live call ended there, which should show its chat.
  Stream<AssistantAppRequest> get appRequests => _appRequests.stream;

  bool get isOpen => _isOpen;

  bool get isPaired => _isPaired();

  /// Whether Live takes the place of dictation.
  bool get offersLive => _live?.isSupported ?? false;

  /// Whether a Live call can share the screen.
  bool get offersScreenSharing =>
      offersLive && (_live?.canShareScreen ?? false);

  /// The Live call that is about to start is for sharing the screen.
  bool get wantsLiveScreen => _live?.wantsScreen ?? false;

  bool get isLive => _live?.isOn ?? false;

  /// The card was opened to talk rather than to type.
  bool get opensInLive =>
      _isOpeningLive || isLive || (_live?.isPreparing ?? false);

  /// Apollo has to show [liveNotice] or the introduction, as no card is open.
  bool get asksInApp => _asksInApp && (isIntroducingLive || liveNotice != null);

  bool get isLiveStarting => _live?.isStarting ?? false;

  /// The chat of the Live call.
  String? get liveConversationId => _live?.conversationId;

  /// Why the last Live call ended.
  LiveNotice? get liveNotice => _live?.notice;

  /// The card explains Live before the first call.
  bool get isIntroducingLive => _live?.isIntroducing ?? false;

  /// Whether a Live call would fail as things are. [startLive] then says why.
  bool get isLiveBlocked => _live?.isBlocked ?? false;

  /// Counts the openings, so that each one starts with a fresh sheet.
  int get openings => _openings;

  /// Counts the questions, however they were asked.
  int get asked => _asked;

  bool get isNewChat =>
      _chat.activeConversationId == null && _chat.activeInboxCard == null;

  /// What the sheet's card shows.
  AssistantPlace get place => _place;

  bool get isRecording => _recording != null;

  /// The user is talking into the text field, or is about to.
  bool get isDictating =>
      _voice == AssistantMood.listening && !isRecording && !isFinishing;

  /// The user is done talking, but the last words are not heard yet.
  bool get isFinishing => _sendsWords != null;

  /// How loud the microphone finds it, from 0 to 1. Null while it is off, also
  /// when it has yet to turn on.
  ValueListenable<double?> get soundLevel => _soundLevel;

  AssistantProblem? get problem => _problem;

  /// The chat Hermes may look at the screen for, which doesn't have to be the
  /// open one. That lasts only as long as Hermes works on a question that was
  /// asked here.
  String? get screenConversationId => _phone.offer?.conversationId;

  /// Whether Hermes may also operate the phone for that chat.
  bool get canControlPhone => _phone.offer?.canControlPhone ?? false;

  /// Hermes still waits for a look or an action.
  bool get isScreenInUse => _phone.isAnswering;

  SpokenReply? get spokenReply => _spokenReply;

  AssistantMood get mood {
    if (_voice case final voice?) return voice;
    final chat = _edgeChat;
    final isWorking = chat != _chat || _isWorking;
    return isWorking && chat.activePrompt == null
        ? AssistantMood.working
        : AssistantMood.resting;
  }

  /// The chat that the bubble on the edge of the screen stands for.
  ChatController get _edgeChat =>
      _isOpen || _isWorking ? _chat : _answeringChat ?? _chat;

  /// Whether the sheet moved on to a new chat that nothing was asked in yet.
  bool get _hasUnusedChat =>
      _chat.activeConversationId == null && _question == null;

  bool get needsConnection {
    final question = _question;
    if (isLive || _chat.isActiveConversationWorking) return true;
    if (_chat.activeTimeline.any(_isQueued)) return true;
    if (_errands.any(
      (errand) => errand.needsConnection || _awaits(errand.question),
    )) {
      return true;
    }
    return question != null &&
        !_hasFailed(question) &&
        (!question.started || !_chat.connectionSnapshot.isConnected);
  }

  _Question? get _question => _questions.lastOrNull;

  bool get _awaitsTurn => _awaits(_question);

  bool _awaits(_Question? question) {
    if (question == null || question.started) return false;
    final (:failed, :reply) = _answerTo(question);
    return !failed && reply == null;
  }

  bool get _isWorking => !_isStopping && _worksIn(_chat, _question);

  bool _worksIn(ChatController chat, _Question? question) =>
      chat.isActiveConversationWorking ||
      (_awaits(question) && !chat.connectionSnapshot.isUnreachable);

  /// Where Hermes works on the latest question that was asked here and not on
  /// another device.
  ChatController? get _answeringChat {
    final chats = {
      for (final errand in _errands)
        if (_worksIn(errand.chat, errand.question))
          _currentQuestionId(errand.chat): errand.chat,
      if (_isWorking) _currentQuestionId(_chat): _chat,
    };
    for (final id in _askedMessageIds.toList().reversed) {
      if (chats[id] case final chat?) return chat;
    }
    return null;
  }

  PhoneTask? get _phoneTask {
    final typed = _typedTask;
    return _live == null ? typed : _live.phoneTaskBesides(typed);
  }

  PhoneTask? get _typedTask {
    final chat = _answeringChat;
    if (chat == null) return null;
    final id = _currentQuestionId(chat);
    final conversationId = chat.activeConversationId;
    return id == null || conversationId == null
        ? null
        : (id: id, conversationId: conversationId);
  }

  bool _isAnswering(ChatController chat) =>
      chat.isActiveConversationWorking &&
      _askedMessageIds.contains(_currentQuestionId(chat));

  /// The question Hermes works on, or is about to.
  String? _currentQuestionId(ChatController chat) {
    if (!chat.isActiveConversationWorking) {
      return chat.activeTimeline.reversed.map(_questionId).nonNulls.firstOrNull;
    }
    final id = chat.activeTurnMessageId;
    final recorded = chat.activeTimeline.reversed
        .whereType<PersistedMessageEntry>()
        .map(_questionId)
        .nonNulls;
    // Another device and a Live call can add to a turn. A new question starts
    // its turn just before the chat shows it as recorded.
    final latest = recorded.firstOrNull;
    final wasAdded =
        !_askedMessageIds.contains(latest) ||
        _spokenMessageIds.contains(latest);
    return recorded.contains(id) && wasAdded ? latest : id;
  }

  String? get _title {
    final chat = _edgeChat;
    if (chat != _chat || !_hasUnusedChat) {
      return resolveConversationDisplayTitle(chat.activeConversation);
    }
    final last = _chat.conversations.where((chat) => chat.id == _lastId);
    return last.isEmpty ? null : resolveConversationDisplayTitle(last.first);
  }

  Future<void> initialize() async {
    _events = _platform.events.listen(_receive);
    try {
      await _platform.state();
    } on AssistantFailure {
      return;
    }
  }

  void layout({required bool coversNavigationBar, required OrbPlace? seat}) {
    _look = (coversNavigationBar: coversNavigationBar, seat: seat);
    _render();
  }

  Future<AssistantEntrance?> enter() async {
    try {
      return await _platform.enter();
    } on AssistantFailure {
      return null;
    }
  }

  Future<void> takeOver() => _request(_platform.takeOver);

  /// Adds what the user says to the draft.
  Future<void> talk() async {
    if (isLive) return;
    _live?.dismissNotice();
    final interruptsReply = _voice == AssistantMood.speaking;
    _silence();
    _problem = null;
    _startDictation();
    final attempt = _voiceAttempt;
    _changed();
    final recognition = await _recognition();
    if (interruptsReply) await Future<void>.delayed(_replyFadesWithin);
    if (attempt != _voiceAttempt) return;
    if (recognition != SpeechRecognition.ready) {
      await _record(attempt);
      return;
    }
    _speech = _input.listen().listen(_onListenEvent, onDone: _rest);
  }

  /// Starts a Live call in the open chat, or in a new one. False when none
  /// starts: the open card then says why, or first explains Live and asks for
  /// the microphone. After [AssistantRequestedInApp], Apollo does so. A voice
  /// message has to be sent or discarded first.
  Future<bool> startLive({
    bool allowsBubble = false,
    bool sharesScreen = false,
  }) async {
    _isOpeningLive = true;
    try {
      final starts = await _startLive(
        allowsBubble: allowsBubble,
        sharesScreen: sharesScreen,
      );
      if (starts) _asksInApp = false;
      return starts;
    } finally {
      _isOpeningLive = false;
      _changed();
    }
  }

  Future<bool> _startLive({
    required bool allowsBubble,
    required bool sharesScreen,
  }) async {
    final live = _live;
    if (live == null || isLive || isRecording || !_isPaired()) return false;
    final interruptsReply = _voice == AssistantMood.speaking;
    _problem = null;
    _leaveVoice();
    if (interruptsReply) await Future<void>.delayed(_replyFadesWithin);
    return await live.start(
      conversationId: () =>
          _place == AssistantPlace.chat ? _chat.activeConversationId : null,
      phoneAccess: () => (
        canShowScreen: _mayShowScreen,
        canControlPhone: _phone.canControlPhone,
      ),
      onRequestSent: _followLiveRequest,
      onStopAsked: _followLiveStop,
      allowsBubble: allowsBubble,
      sharesScreen: sharesScreen,
    );
  }

  Future<void> acceptLiveIntroduction() async {
    await _live?.acceptIntroduction();
    await retryLive();
  }

  /// Starts what the last tap was about.
  Future<bool> retryLive() => startLive(sharesScreen: wantsLiveScreen);

  void declineLiveIntroduction() => _live?.declineIntroduction();

  /// Closes what [asksInApp] is about.
  void dismissLiveQuestion() {
    if (!_asksInApp) return;
    _asksInApp = false;
    _live?.dismissNotice();
    declineLiveIntroduction();
  }

  Future<void> remedyLive(LiveRemedy remedy) async {
    switch (remedy) {
      case LiveRemedy.retry || LiveRemedy.allowMicrophone:
        await retryLive();
      case LiveRemedy.allowBubble:
        await startLive(allowsBubble: true, sharesScreen: wantsLiveScreen);
      case LiveRemedy.openSettings:
        await _request(_platform.openAppSettings);
    }
  }

  void hangUpLive() => _live?.hangUp();

  /// Hermes may go on with it after the call, as if it had been typed here.
  void _followLiveRequest(String conversationId, String messageId) {
    if (!_isOpen) openConversation(conversationId);
    _askedMessageIds.add(messageId);
    _spokenMessageIds.add(messageId);
    _changed();
  }

  /// Takes the phone back at once, also for what was typed in that chat.
  void _followLiveStop(String conversationId, Set<String> messageIds) {
    final chats = [_chat, for (final errand in _errands) errand.chat];
    _askedMessageIds.removeAll({
      ...messageIds,
      for (final chat in chats)
        if (chat.activeConversationId == conversationId) ...[
          _currentQuestionId(chat),
          ...chat.activeTimeline.map(_questionId),
        ],
    });
    _changed();
  }

  /// Stops listening. The words wait in the draft, but a recording is sent.
  Future<void> finishTalking() async {
    if (_recording case final recording?) {
      _recording = null;
      await _sendSpoken(
        () => _send(_ask(aloud: true), '', const [], recording: recording),
      );
    } else {
      await _finishListening(send: false);
    }
  }

  /// Stops listening and sends the draft with everything that was said.
  Future<void> sendWords() => _finishListening(send: true);

  void cancelRecording() => _rest();

  /// Reports what the user made of the draft by hand.
  void edited(String text) {
    if (text.isEmpty) _dictated = false;
    if (_voice == AssistantMood.listening) _rest();
  }

  Future<bool> submit(
    String text, {
    List<OutgoingAttachment> attachments = const [],
  }) {
    final aloud = _dictated;
    _dictated = false;
    return _send(_ask(aloud: aloud), text, attachments);
  }

  /// Takes a queued message back into the draft of its chat.
  Future<List<OutgoingAttachment>?> takeQueuedMessage(
    PendingChatMessage message,
  ) async {
    final chat = _chat;
    final drafts = _drafts;
    final files = await chat.takeQueuedMessage(message);
    if (files != null && chat != _chat) {
      _putBack(drafts, chat, message.text, files, dictated: false);
    }
    return files;
  }

  /// Ends talking, so that the draft can move elsewhere. Completes once nothing
  /// is on its way out of it anymore.
  Future<void> settle() {
    _leaveVoice();
    _changed();
    return _delivery;
  }

  Future<void> stopWork() => _stop();

  Future<void> close() => _request(_platform.close);

  Future<void> openApp() => _request(_platform.openApp);

  Future<bool> openLink(Uri uri) async {
    try {
      return await _platform.openLink(uri);
    } on AssistantFailure {
      return false;
    }
  }

  /// Drops everything that belongs to the gateway Apollo was paired with.
  void unpair() {
    _live?.hangUp();
    _silence();
    _drafts = {};
    _chat.page.fillDraft('', attachments: const []);
    _forgetChat();
    shelf.clear();
    if (_isOpen) unawaited(openApp());
  }

  void startNewChat() {
    _showChat(_createChat());
    _changed();
  }

  void openConversation(String id, {int? messageId}) {
    if (_chat.activeConversationId == id && messageId == null) {
      _shelve(_chat);
      showPlace(AssistantPlace.chat);
      return;
    }
    _showChat(_createChat()..openConversation(id, messageId: messageId));
    _changed();
  }

  /// Takes a chat out of the row, which leaves the chat itself as it is.
  void closeChat(String id) {
    _unshelve(id);
    if (_place == AssistantPlace.chat && _chat.activeConversationId == id) {
      startNewChat();
    } else {
      _changed();
    }
  }

  void openInboxCard(InboxCard card) {
    if (card.conversationId case final id?) return openConversation(id);
    _showChat(_createChat()..openInboxCard(card));
    _changed();
  }

  void showPlace(AssistantPlace place) {
    if (_place == place) return;
    _leaveVoice();
    _place = place;
    _update();
  }

  /// A picture the user wants to attach, whatever Hermes itself may see.
  Future<Uint8List> takeScreenshot() async {
    try {
      await _readScreenAccess(_platform.requestScreenAccess);
      return (await _platform.capture()).image;
    } on ScreenCaptureFailure catch (reason) {
      throw AttachmentSelectionException(switch (reason) {
        ScreenCaptureFailure.denied =>
          'Allow Apollo to see your screen to take a screenshot.',
        ScreenCaptureFailure.blocked => 'This app doesn’t allow screenshots.',
        ScreenCaptureFailure.closed ||
        ScreenCaptureFailure.failed => 'Couldn’t take a screenshot. Try again.',
      });
    }
  }

  Future<void> checkScreenAccess() async {
    if (!_isOpen) return;
    await _readScreenAccess(_platform.state);
    _changed();
  }

  Future<void> resolveProblem() async {
    if (_problem == AssistantProblem.screenAccess) {
      await _readScreenAccess(_platform.requestScreenAccess);
      _changed();
      return;
    }
    if (_problem == AssistantProblem.unsent) return await _sendDraft();
    final attempt = _voiceAttempt;
    try {
      final resolved = switch (_problem) {
        null ||
        AssistantProblem.screenAccess ||
        AssistantProblem.unsent => false,
        AssistantProblem.microphone =>
          await _platform.requestMicrophone() == MicrophonePermission.granted,
        AssistantProblem.language =>
          (await _input.downloadLanguage()).recognition ==
              SpeechRecognition.ready,
        AssistantProblem.speech || AssistantProblem.recordingTooLong => true,
      };
      if (!resolved || attempt != _voiceAttempt) return;
    } on AssistantFailure {
      return;
    } on SpeechFailure {
      return;
    }
    await talk();
  }

  void _receive(AssistantEvent event) {
    final opensLiveChat = _live?.opensChat ?? false;
    _live?.receive(event);
    switch (event) {
      case AssistantOpened(:final resume, :final conversationId):
        _open(
          resume: resume,
          conversationId: opensLiveChat ? null : conversationId,
        );
      case AssistantClosed():
        _isOpen = false;
        _problem = null;
        _leaveVoice();
        _changed();
      case AssistantDismissed():
        _forgetChat();
      case AssistantRequestedInApp() when opensLiveChat:
        _appRequests.add((
          conversationId: _chat.activeConversationId,
          notice: _live?.takeNotice()?.text,
        ));
      case AssistantRequestedInApp():
        unawaited(_startInApp());
      case BubbleTouched() || ApprovalAnswered():
        break;
    }
  }

  /// If no call starts, a new chat opens there, with the reason above it.
  Future<void> _startInApp() async {
    if (asksInApp) return;
    if (_startsWithGesture && !isLive) {
      unawaited(_prepareScreenAccess());
      startNewChat();
      if (await startLive()) return;
      _asksInApp = true;
    }
    if (_isDisposed) return;
    _appRequests.add((conversationId: null, notice: null));
    _changed();
  }

  bool get _startsWithGesture => _live?.startsWithGesture ?? false;

  void _forgetChat() {
    _showChat(_createChat());
    for (final errand in _errands) {
      errand.dispose();
    }
    _errands.clear();
    _askedMessageIds.clear();
    _spokenMessageIds.clear();
    _lastId = null;
    _changed();
  }

  void _open({required bool resume, required String? conversationId}) {
    if (!_isPaired()) {
      unawaited(openApp());
      return;
    }
    if (!_isOpen) {
      _openings++;
    }
    _isOpen = true;
    _asksInApp = false;
    _rendered = null;
    _mayOfferScreenAccess = false;
    unawaited(_prepareScreenAccess());
    if (!resume) {
      _isOpeningLive = _startsWithGesture;
      startNewChat();
      if (_isOpeningLive) unawaited(startLive());
      return;
    }
    if (conversationId == inboxConversationId) {
      _place = AssistantPlace.inbox;
      _update();
      return;
    }
    _place = AssistantPlace.chat;
    if (conversationId != null &&
        conversationId != _chat.activeConversationId) {
      _showChat(_createChat()..openConversation(conversationId));
    } else if (conversationId == null && _wasClosed(_chat)) {
      _showChat(_createChat());
    } else {
      _shelve(_chat);
    }
    _chat.setAtBottom(_chat.page, atBottom: true);
    _update();
  }

  Future<void> _request(Future<void> Function() action) async {
    try {
      await action();
    } on AssistantFailure {
      return;
    }
  }

  Future<void> _prepareScreenAccess() async {
    await _loadPreferences();
    await _phone.refresh();
    _mayOfferScreenAccess = true;
    _update();
  }

  Future<void> _loadPreferences() async {
    final preferences = await _preferences.load();
    _sendWhenQuiet = preferences.sendWhenQuiet;
    _readAloud = preferences.readAloud;
    _replyVoice = preferences.voice;
    await _readScreenAccess(_platform.state);
    _mayShowScreen = preferences.screenAccess;
  }

  Future<void> _readScreenAccess(
    Future<AssistantState> Function() request,
  ) async {
    try {
      _hasScreenAccess = (await request()).screenAccess;
    } on AssistantFailure {
      _hasScreenAccess = false;
    }
    if (_hasScreenAccess && _problem == AssistantProblem.screenAccess) {
      _problem = null;
    }
  }

  void _offerScreenAccess() {
    if (!_mayShowScreen ||
        _hasScreenAccess ||
        !_mayOfferScreenAccess ||
        _problem != null ||
        !_isAnswering(_chat)) {
      return;
    }
    final steps = _chat.activeLiveActivitySteps?.value ?? const [];
    final wasRefused = steps.any(
      (step) => resolveScreenLook(step)?.status == ActivityStepStatus.failed,
    );
    if (!wasRefused) return;
    _mayOfferScreenAccess = false;
    _problem = AssistantProblem.screenAccess;
  }

  void _showChat(ChatController next) {
    _leaveVoice();
    _storeDraft();
    _place = AssistantPlace.chat;
    _problem = null;
    final previous = _chat..removeListener(_scheduleUpdate);
    final errand = _Errand(
      chat: previous,
      question: _question,
      delivery: _delivery,
    );
    if (!_isStopping && _isPending(errand)) {
      _errands.add(errand);
      previous.addListener(_scheduleUpdate);
    } else {
      errand.dispose();
    }
    _questions.clear();
    _isStopping = false;
    if (!_wasClosed(_chat)) _lastId = _chat.activeConversationId ?? _lastId;
    _wasWorking = next.isActiveConversationWorking;
    _delivery = Future.value();
    _chat = next..addListener(_scheduleUpdate);
    _shelve(next);
    _restoreDraft();
  }

  void _shelve(ChatController chat) {
    if (chat.activeConversationId case final id?) shelf.add(id);
  }

  void _unshelve(String id) {
    shelf.remove(id);
    if (_lastId == id) _lastId = _newestId;
  }

  /// Whether the user took this chat out of the row, perhaps while a list was
  /// shown in its place.
  bool _wasClosed(ChatController chat) {
    final id = chat.activeConversationId;
    return id != null && !shelf.contains(id);
  }

  Object? _draftKey(ChatController chat) =>
      chat.activeConversationId ?? chat.page.reply?.cardId;

  void _storeDraft() {
    final page = _chat.page;
    if (page.draft.isEmpty && page.draftAttachments.isEmpty) return;
    _drafts[_draftKey(_chat)] = (
      text: page.draft,
      attachments: page.draftAttachments,
      dictated: _dictated,
    );
  }

  void _restoreDraft() {
    final draft = _drafts.remove(_draftKey(_chat));
    _dictated = draft?.dictated ?? false;
    if (draft == null) return;
    _chat.page.fillDraft(draft.text, attachments: draft.attachments);
  }

  /// Returns a message to the draft of the [chat] it was meant for.
  void _putBack(
    Map<Object?, _Draft> drafts,
    ChatController chat,
    String text,
    List<OutgoingAttachment> attachments, {
    required bool dictated,
  }) {
    final key = _draftKey(chat);
    if (drafts == _drafts && key == _draftKey(_chat)) {
      _addToDraft(text, attachments);
      return;
    }
    final draft = drafts[key];
    drafts[key] = (
      text: _joinLines(draft?.text ?? '', text),
      attachments: [...?draft?.attachments, ...attachments],
      dictated: dictated || (draft?.dictated ?? false),
    );
  }

  void _addToDraft(String text, List<OutgoingAttachment> attachments) {
    final page = _chat.page;
    final listening = _voice == AssistantMood.listening;
    if (listening) _typed = _joinLines(_typed, text);
    page.fillDraft(
      listening ? _withWords : _joinLines(page.draft, text),
      attachments: [...page.draftAttachments, ...attachments],
    );
  }

  /// Stops talking when the user moves on. Words that were already on their way
  /// still go out, as far as they are heard.
  void _leaveVoice() {
    if (_sendsWords ?? false) {
      unawaited(_sendDraft());
    } else {
      _silence();
    }
  }

  void _silence() {
    _voiceAttempt++;
    _voice = null;
    _sendsWords = null;
    unawaited(_speech?.cancel());
    _speech = null;
    _soundLevel.value = null;
    unawaited(_recording?.cancel());
    _recording = null;
    _recordingLimit?.cancel();
    _spokenReply = null;
  }

  void _rest() {
    _silence();
    _changed();
  }

  void _fail(AssistantProblem problem) {
    _problem = problem;
    _rest();
  }

  Future<SpeechRecognition> _recognition() async {
    try {
      return (await _input.status()).recognition;
    } on SpeechFailure {
      return SpeechRecognition.unsupported;
    }
  }

  void _onListenEvent(ListenEvent event) {
    switch (event) {
      case SoundLevel(:final value):
        _soundLevel.value = value;
      case HeardPartial(:final text):
        _dictate(text);
        _changed();
      case Heard(:final text):
        _dictate(text);
        if (_sendsWords ?? _sendWhenQuiet) {
          unawaited(_sendDraft());
        } else {
          _rest();
        }
      case ListenFailed() when _sendsWords ?? false:
        unawaited(_sendDraft());
      case ListenFailed(reason: ListenFailure.silence):
        // Also how a spoken "stop" ends, which was a command and not a message.
        _chat.page.fillDraft(_typed);
        if (_typed.isEmpty) _dictated = false;
        _rest();
      case ListenFailed(reason: ListenFailure.permission):
        _fail(AssistantProblem.microphone);
      case ListenFailed(reason: ListenFailure.language):
        _fail(AssistantProblem.language);
      case ListenFailed(
        reason: ListenFailure.unavailable || ListenFailure.failed,
      ):
        _fail(AssistantProblem.speech);
    }
  }

  Future<void> _finishListening({required bool send}) async {
    _sendsWords = send;
    if (_speech != null) {
      _changed();
      await _input.finish();
    } else if (send) {
      await _sendDraft();
    } else {
      _rest();
    }
  }

  void _startDictation() {
    _voice = AssistantMood.listening;
    _typed = _chat.page.draft;
    _heard = '';
  }

  void _dictate(String words) {
    _dictated = true;
    _heard = words;
    _chat.page.fillDraft(_withWords);
  }

  String get _withWords {
    if (_typed.isEmpty || _heard.isEmpty) return '$_typed$_heard';
    final gap = _typed.trimRight() == _typed ? ' ' : '';
    return '$_typed$gap$_heard';
  }

  Future<void> _sendDraft() {
    final page = _chat.page;
    final text = page.draft;
    final files = page.draftAttachments;
    page.fillDraft('', attachments: const []);
    return _sendSpoken(() => submit(text, attachments: files));
  }

  /// Sends without the text field, which reports its own errors.
  Future<void> _sendSpoken(Future<bool> Function() send) async {
    final chat = _chat;
    try {
      await send();
    } on Exception {
      if (chat != _chat || _voice != null) return;
      _problem = AssistantProblem.unsent;
      _changed();
    }
  }

  Future<void> _record(int attempt) async {
    try {
      var result = await _recorder.start();
      final justAllowed =
          result.recording == null && result.access == MicrophoneAccess.enabled;
      if (justAllowed && attempt == _voiceAttempt) {
        result = await _recorder.start();
      }
      final recording = result.recording;
      if (attempt != _voiceAttempt) {
        await recording?.cancel();
        return;
      }
      if (recording == null) {
        _fail(
          result.access == MicrophoneAccess.usedByLive
              ? AssistantProblem.speech
              : AssistantProblem.microphone,
        );
        return;
      }
      _recording = recording;
      _recordingLimit = Timer(
        maxVoiceMessageDuration,
        () => _fail(AssistantProblem.recordingTooLong),
      );
      _changed();
    } on Exception {
      if (attempt == _voiceAttempt) _fail(AssistantProblem.speech);
    }
  }

  Future<OutgoingAttachment?> _save(VoiceRecording recording) async {
    try {
      return await recording.finish();
    } on Exception {
      return null;
    }
  }

  _Question _ask({required bool aloud}) {
    _silence();
    _live?.dismissNotice();
    _problem = null;
    _isStopping = false;
    final question = _Question(
      chat: _chat,
      earlierIds: _chat.activeTimeline.map(_questionId).nonNulls.toSet(),
      readReplyAloud: aloud,
    );
    _questions.add(question);
    _asked++;
    return question;
  }

  Future<bool> _send(
    _Question question,
    String text,
    List<OutgoingAttachment> attachments, {
    VoiceRecording? recording,
  }) async {
    question.started = isSlashCommandText(text);
    _changed();
    final files = [...attachments];
    final saving = recording == null ? null : _save(recording);
    final delivery = _delivery.then((_) async {
      if (saving != null) {
        final clip = await saving;
        if (clip == null) return false;
        files.add(clip);
      }
      return await _deliver(question, text, files);
    });
    _delivery = delivery.then((_) {}, onError: (_) {});
    final drafts = _drafts;
    var sent = false;
    try {
      return sent = await delivery;
    } finally {
      if (sent) {
        _forgetQuestionsBefore(question);
      } else {
        _putBack(
          drafts,
          question.chat,
          text,
          files,
          dictated: question.readReplyAloud,
        );
        for (final errand in _errands) {
          if (errand.question == question) errand.end();
        }
        question.started = true;
        final isLatest = _question == question;
        _questions.remove(question);
        if (isLatest && _voice == null) {
          final wasLost = recording != null && files.isEmpty;
          if (wasLost) _problem = AssistantProblem.speech;
          if (text.isNotEmpty) _dictated = question.readReplyAloud;
        }
      }
      _update();
    }
  }

  void _forgetQuestionsBefore(_Question question) {
    final index = _questions.indexOf(question);
    if (index > 0) _questions.removeRange(0, index);
  }

  Future<bool> _deliver(
    _Question question,
    String text,
    List<OutgoingAttachment> attachments,
  ) async {
    final chat = question.chat;
    final isCommand = isSlashCommandText(text);
    if (chat.activePrompt case final prompt? when !isCommand) {
      final canAnswer =
          attachments.isEmpty && (prompt.question?.acceptsText ?? false);
      if (!canAnswer ||
          !await chat.respondToPrompt(
            prompt.promptId,
            ChatFreeTextResponse(text),
          )) {
        return false;
      }
      question
        ..earlierIds.clear()
        ..started = true
        ..readReplyAloud = _questions.any((asked) => asked.readReplyAloud);
      return true;
    }
    // Hermes handles most commands inside the turn it is working on, which may
    // have been asked for on another device.
    final joinsOtherTurn =
        isCommand &&
        chat.isActiveConversationWorking &&
        !_isAnswering(chat) &&
        !_queueCommand.hasMatch(text);
    if (chat.isActiveConversationWorking && !isCommand) {
      _askedMessageIds.remove(_currentQuestionId(chat));
      _changed();
      await _stopTurn(chat);
    }
    final isNew = chat.activeConversationId == null;
    final id = await chat.enqueueMessage(
      text,
      attachments: attachments,
      // Even if Android blocks it: a failed look is what offers to fix that.
      canShowScreen: _mayShowScreen,
      canControlPhone: _phone.canControlPhone,
    );
    if (id == null) return false;
    final isDismissed =
        chat != _chat && !_errands.any((errand) => errand.chat == chat);
    if (!isDismissed) {
      if (isNew) _shelve(chat);
      if (!joinsOtherTurn) _askedMessageIds.add(id);
    }
    return true;
  }

  Future<void> _stop() async {
    _isStopping = true;
    _askedMessageIds.remove(_currentQuestionId(_chat));
    for (final question in _questions) {
      question.readReplyAloud = false;
    }
    _changed();
    if (_chat.isActiveConversationWorking) await _stopRunningTurn();
  }

  Future<void> _stopRunningTurn() async {
    final chat = _chat;
    final stopped = await _stopTurn(chat);
    if (stopped || chat != _chat || _awaitsTurn) return;
    _isStopping = false;
    _changed();
  }

  Future<bool> _stopTurn(ChatController chat) async {
    final running = _questions
        .where((question) => question.chat == chat && question.started)
        .lastOrNull;
    final stopped = await chat.stopActiveTurn();
    if (stopped) _questions.remove(running);
    return stopped;
  }

  void _scheduleUpdate() {
    if (_updateScheduled) return;
    _updateScheduled = true;
    scheduleMicrotask(_update);
  }

  void _update() {
    _updateScheduled = false;
    if (_isDisposed) return;
    _followTurn();
    _followErrands();
    if (_isOpen && _place == AssistantPlace.chat) {
      _chat.markVisibleConversationRead();
    }
    if (_voice == AssistantMood.speaking && _chat.activePrompt != null) {
      _silence();
    }
    _takeReply();
    _followLiveSteps();
    _offerScreenAccess();
    _changed();
  }

  void _followLiveSteps() {
    final steps = _chat.activeLiveActivitySteps;
    if (steps == _liveSteps) return;
    _liveSteps?.removeListener(_onLiveStepsChanged);
    _liveSteps = steps?..addListener(_onLiveStepsChanged);
  }

  void _onLiveStepsChanged() {
    final before = _problem;
    _offerScreenAccess();
    if (_problem != before) _changed();
  }

  void _followTurn() {
    final isWorking = _chat.isActiveConversationWorking;
    if (isWorking && !_wasWorking) {
      _questions.where((question) => !question.started).firstOrNull?.started =
          true;
      if (_isStopping) unawaited(_stopRunningTurn());
    }
    if (!isWorking && !_awaitsTurn) _isStopping = false;
    _wasWorking = isWorking;
  }

  void _followErrands() {
    _errands.removeWhere((errand) {
      errand.follow();
      if (_isPending(errand) || !_isOver(errand)) return false;
      errand.chat.removeListener(_scheduleUpdate);
      errand.dispose();
      return true;
    });
  }

  bool _isOver(_Errand errand) {
    if (errand.hasEnded) return true;
    final question = errand.question;
    if (question == null) return false;
    final (:failed, :reply) = _answerTo(question);
    return failed || reply != null;
  }

  bool _isPending(_Errand errand) =>
      _awaits(errand.question) ||
      _isAnswering(errand.chat) ||
      errand.chat.activeTimeline.any(_isQueued);

  bool _isQueued(ChatTimelineEntry entry) => switch (entry) {
    OutboxMessageEntry(:final outboxMessage) =>
      outboxMessage.status != OutboxMessageStatus.failed &&
          _askedMessageIds.contains(outboxMessage.clientMessageId),
    PersistedMessageEntry() => false,
  };

  void _takeReply() {
    final question = _question;
    if (question == null || _chat.isActiveConversationWorking) return;
    final reply = _answerTo(question).reply;
    if (reply == null) return;
    _questions.clear();
    if (!question.readReplyAloud ||
        !_isOpen ||
        _place != AssistantPlace.chat ||
        !_readAloud ||
        isLive ||
        _voice != null ||
        _chat.activePrompt != null) {
      return;
    }
    final text = spokenText(reply.content);
    if (text.isEmpty) return;
    _voice = AssistantMood.speaking;
    _spokenReply = (messageId: reply.identity, text: text, start: 0, end: 0);
    _speech = _output
        .speak(text, voice: _replyVoice)
        .listen(_onSpeakEvent, onDone: _rest);
  }

  void _onSpeakEvent(SpeakEvent event) {
    switch (event) {
      case Speaking(:final start, :final end):
        final (:messageId, :text, start: _, end: _) = _spokenReply!;
        _spokenReply = (
          messageId: messageId,
          text: text,
          start: start,
          end: end,
        );
        _changed();
      case Spoken() || SpeechFailed():
        _rest();
    }
  }

  bool _hasFailed(_Question question) => _answerTo(question).failed;

  ({bool failed, ChatMessage? reply}) _answerTo(_Question question) {
    ChatMessage? reply;
    for (final entry in question.chat.activeTimeline.reversed) {
      final id = _questionId(entry);
      final isEarlier = question.earlierIds.contains(id);
      switch (entry) {
        case OutboxMessageEntry() when isEarlier:
          continue;
        case OutboxMessageEntry(:final outboxMessage):
          return (
            failed: outboxMessage.status == OutboxMessageStatus.failed,
            reply: null,
          );
        case PersistedMessageEntry(:final message) when id == null:
          if (message.serverMessageId != null) reply ??= message;
        case PersistedMessageEntry():
          return (failed: false, reply: isEarlier ? null : reply);
      }
    }
    return (failed: false, reply: null);
  }

  void _changed() {
    if (_isDisposed) return;
    _phone.update();
    _render();
    notifyListeners();
  }

  void _render() {
    final live = _live?.look;
    // A call can start before the card was ever open, and never goes without
    // its bubble.
    if (live != null) _look ??= (coversNavigationBar: false, seat: null);
    final look = _look;
    if (look == null) return;
    final frame = (
      mood: mood,
      title: _title,
      appearance: _appearance.mode,
      look: look,
      live: live,
      approval: _live?.approval,
      sharing: _live?.sharing,
    );
    if (frame == _rendered) return;
    _rendered = frame;
    unawaited(_showFrame(frame));
  }

  Future<void> _showFrame(_Frame frame) async {
    try {
      await _platform.render(
        mood: frame.mood,
        appearance: frame.appearance,
        coversNavigationBar: frame.look.coversNavigationBar,
        title: frame.title,
        seat: frame.look.seat,
        live: frame.live,
        approval: frame.approval,
        sharing: frame.sharing,
      );
    } on AssistantFailure {
      _rendered = null;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_events?.cancel());
    _live?.removeListener(_changed);
    _appearance.removeListener(_render);
    _live?.dispose();
    _phone.dispose();
    unawaited(_deletions.cancel());
    unawaited(_appRequests.close());
    _silence();
    for (final errand in _errands) {
      errand.dispose();
    }
    _liveSteps?.removeListener(_onLiveStepsChanged);
    _chat.removeListener(_scheduleUpdate);
    unawaited(_delivery.whenComplete(_chat.dispose));
    _soundLevel.dispose();
    super.dispose();
  }
}

String _joinLines(String first, String second) =>
    [first, second].where((part) => part.isNotEmpty).join('\n');

String? _questionId(ChatTimelineEntry entry) => switch (entry) {
  OutboxMessageEntry(:final outboxMessage) => outboxMessage.clientMessageId,
  PersistedMessageEntry(:final message)
      when message.role == ChatMessageRole.user =>
    message.clientMessageId ?? entry.stableKey,
  PersistedMessageEntry() => null,
};
