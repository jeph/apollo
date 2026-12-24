import 'dart:async';

import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/voice_event.dart';

typedef HandedOver = ({
  String requestId,
  String text,
  bool canShowScreen,
  bool canControlPhone,
});

final class FakeLiveChat implements LiveChat {
  new({this.conversationId = 'chat'});

  final _events = StreamController<LiveChatEvent>(sync: true);

  @override
  final String conversationId;

  final heard = <({VoiceEvent event, bool isTellingNews})>[];
  final handedOver = <HandedOver>[];
  final approvals = <({String promptId, String choice})>[];
  final reports = <NewsReport>[];
  bool isClosed = false;

  /// What [handOver] returns or throws.
  Future<String?> Function(String requestId) send = (requestId) async =>
      'message-$requestId';

  void emit(LiveChatEvent event) => _events.add(event);

  @override
  Stream<LiveChatEvent> get events => _events.stream;

  @override
  void hear(VoiceEvent event, {required bool isTellingNews}) =>
      heard.add((event: event, isTellingNews: isTellingNews));

  @override
  Future<String?> handOver({
    required String requestId,
    required String text,
    required bool canShowScreen,
    required bool canControlPhone,
  }) {
    handedOver.add((
      requestId: requestId,
      text: text,
      canShowScreen: canShowScreen,
      canControlPhone: canControlPhone,
    ));
    return send(requestId);
  }

  @override
  Future<void> answerApproval(String promptId, String choice) async =>
      approvals.add((promptId: promptId, choice: choice));

  @override
  void report(NewsReport report) => reports.add(report);

  @override
  Future<void> close() async => isClosed = true;
}
