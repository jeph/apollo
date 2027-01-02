import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A part of the app that nothing may float over, such as where the user types
/// and sends.
class const FreePart({required final Widget child, super.key})
    extends StatefulWidget {
  @override
  State<FreePart> createState() => _FreePartState();
}

class _FreePartState() extends State<FreePart> {
  _FreePartsWatchState? _watch;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watch ??= context.findAncestorStateOfType<_FreePartsWatchState>();
    // A page under another one is out of sight, but keeps its place.
    if (TickerMode.valuesOf(context).enabled) {
      _watch?.parts.add(context);
    } else {
      _watch?.parts.remove(context);
    }
  }

  @override
  void dispose() {
    _watch?.parts.remove(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reports where every [FreePart], the text field with the focus and the
/// keyboard are, in logical pixels of the view. It waits until they stand
/// still.
class const FreePartsWatch({
  required final ValueChanged<List<Rect>> onChanged,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<FreePartsWatch> createState() => _FreePartsWatchState();
}

class _FreePartsWatchState() extends State<FreePartsWatch> {
  final parts = <BuildContext>{};
  List<Rect> _places = const [];
  List<Rect> _reported = const [];

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback(_afterFrame);
  }

  void _afterFrame(Duration _) {
    if (!mounted) return;
    final binding = SchedulerBinding.instance
      ..addPostFrameCallback(_afterFrame);
    final places = _measure();
    if (!listEquals(places, _places)) {
      _places = places;
      binding.scheduleFrame();
    } else if (!listEquals(places, _reported)) {
      _reported = places;
      widget.onChanged(places);
    }
  }

  List<Rect> _measure() => [
    for (final part in parts) ?_place(part),
    ?_place(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.context,
    ),
    ?_keyboard(),
  ];

  Rect? _keyboard() {
    final view = View.of(context);
    if (view.viewInsets.bottom == 0) return null;
    final size = view.physicalSize / view.devicePixelRatio;
    final height = view.viewInsets.bottom / view.devicePixelRatio;
    return Rect.fromLTWH(0, size.height - height, size.width, height);
  }

  Rect? _place(BuildContext? part) {
    final box = part?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
