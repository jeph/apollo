import 'package:apollo/assistant/domain/assistant_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _onKey = 'apollo.assistant.on';

final class const SharedPreferencesAssistantSwitch(
  final SharedPreferencesAsync _preferences,
) implements AssistantSwitchRepository {
  @override
  Future<bool> isOn() async => await _preferences.getBool(_onKey) ?? false;

  @override
  Future<void> setOn({required bool on}) => _preferences.setBool(_onKey, on);
}
