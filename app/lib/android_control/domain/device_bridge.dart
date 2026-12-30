import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/android_control/domain/android_control_preferences.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';

/// A question that was asked on this device and that Hermes works on.
typedef DeviceTask = ({String id, String conversationId});

/// Whether the user wants Hermes to see the screen, and whether Android allows
/// pictures of it.
typedef ScreenAccess = ({bool isWanted, bool isAllowed});

/// The chat Hermes may use this device for.
typedef DeviceOffer = ({String conversationId, bool canControlAndroid});

/// Hermes gives up on a request this long after it was made.
const maxDeviceRequestTime = Duration(seconds: 150);

/// A pause and the action after it take up to two minutes. What waited longer
/// than this could still be running when Hermes gives up.
const maxDeviceQueueTime = Duration(seconds: 30);

/// For what Android answers at once, or within three seconds for a picture.
const maxDeviceReadTime = Duration(seconds: 5);

const maxDeviceReplyTime = Duration(seconds: 30);

typedef _Reply = Future<void> Function();

final class _Request(
  final ChatDeviceRequestEvent event,
  final DeviceTask? task,
) {
  this {
    _queueTimer = Timer(maxDeviceQueueTime, _expire);
    _requestTimer = Timer(maxDeviceRequestTime, () {
      _expire();
      _overdue.complete();
    });
  }

  late final Timer _queueTimer;
  late final Timer _requestTimer;
  final _overdue = Completer<void>();

  /// Set once the device was out of reach for this request, which stays that
  /// way even if the device is within reach again.
  AndroidControlError? refusal;

  /// Whether Android was told to do it, so that it may have been done.
  bool wasPassedOn = false;

  Future<void> get overdue => _overdue.future;

  void _expire() => refusal ??= AndroidControlError.expired;

  void start() => _queueTimer.cancel();

  void finish() {
    _queueTimer.cancel();
    _requestTimer.cancel();
  }
}

/// Answers what Hermes wants from the device, one request at a time.
final class DeviceBridge({
  required final DeviceRequests _requests,
  required final AndroidControlPlatform _control,
  required final AndroidControlPreferencesRepository _preferences,
  required final Future<ScreenCapture> Function() _capture,
  required final DeviceTask? Function() _currentTask,
  required final ScreenAccess Function() _screenAccess,
  required final Future<void> Function() _loadScreenAccess,
  required final void Function() _onChanged,
}) {
  this {
    _subscriptions = [
      _requests.deviceRequests.listen(_receive),
      _requests.connectionLosses.listen((_) => _abandon()),
      _control.changes.listen((_) => unawaited(refresh())),
      _preferences.changes.listen((_) => unawaited(refresh())),
    ];
    unawaited(refresh());
  }

  late final List<StreamSubscription<void>> _subscriptions;
  final _unanswered = <_Request>[];
  Future<void> _answers = Future.value();
  int _loads = 0;
  int _newestLoad = 0;
  bool _isControlOn = false;
  bool _couldControl = false;
  DeviceTask? _controlledTask;
  DeviceOffer? _offer;

  /// Outlasts the question while requests are unanswered, because Hermes only
  /// learns how they ended if the answers go out before the offer is withdrawn.
  DeviceOffer? get offer => _offer;

  bool get isAnswering => _unanswered.isNotEmpty;

  bool get canControlAndroid => _isControlOn && _screenAccess().isWanted;

  Future<void> refresh() async {
    await _loadControl();
    _onChanged();
  }

  /// Call this whenever the current task or the screen access may have changed.
  void update() {
    final canControl = canControlAndroid;
    for (final request in _unanswered) {
      if (!_isCurrent(request)) {
        request.refusal ??= AndroidControlError.closed;
      } else if (_couldControl && !canControl) {
        request.refusal ??= AndroidControlError.off;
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

  DeviceOffer? get _currentOffer {
    final task = _currentTask();
    final (:isWanted, :isAllowed) = _screenAccess();
    final canControl = canControlAndroid;
    if (task == null || !isWanted || !(isAllowed || canControl)) return null;
    return (conversationId: task.conversationId, canControlAndroid: canControl);
  }

  void _receive(ChatDeviceRequestEvent event) {
    final request = _Request(event, _currentTask());
    _unanswered.add(request);
    _answers = _answers
        .then((_) => _answer(request))
        .onError(Zone.current.handleUncaughtError);
    _onChanged();
  }

  void _abandon() {
    for (final request in _unanswered) {
      request.refusal ??= AndroidControlError.closed;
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
    } on AndroidControlFailure {
      return;
    }
  }

  Future<void> _load() async {
    await Future.wait([_loadScreenAccess(), _loadControl()]);
    update();
  }

  Future<void> _loadControl() async {
    final load = ++_loads;
    final isOn = await _readControl();
    if (load < _newestLoad) return;
    _newestLoad = load;
    _isControlOn = isOn;
  }

  Future<bool> _readControl() async {
    try {
      if (!await _preferences.isEnabled()) return false;
      final state = await _control.state().timeout(maxDeviceReadTime);
      return state.enabled;
    } on Exception {
      return false;
    }
  }

  Future<void> _answer(_Request request) async {
    request.start();
    try {
      final reply = await Future.any([
        _carryOut(request),
        request.overdue.then((_) => _giveUp(request)),
      ]).whenComplete(request.finish);
      await reply().timeout(maxDeviceReplyTime);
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
          return () => _requests.deviceAnswers.shareScreen(id, screen);
        case ChatAndroidActionEvent(:final action):
          final result = await _perform(request, action);
          return () => _requests.deviceAnswers.reportAndroidAction(id, result);
      }
    } on ScreenCaptureFailure catch (reason) {
      return () => _requests.deviceAnswers.refuseScreen(id, reason);
    } on AndroidControlFailure catch (failure) {
      return () => _requests.deviceAnswers.reportAndroidFailure(id, failure);
    } on Exception {
      return _failed(request, AndroidControlError.failed);
    }
  }

  _Reply _giveUp(_Request request) {
    _endControl();
    return _failed(request, AndroidControlError.expired);
  }

  _Reply _failed(_Request request, AndroidControlError whenNotDone) {
    final id = request.event.requestId;
    return switch (request.event) {
      ChatScreenRequestEvent() => () => _requests.deviceAnswers.refuseScreen(
        id,
        ScreenCaptureFailure.failed,
      ),
      ChatAndroidActionEvent() =>
        () => _requests.deviceAnswers.reportAndroidFailure(
          id,
          AndroidControlFailure(
            request.wasPassedOn ? AndroidControlError.interrupted : whenNotDone,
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
    final mayDescribe = _refusal(request) == null;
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
          (mayDescribe
              ? ScreenCaptureFailure.failed
              : ScreenCaptureFailure.denied);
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
      maxDeviceReadTime,
      onTimeout: () => throw ScreenCaptureFailure.failed,
    );
  }

  Future<ScreenDescription?> _describe(DeviceTask task) async {
    try {
      return await _control
          .describe(task: task.id)
          .timeout(maxDeviceReadTime, onTimeout: () => null);
    } on AndroidControlFailure {
      return null;
    }
  }

  Future<AndroidActionResult> _perform(
    _Request request,
    AndroidAction? action,
  ) async {
    await _load();
    final refusal = _refusal(request);
    if (refusal != null) throw AndroidControlFailure(refusal);
    if (action == null) {
      throw const AndroidControlFailure(
        AndroidControlError.failed,
        detail: 'Apollo can’t read this action.',
      );
    }
    final task = request.task!;
    _controlledTask = task;
    request.wasPassedOn = true;
    final AndroidActionResult result;
    try {
      result = await _control.perform(action, task: task.id);
    } on AndroidControlFailure catch (failure) {
      final refusal = _refusal(request);
      if (refusal == null) rethrow;
      throw AndroidControlFailure(
        failure.error == AndroidControlError.interrupted
            ? AndroidControlError.interrupted
            : refusal,
      );
    }
    // Any other reason would tell Hermes that nothing was done.
    if (_refusal(request) != null) {
      throw const AndroidControlFailure(AndroidControlError.interrupted);
    }
    return result;
  }

  DeviceTask _checkCanShow(_Request request) {
    if (!_isCurrent(request) || request.refusal == AndroidControlError.closed) {
      throw ScreenCaptureFailure.closed;
    }
    if (request.refusal == AndroidControlError.expired) {
      throw ScreenCaptureFailure.failed;
    }
    if (!_screenAccess().isWanted) throw ScreenCaptureFailure.denied;
    return request.task!;
  }

  AndroidControlError? _refusal(_Request request) {
    if (request.refusal case final refusal?) return refusal;
    if (!_isCurrent(request)) return AndroidControlError.closed;
    return canControlAndroid ? null : AndroidControlError.off;
  }

  bool _isCurrent(_Request request) =>
      request.task == _currentTask() &&
      request.task?.conversationId == request.event.conversationId;
}
