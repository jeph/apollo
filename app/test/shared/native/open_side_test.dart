@TestOn('mac-os || windows')
library;

import 'package:apollo/shared/native/open_side.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('should open the buttons, also over a question', () {
    final side = OpenSide();
    addTearDown(side.close);
    expect(side.follow(null), isNull);

    side.toggleButtons();
    expect(side.follow(null), SideContent.buttons);
    expect(side.follow('Frage 🙂'), SideContent.question);

    side.toggleButtons();
    expect(side.follow('Frage 🙂'), SideContent.buttons);
    side.closeButtons();
    expect(side.follow('Frage 🙂'), SideContent.question);
  });

  test('should leave the room for a card where the area is', () {
    const free = (left: 100.0, top: 40.0, right: 1500.0, bottom: 920.0);

    final onRight = cardRoom(free, bubble: 480, isOnRight: true);
    final onLeft = cardRoom(free, bubble: 480, isOnRight: false);

    expect(onLeft.left - free.left, free.right - onRight.left - onRight.width);
    expect(onRight.top, greaterThan(free.top));
    expect(onRight.top + onRight.height, lessThan(free.bottom));
  });
}
