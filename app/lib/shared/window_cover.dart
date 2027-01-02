import 'package:flutter/widgets.dart';

/// What is open above the content of a window that only takes clicks on a part
/// of itself, such as menus.
final class WindowCover extends ChangeNotifier {
  final _owners = <Object>{};

  bool get isCovered => _owners.isNotEmpty;

  void add(Object owner) {
    if (_owners.add(owner)) notifyListeners();
  }

  void remove(Object owner) {
    if (_owners.remove(owner)) notifyListeners();
  }
}

class const WindowCoverScope({
  required final WindowCover cover,
  required super.child,
  super.key,
}) extends InheritedWidget {
  static WindowCover? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WindowCoverScope>()?.cover;

  @override
  bool updateShouldNotify(WindowCoverScope oldWidget) => false;
}
