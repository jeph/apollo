import 'package:apollo/pilot/domain/pilot_device.dart';

final class const DesktopPilotDevice() implements PilotDevice {
  @override
  Stream<PilotEvent> get events => const Stream.empty();

  @override
  Future<PilotOffer> open() => _fail();

  @override
  Future<void> accept(String answer) => _fail();

  @override
  Future<void> send(String message) => _fail();

  @override
  Future<void> setMuted({required bool muted}) => _fail();

  @override
  Future<void> close() async {}

  Future<Never> _fail() async => throw PilotDeviceFailure.unavailable;
}
