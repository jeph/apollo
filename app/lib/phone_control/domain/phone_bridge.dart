import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/domain/phone_control_preferences.dart';

/// A question that was asked on this phone and that Hermes works on.
typedef PhoneTask = ({String id, String conversationId});

/// Whether the user wants Hermes to see the screen, and whether Android allows
/// pictures of it.
typedef ScreenAccess = ({bool isWanted, bool isAllowed});

/// The chat Hermes may use this phone for.
typedef PhoneOffer = ({String conversationId, bool canControlPhone});

/// Hermes gives up on a request this long after it was made.
const maxPhoneRequestTime = Duration(seconds: 150);

/// An approval and the action after it take up to two minutes. What waited
/// longer than this could still be running when Hermes gives up.
const maxPhoneQueueTime = Duration(seconds: 30);

/// For what Android answers at once, or within three seconds for a picture.
const maxPhoneReadTime = Duration(seconds: 5);

const maxPhoneReplyTime = Duration(seconds: 30);

typedef _Reply = Future<bool> Function();

final class _Request {
  new(this.event, this.task) {
    _queueTimer = Timer(maxPhoneQueueTime, _expire);
    _requestTimer = Timer(maxPhoneRequestTime, () {
      _expire();
      _overdue.complete();
    });
  }

  final ChatPhoneRequestEvent event;
  final PhoneTask? task;
  late final Timer _queueTimer;
  late final Timer _requestTimer;
  final _overdue = Completer<void>();

  /// Set once the phone was out of reach for this request, which stays that way
  /// even if the phone is within reach again.
  PhoneControlError? refusal;

  /// Whether Android was told to do it, so that it may have been done.
  bool wasPassedOn = false;

  Future<void> get overdue => _overdue.future;

  void _expire() => refusal ??= PhoneControlError.expired;

  void start() => _queueTimer.cancel();

  void finish() {
    _queueTimer.cancel();
    _requestTimer.cancel();
  }
}

/// Answers what Hermes wants from the phone, one request at a time.
final class PhoneBridge {
  new({
    required this._requests,
    required this._control,
    required this._preferences,
    required this._capture,
    required this._currentTask,
    required this._screenAccess,
    required this._loadScreenAccess,
    required this._onChanged,
  }) {
    _subscriptions = [
      _requests.phoneRequests.listen(_receive),
      _requests.connectionLosses.listen((_) => _abandon()),
      _control.changes.listen((_) => unawaited(refresh())),
      _preferences.changes.listen((_) => unawaited(refresh())),
    ];
    unawaited(refresh());
  }

  final PhoneRequests _requests;
  final PhoneControlPlatform _control;
  final PhoneControlPreferencesRepository _preferences;
  final Future<ScreenCapture> Function() _capture;
  final PhoneTask? Function() _currentTask;
  final ScreenAccess Function() _screenAccess;
  final Future<void> Function() _loadScreenAccess;
  final void Function() _onChanged;

  late final List<StreamSubscription<void>> _subscriptions;
  final _unanswered = <_Request>[];
  Future<void> _answers = Future.value();
  int _loads = 0;
  int _newestLoad = 0;
  bool _isControlOn = false;
  bool _confirmSensitive = defaultPhoneControlPreferences.confirmSensitive;
  bool _couldControl = false;
  PhoneTask? _controlledTask;
  PhoneOffer? _offer;

  /// Outlasts the question while requests are unanswered, because Hermes only
  /// learns how they ended if the answers go out before the offer is withdrawn.
  PhoneOffer? get offer => _offer;

  bool get isAnswering => _unanswered.isNotEmpty;

  bool get canControlPhone => _isControlOn && _screenAccess().isWanted;

  Future<void> refresh() async {
    await _loadControl();
    _onChanged();
  }

  /// Call this whenever the current task or the screen access may have changed.
  void update() {
    final canControl = canControlPhone;
    for (final request in _unanswered) {
      if (!_isCurrent(request)) {
        request.refusal ??= PhoneControlError.closed;
      } else if (_couldControl && !canControl) {
        request.refusal ??= PhoneControlError.off;
      }
    }
    _couldControl = canControl;
    if (!canControl || _controlledTask != _currentTask()) _endControl();
    if (_offer == null || _unanswered.isEmpty) _offer = _currentOffer;
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _abandon();
    for (final request in _unanswered) {
      request.finish();
    }
  }

  PhoneOffer? get _currentOffer {
    final task = _currentTask();
    final (:isWanted, :isAllowed) = _screenAccess();
    final canControl = canControlPhone;
    if (task == null || !isWanted || !(isAllowed || canControl)) return null;
    return (conversationId: task.conversationId, canControlPhone: canControl);
  }

  void _receive(ChatPhoneRequestEvent event) {
    final request = _Request(event, _currentTask());
    _unanswered.add(request);
    _answers = _answers
        .then((_) => _answer(request))
        .onError(Zone.current.handleUncaughtError);
    _onChanged();
  }

  void _abandon() {
    for (final request in _unanswered) {
      request.refusal ??= PhoneControlError.closed;
    }
    _endControl();
  }

  void _endControl() {
    if (_controlledTask == null) return;
    _controlledTask = null;
    unawaited(_endSession());
  }

  Future<void> _endSession() async {
    try {
      await _control.end();
    } on PhoneControlFailure {
      return;
    }
  }

  Future<void> _load() async {
    await Future.wait([_loadScreenAccess(), _loadControl()]);
    update();
  }

  Future<void> _loadControl() async {
    final load = ++_loads;
    final (:isOn, :confirmSensitive) = await _readControl();
    if (load < _newestLoad) return;
    _newestLoad = load;
    _isControlOn = isOn;
    _confirmSensitive = confirmSensitive;
  }

  Future<({bool isOn, bool confirmSensitive})> _readControl() async {
    try {
      final (:enabled, :confirmSensitive) = await _preferences.load();
      if (!enabled) return (isOn: false, confirmSensitive: confirmSensitive);
      final state = await _control.state().timeout(maxPhoneReadTime);
      return (
        isOn: state.supported && state.enabled,
        confirmSensitive: confirmSensitive,
      );
    } on Exception {
      return (isOn: false, confirmSensitive: true);
    }
  }

  Future<void> _answer(_Request request) async {
    request.start();
    try {
      final reply = await Future.any([
        _carryOut(request),
        request.overdue.then((_) => _giveUp(request)),
      ]).whenComplete(request.finish);
      await reply().timeout(maxPhoneReplyTime);
    } on ChatException {
      return;
    } on TimeoutException {
      return;
    } finally {
      _unanswered.remove(request);
      _onChanged();
    }
  }

  Future<_Reply> _carryOut(_Request request) async {
    final id = request.event.requestId;
    try {
      switch (request.event) {
        case final ChatScreenRequestEvent event:
          final screen = await _look(request, event);
          return () => _requests.shareScreen(id, screen);
        case ChatPhoneActionEvent(:final action):
          final result = await _perform(request, action);
          return () => _requests.reportPhoneAction(id, result);
      }
    } on ScreenCaptureFailure catch (reason) {
      return () => _requests.refuseScreen(id, reason);
    } on PhoneControlFailure catch (failure) {
      return () => _requests.reportPhoneFailure(id, failure);
    } on Exception {
      return _failed(request, PhoneControlError.failed);
    }
  }

  _Reply _giveUp(_Request request) {
    _endControl();
    return _failed(request, PhoneControlError.expired);
  }

  _Reply _failed(_Request request, PhoneControlError whenNotDone) {
    final id = request.event.requestId;
    return switch (request.event) {
      ChatScreenRequestEvent() => () => _requests.refuseScreen(
        id,
        ScreenCaptureFailure.failed,
      ),
      ChatPhoneActionEvent() => () => _requests.reportPhoneFailure(
        id,
        PhoneControlFailure(
          request.wasPassedOn ? PhoneControlError.interrupted : whenNotDone,
        ),
      ),
    };
  }

  Future<SharedScreen> _look(
    _Request request,
    ChatScreenRequestEvent event,
  ) async {
    await _load();
    final task = _checkCanShow(request);
    final mayDescribe = event.elements && _refusal(request) == null;
    // Android watches for touches from the first reading on.
    if (mayDescribe) _controlledTask = task;
    // Reading the elements is quick and a picture is taken a moment after it is
    // asked for, so neither waits for the other.
    final reading = mayDescribe
        ? _describe(task)
        : Future<ScreenDescription?>.value();
    ScreenCapture? capture;
    ScreenCaptureFailure? failure;
    try {
      if (event.picture) capture = await _takePicture();
    } on ScreenCaptureFailure catch (reason) {
      failure = reason;
    }
    final read = await reading;
    _checkCanShow(request);
    final description = _refusal(request) == null ? read : null;
    if (capture == null && description == null) {
      throw failure ??
          (event.elements && !mayDescribe
              ? ScreenCaptureFailure.denied
              : ScreenCaptureFailure.failed);
    }
    return (
      image: capture?.image,
      app: capture?.app ?? description?.app,
      elements: description?.elements,
    );
  }

  Future<ScreenCapture> _takePicture() {
    if (!_screenAccess().isAllowed) throw ScreenCaptureFailure.denied;
    return _capture().timeout(
      maxPhoneReadTime,
      onTimeout: () => throw ScreenCaptureFailure.failed,
    );
  }

  Future<ScreenDescription?> _describe(PhoneTask task) async {
    try {
      return await _control
          .describe(task: task.id)
          .timeout(maxPhoneReadTime, onTimeout: () => null);
    } on PhoneControlFailure {
      return null;
    }
  }

  Future<PhoneActionResult> _perform(
    _Request request,
    PhoneAction? action,
  ) async {
    await _load();
    final task = request.task;
    final refusal = _refusal(request);
    if (task == null || refusal != null) {
      throw PhoneControlFailure(refusal ?? PhoneControlError.closed);
    }
    if (action == null) {
      throw const PhoneControlFailure(
        PhoneControlError.failed,
        detail: 'Apollo can’t read this action.',
      );
    }
    _controlledTask = task;
    request.wasPassedOn = true;
    final PhoneActionResult result;
    try {
      result = await _control.perform(
        action,
        task: task.id,
        confirmSensitive: _confirmSensitive,
      );
    } on PhoneControlFailure catch (failure) {
      final refusal = _refusal(request);
      if (refusal == null) rethrow;
      throw PhoneControlFailure(
        failure.error == PhoneControlError.interrupted
            ? PhoneControlError.interrupted
            : refusal,
      );
    }
    // Any other reason would tell Hermes that nothing was done.
    if (_refusal(request) != null) {
      throw const PhoneControlFailure(PhoneControlError.interrupted);
    }
    return result;
  }

  PhoneTask _checkCanShow(_Request request) {
    final task = request.task;
    if (task == null ||
        !_isCurrent(request) ||
        request.refusal == PhoneControlError.closed) {
      throw ScreenCaptureFailure.closed;
    }
    if (request.refusal == PhoneControlError.expired) {
      throw ScreenCaptureFailure.failed;
    }
    if (!_screenAccess().isWanted) throw ScreenCaptureFailure.denied;
    return task;
  }

  PhoneControlError? _refusal(_Request request) {
    if (request.refusal case final refusal?) return refusal;
    if (!_isCurrent(request)) return PhoneControlError.closed;
    return canControlPhone ? null : PhoneControlError.off;
  }

  bool _isCurrent(_Request request) =>
      request.task == _currentTask() &&
      request.task?.conversationId == request.event.conversationId;
}
