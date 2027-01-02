@TestOn('mac-os || windows')
library;

import 'package:apollo/shared/native/floating_dock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('should say what the X does', () {
    expect(
      dropHint(hangsUp: true, isCaptured: false),
      'Drop here or flick down to hang up',
    );
    expect(dropHint(hangsUp: false, isCaptured: true), 'Release to remove');
  });

  test('should read where the bubble flies, lands and waits', () {
    final dock = FloatingDock((rightEdge: true, verticalPosition: 0.5));
    addTearDown(dock.close);
    dock.enter(width: 1000, height: 800);
    expect((dock.x, dock.y), (973, 400));

    dock
      ..touch(.down, 973, 400)
      ..touch(.move, 900, 400);
    expect(dock.isDragged, isTrue);
    expect(dock.touch(.up, 900, 400, speedX: -1500), isFalse);
    expect(dock.isMoving, isTrue);
    for (var i = 0; i < 300; i++) {
      dock.advance(const Duration(milliseconds: 16));
    }

    expect((dock.x, dock.y), (27, 400));
    expect((dock.isDragged, dock.isMoving), (false, false));
    expect(dock.place, (rightEdge: false, verticalPosition: 0.5));
  });

  test('should follow the bubble into the X on another display', () {
    final dock = FloatingDock((rightEdge: true, verticalPosition: 0.5));
    addTearDown(dock.close);
    dock
      ..enter(width: 1000, height: 800)
      ..animate(isAnimated: false)
      ..touch(.down, 973, 400)
      ..touch(.move, 1100, 400)
      ..cross(width: 500, height: 600, dx: -1020, dy: 0)
      ..advance(const Duration(milliseconds: 150));
    expect((dock.targetX, dock.targetY, dock.reveal), (250, 500, 1));

    dock.touch(.move, 250, 500);
    expect((dock.isCaptured, dock.captures), (true, 1));
    dock.touch(.up, 250, 500);

    expect((dock.isGone, dock.size), (true, 1));
  });
}
