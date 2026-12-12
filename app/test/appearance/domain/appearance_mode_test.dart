import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppearanceMode', () {
    test('should default to auto', () {
      expect(defaultAppearanceMode, equals(AppearanceMode.auto));
    });

    test('should round-trip all appearance modes through storageValue', () {
      for (final mode in AppearanceMode.values) {
        expect(
          AppearanceMode.fromStorageValue(mode.storageValue),
          equals(mode),
        );
      }
    });

    test('should fall back to auto for null or unrecognized values', () {
      expect(
        AppearanceMode.fromStorageValue(null),
        equals(AppearanceMode.auto),
      );
      expect(AppearanceMode.fromStorageValue(''), equals(AppearanceMode.auto));
      expect(
        AppearanceMode.fromStorageValue('sepia'),
        equals(AppearanceMode.auto),
      );
    });
  });
}
