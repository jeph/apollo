import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/android_control/domain/android_control_preferences.dart';

typedef PerformedAction = ({AndroidAction action, String task});

final class FakeAndroidControl implements AndroidControlPlatform {
  new({bool enabled = false}) : currentState = (enabled: enabled);

  final _changes = StreamController<void>.broadcast(sync: true);
  AndroidControlState currentState;
  final List<Future<AndroidControlState>> slowStates = [];
  AndroidControlFailure? failure;
  int accessibilityOpenings = 0;
  int appInfoOpenings = 0;

  final List<PerformedAction> performed = [];
  AndroidActionResult result = (
    app: 'Clock',
    target: 'Add alarm',
    elements: '[2] button "Save"',
  );

  /// Keeps an action waiting, like a pause does, until it is completed or
  /// [end] is called.
  Completer<AndroidActionResult>? pendingAction;
  AndroidControlError endedWith = AndroidControlError.closed;
  int ends = 0;

  final List<String> describedTasks = [];
  ScreenDescription? description = (
    app: 'Clock',
    elements: '[1] button "Add alarm"',
  );
  AndroidControlFailure? descriptionFailure;
  Completer<ScreenDescription?>? pendingDescription;

  void change({required bool enabled}) {
    currentState = (enabled: enabled);
    _changes.add(null);
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<AndroidControlState> state() async {
    _throwFailure();
    if (slowStates.isNotEmpty) return await slowStates.removeAt(0);
    return currentState;
  }

  @override
  Future<void> openAccessibilitySettings() async {
    _throwFailure();
    accessibilityOpenings++;
  }

  @override
  Future<void> openAppInfo() async {
    _throwFailure();
    appInfoOpenings++;
  }

  @override
  Future<AndroidActionResult> perform(
    AndroidAction action, {
    required String task,
  }) async {
    performed.add((action: action, task: task));
    return await pendingAction?.future ?? result;
  }

  @override
  Future<ScreenDescription?> describe({required String task}) async {
    describedTasks.add(task);
    if (descriptionFailure case final failure?) throw failure;
    if (pendingDescription case final pending?) return await pending.future;
    return description;
  }

  @override
  Future<void> end() async {
    ends++;
    final pending = pendingAction;
    pendingAction = null;
    if (pending == null || pending.isCompleted) return;
    pending.completeError(AndroidControlFailure(endedWith));
  }

  void _throwFailure() {
    if (failure case final failure?) throw failure;
  }
}

final class MemoryAndroidControlPreferencesRepository
    implements AndroidControlPreferencesRepository {
  new({this.enabled = false});

  final _changes = StreamController<void>.broadcast();
  bool enabled;
  Exception? failure;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<bool> isEnabled() async {
    if (failure case final failure?) throw failure;
    return enabled;
  }

  @override
  Future<void> setEnabled({required bool enabled}) async {
    if (failure case final failure?) throw failure;
    this.enabled = enabled;
    _changes.add(null);
  }
}
