import 'package:apollo/chat/domain/chat_ports.dart';

final class SystemChatClock implements ChatClock {
  const new();

  @override
  DateTime now() => DateTime.now().toUtc();
}
