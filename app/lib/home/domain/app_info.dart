import 'package:meta/meta.dart';

@immutable
final class AppInfo {
  const AppInfo({required this.title, required this.message});

  final String title;
  final String message;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AppInfo && other.title == title && other.message == message);
  }

  @override
  int get hashCode => Object.hash(title, message);

  @override
  String toString() => 'AppInfo(title: $title, message: $message)';
}
