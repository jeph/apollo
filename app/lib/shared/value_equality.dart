import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

@immutable
mixin ValueEquality {
  @protected
  List<Object?> get fields;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ValueEquality &&
          other.runtimeType == runtimeType &&
          _haveSameValues(fields, other.fields);

  @override
  int get hashCode => Object.hashAll([
    for (final field in fields)
      if (field is List<Object?>) Object.hashAll(field) else field,
  ]);
}

bool _haveSameValues(List<Object?> left, List<Object?> right) {
  for (var i = 0; i < left.length; i++) {
    if (!_isSameValue(left[i], right[i])) return false;
  }
  return true;
}

bool _isSameValue(Object? left, Object? right) =>
    left == right ||
    left is List<Object?> && right is List<Object?> && listsEqual(left, right);
