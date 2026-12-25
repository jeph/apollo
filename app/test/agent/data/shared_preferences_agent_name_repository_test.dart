import 'package:apollo/agent/data/shared_preferences_agent_name_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  group('SharedPreferencesAgentNameRepository', () {
    setUp(
      () => SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty(),
    );

    test('should store the name where Android looks for it', () async {
      final preferences = SharedPreferencesAsync();

      await SharedPreferencesAgentNameRepository(preferences).save('Jarvis');

      expect(await preferences.getAll(), {'apollo.agent_name': 'Jarvis'});
      expect(
        await SharedPreferencesAgentNameRepository(preferences).load(),
        'Jarvis',
      );
    });

    test('should forget the name for the default', () async {
      final preferences = SharedPreferencesAsync();
      final repository = SharedPreferencesAgentNameRepository(preferences);
      await repository.save('Jarvis');

      await repository.save(null);

      expect(await preferences.getAll(), isEmpty);
      expect(await repository.load(), isNull);
    });
  });
}
