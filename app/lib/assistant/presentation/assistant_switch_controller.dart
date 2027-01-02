import 'package:apollo/assistant/domain/assistant_switch.dart';
import 'package:flutter/foundation.dart';

final class AssistantSwitchController._(
  final AssistantSwitchRepository _repository, {
  required var bool _isOn,
}) extends ChangeNotifier {
  static Future<AssistantSwitchController> load(
    AssistantSwitchRepository repository,
  ) async =>
      AssistantSwitchController._(repository, isOn: await repository.isOn());

  bool get isOn => _isOn;

  Future<void> turn({required bool on}) async {
    await _repository.setOn(on: on);
    _isOn = on;
    notifyListeners();
  }
}
