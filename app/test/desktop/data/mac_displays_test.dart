import 'package:apollo/desktop/data/mac_displays.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const Map<String, Object> _encoded = {
  'id': 'laptop',
  'left': -1500.0,
  'top': 200.0,
  'width': 1500.0,
  'height': 1000.0,
  'freeLeft': 60.0,
  'freeTop': 40.0,
  'freeRight': 1500.0,
  'freeBottom': 990.0,
};
const _layout = DisplayLayout([
  Display(
    id: 'laptop',
    left: -1500,
    top: 200,
    width: 1500,
    height: 1000,
    free: (left: 60, top: 40, right: 1500, bottom: 990),
  ),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacDisplays', () {
    const channel = MethodChannel('apollo/displays');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(
      () => messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'layout' => [_encoded],
          'pointer' => {'display': 'laptop', 'x': 7.5, 'y': 9.0},
          _ => null,
        },
      ),
    );
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should read the displays and the pointer', () async {
      final displays = MacDisplays(channel);

      expect(await displays.layout(), _layout);
      expect(await displays.pointer(), (
        display: 'laptop',
        point: (x: 7.5, y: 9.0),
      ));
    });

    test('should tell when the displays change', () async {
      final changes = <DisplayLayout>[];
      MacDisplays(channel).changes.listen(changes.add);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('changed', [_encoded])),
        (_) {},
      );

      expect(changes, [_layout]);
    });
  });
}
