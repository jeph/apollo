import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/pilot/domain/pilot_phone.dart';

abstract interface class PilotStarter() {
  /// Exchanges the device's connection offer for OpenAI's answer. Throws a
  /// [CallFailure].
  Future<String> answer(PilotOffer offer);
}
