import 'dart:ffi';
import 'dart:typed_data';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/shared/native/apollo_shared.dart';

@Native<Pointer<Void> Function()>(
  symbol: 'apollo_open_side_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create();

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_open_side_toggle_buttons',
  assetId: apolloShared,
  isLeaf: true,
)
external void _toggleButtons(Pointer<Void> side);

@Native<Void Function(Pointer<Void>)>(
  symbol: 'apollo_open_side_close',
  assetId: apolloShared,
  isLeaf: true,
)
external void _closeSide(Pointer<Void> side);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_open_side_follow',
  assetId: apolloShared,
  isLeaf: true,
)
external int _follow(Pointer<Void> side, Pointer<Uint16> question, int length);

@Native<Int32 Function()>(
  symbol: 'apollo_touch_pause_ms',
  assetId: apolloShared,
  isLeaf: true,
)
external int _touchPause();

@Native<Int32 Function(Int32, Int32, Int32, Bool, Pointer<Float>, Int32)>(
  symbol: 'apollo_card_room',
  assetId: apolloShared,
  isLeaf: true,
)
external int _cardRoom(
  int areaWidth,
  int areaHeight,
  int bubble,
  bool onRight,
  Pointer<Float> into,
  int room,
);

/// Kotlin's `SideContent` has the same ones in the same order.
enum SideContent { buttons, question }

/// Decides what is beside Pip in a Live call.
final class OpenSide() extends KotlinObject {
  this : super(_create);

  void toggleButtons() => callKotlin(() => _toggleButtons(handle));

  void closeButtons() => callKotlin(() => _closeSide(handle));

  /// A new [question] of Hermes closes the buttons. They can still be opened
  /// over it.
  SideContent? follow(String? question) {
    final id = kotlinText(question ?? '');
    final content = callKotlin(() => _follow(handle, id.address, id.length));
    return content < 0 ? null : SideContent.values[content];
  }
}

/// A question only takes clicks once it has been there for this long, because
/// someone may have been about to click what was there before.
Duration get touchPause => Duration(milliseconds: _touchPause());

/// The room for a card beside Pip, whose middle is at [bubble].
({double left, double top, double width, double height}) cardRoom(
  DisplayArea free, {
  required double bubble,
  required bool isOnRight,
}) {
  final into = Float32List(4);
  callKotlin(
    () => _cardRoom(
      (free.right - free.left).floor(),
      (free.bottom - free.top).floor(),
      (bubble - free.top).round(),
      isOnRight,
      into.address,
      into.length,
    ),
  );
  final [left, top, width, height] = into;
  return (
    left: free.left + left,
    top: free.top + top,
    width: width,
    height: height,
  );
}
