import 'package:apollo/desktop/data/mac_global_shortcut.dart';
import 'package:apollo/desktop/data/shared_preferences_shortcut.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('apollo/shortcut');

  group('The shortcut on a Mac', () {
    late List<List<Object?>> calls;

    setUp(() {
      calls = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async {
              calls.add([call.method, call.arguments]);
              return call.method == 'claim' ? true : null;
            });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    test('should be claimed with the key code of the Mac', () async {
      final keys = KeyCombination(
        key: PhysicalKeyboardKey.space.usbHidUsage,
        name: 'Space',
        alt: true,
        shift: true,
      );

      expect(await MacGlobalShortcut(channel).claim(keys), isTrue);

      expect(calls, [
        [
          'claim',
          {
            'keyCode': 49,
            'control': false,
            'option': true,
            'shift': true,
            'command': false,
          },
        ],
      ]);
    });

    test('should be refused for a key that a Mac does not have', () async {
      final keys = KeyCombination(
        key: PhysicalKeyboardKey.printScreen.usbHidUsage,
        name: 'Print Screen',
        meta: true,
      );

      expect(await MacGlobalShortcut(channel).claim(keys), isFalse);

      expect(calls, [
        ['release', null],
      ]);
    });
  });

  group('The chosen shortcut', () {
    setUp(
      () => SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty(),
    );

    test('should be there again after a restart', () async {
      const keys = KeyCombination(
        key: 0x0007001c,
        name: 'Z',
        control: true,
        meta: true,
      );
      final repository = SharedPreferencesShortcut(SharedPreferencesAsync());
      expect(await repository.load(), isNull);

      await repository.save(keys);

      expect(await repository.load(), keys);
    });

    test(
      'should start with the usual one when it is stored in another way',
      () async {
        final preferences = SharedPreferencesAsync();
        await preferences.setStringList('apollo.assistant.shortcut', [
          'alt',
          'shift',
          '458796',
        ]);

        expect(await SharedPreferencesShortcut(preferences).load(), isNull);
      },
    );
  });
}
