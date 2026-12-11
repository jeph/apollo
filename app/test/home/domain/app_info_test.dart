import 'package:apollo/home/data/static_app_info_repository.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StaticAppInfoRepository', () {
    test('should return configured app info', () {
      const configured = AppInfo(title: 'Demo', message: 'Welcome');
      const repository = StaticAppInfoRepository(appInfo: configured);
      const expected = AppInfo(title: 'Demo', message: 'Welcome');

      final actual = repository.load();

      expect(actual, expected);
    });
  });

  group('AppInfo', () {
    test('should consider instances with different fields unequal', () {
      const first = AppInfo(title: 'Alpha', message: 'One');
      const second = AppInfo(title: 'Beta', message: 'Two');

      expect(first, isNot(equals(second)));
    });
  });
}
