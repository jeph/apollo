import 'package:apollo/shared/value_equality.dart';
import 'package:flutter_test/flutter_test.dart';

final class const _Track({
  required final String title,
  required final List<String>? artists,
}) with ValueEquality {
  @override
  List<Object?> get fields => [title, artists];
}

final class const _Album({
  required final String title,
  required final List<String>? artists,
}) with ValueEquality {
  @override
  List<Object?> get fields => [title, artists];
}

void main() {
  group('ValueEquality', () {
    test('should equal another object with the same values', () {
      final track = _Track(
        title: 'Venus',
        artists: List.of(['Holst', 'Karajan']),
      );
      final copy = _Track(
        title: 'Venus',
        artists: List.of(['Holst', 'Karajan']),
      );

      expect(track, copy);
      expect(track.hashCode, copy.hashCode);
    });

    test('should differ from another class with the same values', () {
      const Object track = _Track(title: 'Venus', artists: ['Holst']);
      const Object album = _Album(title: 'Venus', artists: ['Holst']);

      expect(track, isNot(album));
    });

    test('should differ when one value differs', () {
      const track = _Track(title: 'Venus', artists: ['Holst']);
      const other = _Track(title: 'Mars', artists: ['Holst']);

      expect(track, isNot(other));
    });

    test('should differ when an item of a list differs', () {
      const track = _Track(title: 'Venus', artists: ['Holst', 'Karajan']);
      const other = _Track(title: 'Venus', artists: ['Holst', 'Boult']);

      expect(track, isNot(other));
    });

    test('should differ when a list has more items', () {
      const track = _Track(title: 'Venus', artists: ['Holst']);
      const other = _Track(title: 'Venus', artists: ['Holst', 'Karajan']);

      expect(track, isNot(other));
      expect(other, isNot(track));
    });

    test('should tell a missing list from an empty one', () {
      const track = _Track(title: 'Venus', artists: null);
      const other = _Track(title: 'Venus', artists: []);

      expect(track, isNot(other));
      expect(other, isNot(track));
    });
  });
}
