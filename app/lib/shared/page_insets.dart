import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Keeps the app's pages where they are while something above them brings the
/// keyboard. What is above takes its own insets from [of].
class const PageInsets({required final Widget child, super.key})
    extends StatefulWidget {
  static MediaQueryData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ViewMedia>()?.media ??
      MediaQuery.of(context);

  static PageInsetsState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PageInsetsState>();

  @override
  State<PageInsets> createState() => PageInsetsState();
}

class PageInsetsState() extends State<PageInsets> {
  /// The most that the keyboard may take from the pages.
  double? _most;

  void hold() =>
      setState(() => _most = MediaQuery.viewInsetsOf(context).bottom);

  void release() {
    if (mounted) setState(() => _most = null);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottom = math.min(media.viewInsets.bottom, _most ?? double.infinity);
    return _ViewMedia(
      media: media,
      child: MediaQuery(
        data: media.copyWith(
          viewInsets: media.viewInsets.copyWith(bottom: bottom),
        ),
        child: widget.child,
      ),
    );
  }
}

class const _ViewMedia({
  required final MediaQueryData media,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(_ViewMedia oldWidget) => media != oldWidget.media;
}
