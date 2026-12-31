import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_voice_call.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/spoken_requests.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Lets `apollo-dev voice cases` hold a call with the app's own wording and
/// timing. Reads one command per line, and writes what the app does.
Future<void> main() async {
  final line = _RemoteLine();
  final chat = _RemoteChat();
  final judge = _RemoteJudge();
  var typed = 0;
  final session = LiveSession(
    microphone: const _OpenMicrophone(),
    chat: chat,
    voice: ChatGptVoiceCall(
      openLine: () async => line,
      starter: const _StartedElsewhere(),
      startTimer: Timer.new,
      log: const AppLogger(minimumLevel: LogLevel.info, sink: _RemoteLog()),
    ),
    deviceAccess: () => (canShowScreen: false, canControlAndroid: false),
    judge: judge,
    startTimer: Timer.new,
    onChanged: () {},
    onRequestSent: (_) {},
    onStopAsked: () {},
    onTalk: (_) {},
    quietTime: null,
    listensThroughout: false,
  );
  unawaited(session.run());
  _write({'type': 'ready'});

  final commands = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final command in commands) {
    switch (jsonDecode(command)) {
      case {'type': 'hear', 'message': final String message}:
        line.hear(LineMessage(message));
      case {'type': 'microphone', 'level': final num level}:
        line.level = level.toDouble();
      case {'type': 'add', 'id': final String id, 'kind': 'approval'} &&
          {'request': final String? request}:
        chat.emit(NewsArrived(News.approval(id: id, request: request)));
      case {
        'type': 'add',
        'id': final String id,
        'kind': final String kind,
        'text': final String text,
        'request': final String? request,
      }:
        final news = News(
          id: id,
          kind: NewsKind.values.byName(kind),
          text: text,
          request: request,
        );
        chat.emit(NewsArrived(news));
      case {'type': 'note', 'text': final String text}:
        chat.emit(ProgressNoted(text));
      case {'type': 'type', 'text': final String text}:
        final messageId = 'typed-${++typed}';
        chat
          ..emit(RequestTyped(messageId: messageId, text: text))
          ..emit(RequestFinished(messageId));
      case {'type': 'judged', 'id': final int id, 'told': final bool? wasTold}:
        judge.decide(id, wasTold: wasTold);
      case {'type': 'hang_up'}:
        session.hangUp();
      case final unknown:
        throw FormatException('Unknown command', unknown);
    }
  }
  await stdout.flush();
  exit(0);
}

void _write(Map<String, Object?> happening) =>
    stdout.writeln(jsonEncode(happening));

final class _OpenMicrophone implements LiveMicrophone {
  const new();

  @override
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout}) =>
      Stream.value(const LiveMicrophoneStarted());

  @override
  Future<void> resume() async {}
}

/// Hermes answers only what the case sends.
final class _RemoteChat implements LiveChat {
  final _events = StreamController<LiveChatEvent>();
  late final _spoken = SpokenRequests(
    startTimer: Timer.new,
    onStop: (_) => _write({'type': 'signal', 'signal': 'stop'}),
    isTranscribed: true,
  );

  void emit(LiveChatEvent event) => _events.add(event);

  @override
  String get conversationId => 'voice-cases';

  @override
  Future<bool> get isSavedAlone async => false;

  @override
  Stream<LiveChatEvent> get events => _events.stream;

  @override
  void hear(VoiceEvent event, {required bool isTellingNews}) =>
      _spoken.hear(event, isTellingNews: isTellingNews);

  @override
  Future<String?> handOver({
    required String requestId,
    required String text,
    required DeviceAccess access,
  }) async {
    final request = await _spoken.take(text);
    if (request == null) {
      emit(RequestFinished(requestId));
    } else {
      _write({'type': 'request', 'text': request.text});
    }
    return null;
  }

  @override
  Future<void> answerApproval(String promptId, String choice) async {}

  @override
  void report(NewsReport report) => _write({
    'type': 'report',
    'news': report.newsId,
    'outcome': report.outcome.name,
  });

  @override
  Future<void> close() async {}
}

final class _RemoteLine implements VoiceLine {
  final _events = StreamController<LineEvent>();
  double level = 0;

  void hear(LineEvent event) => _events.add(event);

  @override
  Stream<LineEvent> get events => _events.stream;

  @override
  Future<String> offer() async => '';

  @override
  Future<void> accept(String answer) async => hear(const LineConnected());

  @override
  Future<void> setMicrophoneOn({required bool isOn}) async {}
  @override
  Future<void> setVoiceOn({required bool isOn}) async {}

  @override
  Future<void> send(String message) async =>
      _write({'type': 'send', 'message': message});

  @override
  Stream<double> get microphoneLevel =>
      Stream.periodic(const Duration(milliseconds: 100), (_) => level);

  @override
  Stream<double> get voiceLevel => const Stream.empty();

  @override
  Future<void> silence() async {}

  @override
  Future<void> close() async {}
}

final class _RemoteJudge implements TellingJudge {
  final _verdicts = <Completer<bool?>>[];

  void decide(int id, {required bool? wasTold}) =>
      _verdicts[id].complete(wasTold);

  @override
  Future<bool?> wasTold(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  }) {
    final verdict = Completer<bool?>();
    _write({
      'type': 'judge',
      'id': _verdicts.length,
      'telling': {
        'text': text,
        'is_summary': isSummary,
        'said': [
          for (final line in said)
            {
              'speaker': line.isUser ? 'user' : 'voice',
              'text': line.text,
              'is_cut_off': line.isCutOff,
            },
        ],
      },
    });
    _verdicts.add(verdict);
    return verdict.future;
  }
}

final class _StartedElsewhere implements CallStarter {
  const new();

  @override
  Future<String> answer(String offer, {String? voice}) async => '';
}

final class _RemoteLog implements LogSink {
  const new();

  @override
  void write(LogEntry entry) => _write({'type': 'log', 'text': '$entry'});
}
