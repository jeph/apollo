import 'package:apollo/desktop/domain/app_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Fills his window with Pip.
class const PipView({
  required final Widget picture,

  /// How wide his bubble is, for screen readers.
  required final double diameter,

  /// What a screen reader says of him.
  required final ValueListenable<String> description,
  required final VoidCallback onTap,
  required final ValueListenable<AppWindow?> shownIn,
  required final void Function(PointerEvent event) onPointer,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: onPointer,
    onPointerMove: onPointer,
    onPointerUp: onPointer,
    onPointerCancel: onPointer,
    onPointerSignal: onPointer,
    onPointerPanZoomStart: onPointer,
    onPointerPanZoomUpdate: onPointer,
    onPointerPanZoomEnd: onPointer,
    child: Stack(
      alignment: .center,
      children: [
        picture,
        ListenableBuilder(
          listenable: Listenable.merge([description, shownIn]),
          builder: (_, _) => shownIn.value == AppWindow.sheet
              ? const SizedBox.shrink()
              : Semantics(
                  button: true,
                  label: description.value,
                  onTap: onTap,
                  child: SizedBox.square(dimension: diameter),
                ),
        ),
      ],
    ),
  );
}
