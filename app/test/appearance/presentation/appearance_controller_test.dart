import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';

void main() {
  group('AppearanceController', () {
    test('should load persisted mode and notify listeners', () async {
      final repo = MemoryAppearanceRepository(AppearanceMode.dark);
      final controller = AppearanceController(repository: repo);
      var notifications = 0;
      controller.addListener(() => notifications += 1);

      await controller.load();

      expect(controller.mode, equals(AppearanceMode.dark));
      expect(notifications, equals(1));
    });

    test('should not notify or save when setting the current mode', () async {
      final repo = MemoryAppearanceRepository(AppearanceMode.dark);
      final controller = AppearanceController(
        repository: repo,
        initialMode: AppearanceMode.dark,
      );
      var notifications = 0;
      controller.addListener(() => notifications += 1);

      await controller.setMode(AppearanceMode.dark);

      expect(notifications, equals(0));
      expect(repo.savedModes, isEmpty);
    });

    test('should update mode, notify listeners, and persist change', () async {
      final repo = MemoryAppearanceRepository();
      final controller = AppearanceController(repository: repo);
      var notifications = 0;
      controller.addListener(() => notifications += 1);

      await controller.setMode(AppearanceMode.light);

      expect(controller.mode, equals(AppearanceMode.light));
      expect(notifications, equals(1));
      expect(repo.savedModes, equals([AppearanceMode.light]));
    });
  });
}
