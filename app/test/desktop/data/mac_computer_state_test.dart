import 'package:apollo/desktop/data/mac_computer_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const Map<String, bool> _encoded = {
  'savesPower': true,
  'reducesMotion': false,
  'isLocked': true,
  'isScreenOff': false,
};
const ({bool isLocked, bool isScreenOff, bool reducesMotion, bool savesPower})
_state = (
  savesPower: true,
  reducesMotion: false,
  isLocked: true,
  isScreenOff: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('should read what the Mac says now and when it changes', () async {
    const channel = MethodChannel('apollo/computer-state');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (_) async => _encoded);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final computer = MacComputerState(channel);
    final changes = <Object>[];
    computer.changes.listen(changes.add);

    expect(await computer.state(), _state);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('changed', _encoded)),
      null,
    );

    expect(changes, [_state]);
  });
}
