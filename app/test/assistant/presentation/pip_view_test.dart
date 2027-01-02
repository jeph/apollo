@TestOn('mac-os || windows')
library;

import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/presentation/pip_picture.dart';
import 'package:apollo/assistant/presentation/pip_view.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/drawing/kotlin_player.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const BubbleLook _muted = (
  look: LiveLook.listening,
  isMuted: true,
  isOnHold: false,
  isHermesWorking: false,
);

void main() {
  group('PipView', () {
    late Pip pip;
    late KotlinPlayer player;
    late int taps;
    late ValueNotifier<AppWindow?> shownIn;

    setUp(() {
      pip = Pip();
      taps = 0;
      shownIn = ValueNotifier(AppWindow.pip);
    });
    tearDown(() {
      player.dispose();
      pip.close();
    });

    Future<void> show(WidgetTester tester) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PipView(
          picture: PipPicture(
            player: player,
            draw: pip.draw,
            repaint: pip,
            window: AppWindow.pip,
            shownIn: shownIn,
            leftIn: ValueNotifier(null),
          ),
          diameter: Pip.diameter,
          description: ValueNotifier('Dinner, working'),
          onTap: () => taps++,
          shownIn: shownIn,
          onPointer: (_) {},
        ),
      ),
    );

    Future<void> prepare(WidgetTester tester) => tester.runAsync(() async {
      final shaders = DrawingShaders();
      await shaders.load(Pip.shaders);
      await shaders.load(Pip.shadersOf(PipHat.crown), inPictures: true);
      player = KotlinPlayer(drawing: pip, shaders: shaders);
      pip
        ..wear(PipHat.crown)
        ..live(_muted);
    });

    testWidgets('should draw him again in the next window', (tester) async {
      await prepare(tester);
      for (var window = 0; window < 2; window++) {
        await show(tester);
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('should be a button for screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      await prepare(tester);
      await show(tester);

      final button = tester.getSemantics(find.bySemanticsLabel(RegExp('.')));
      expect(
        button,
        matchesSemantics(
          label: 'Dinner, working',
          isButton: true,
          hasTapAction: true,
        ),
      );
      tester.semantics.tap(find.semantics.byLabel('Dinner, working'));

      expect(taps, 1);
      shownIn.value = AppWindow.sheet;
      await tester.pump();
      expect(find.semantics.byLabel('Dinner, working'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      semantics.dispose();
    });
  });
}
