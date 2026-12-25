import 'package:apollo/agent/domain/agent_name_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _agentNameKey = 'apollo.agent_name';

/// Android reads the name as well, in `AgentName.kt`.
final class const SharedPreferencesAgentNameRepository(
  final SharedPreferencesAsync _preferences,
) implements AgentNameRepository {
  @override
  Future<String?> load() => _preferences.getString(_agentNameKey);

  @override
  Future<void> save(String? name) => name == null
      ? _preferences.remove(_agentNameKey)
      : _preferences.setString(_agentNameKey, name);
}
