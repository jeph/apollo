import 'dart:async';

import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/domain/phone_control_preferences.dart';

typedef PerformedAction = ({
  PhoneAction action,
  String task,
  bool confirmSensitive,
});

final class FakePhoneControl implements PhoneControlPlatform {
  new({bool supported = true, bool enabled = false})
    : currentState = (supported: supported, enabled: enabled);

  final _changes = StreamController<void>.broadcast(sync: true);
  PhoneControlState currentState;
  final List<Future<PhoneControlState>> slowStates = [];
  List<AllowedApp> apps = [];
  PhoneControlFailure? failure;
  int accessibilityOpenings = 0;
  int appInfoOpenings = 0;

  final List<PerformedAction> performed = [];
  PhoneActionResult result = (
    app: 'Clock',
    target: 'Add alarm',
    elements: '[2] button "Save"',
  );
  PhoneControlFailure? actionFailure;

  /// Keeps an action waiting, like a prompt does, until it is completed or
  /// [end] is called.
  Completer<PhoneActionResult>? pendingAction;
  PhoneControlError endedWith = PhoneControlError.closed;
  int ends = 0;

  final List<String> describedTasks = [];
  ScreenDescription? description = (
    app: 'Clock',
    elements: '[1] button "Add alarm"',
  );
  PhoneControlFailure? descriptionFailure;
  Completer<ScreenDescription?>? pendingDescription;

  void change({required bool enabled}) {
    currentState = (supported: true, enabled: enabled);
    _changes.add(null);
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<PhoneControlState> state() async {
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
  Future<PhoneActionResult> perform(
    PhoneAction action, {
    required String task,
    required bool confirmSensitive,
  }) async {
    performed.add((
      action: action,
      task: task,
      confirmSensitive: confirmSensitive,
    ));
    if (actionFailure case final failure?) throw failure;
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
    pending.completeError(PhoneControlFailure(endedWith));
  }

  @override
  Future<List<AllowedApp>> allowedApps() async {
    _throwFailure();
    return List.of(apps);
  }

  @override
  Future<void> forgetApp(String package) async {
    _throwFailure();
    apps.removeWhere((app) => app.package == package);
  }

  void _throwFailure() {
    if (failure case final failure?) throw failure;
  }
}

final class MemoryPhoneControlPreferencesRepository
    implements PhoneControlPreferencesRepository {
  new([this.stored = defaultPhoneControlPreferences]);

  final _changes = StreamController<void>.broadcast();
  PhoneControlPreferences stored;
  Exception? failure;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<PhoneControlPreferences> load() async {
    if (failure case final failure?) throw failure;
    return stored;
  }

  @override
  Future<void> save(PhoneControlPreferences preferences) async {
    if (failure case final failure?) throw failure;
    stored = preferences;
    _changes.add(null);
  }
}
