import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_voice_call.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/news_delivery.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';

/// Lets `apollo-dev voice cases` hold a call with the app's own wording and
/// timing. Reads one command per line, and writes what the app does.
Future<void> main() async {
  final line = _RemoteLine();
  final voice = ChatGptVoiceCall(
    openLine: () async => line,
    starter: const _StartedElsewhere(),
    conversationId: 'voice-cases',
    startTimer: Timer.new,
    log: const FilteringAppLogger(
      minimumLevel: LogLevel.info,
      sink: _RemoteLog(),
    ),
  );
  final call = LiveCall(voice: voice, quietTime: null, startTimer: Timer.new);
  final judge = _RemoteJudge();
  final delivery = NewsDelivery(
    call: call,
    voice: voice,
    judge: judge,
    startTimer: Timer.new,
  );
  delivery.reports.listen(
    (report) => _write({
      'type': 'report',
      'news': report.newsId,
      'outcome': report.outcome.name,
    }),
  );
  call.start();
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
        delivery.add(News.approval(id: id, request: request));
      case {
        'type': 'add',
        'id': final String id,
        'kind': final String kind,
        'text': final String text,
        'request': final String? request,
      }:
        delivery.add(
          News(
            id: id,
            kind: NewsKind.values.byName(kind),
            text: text,
            request: request,
          ),
        );
      case {'type': 'note', 'text': final String text}:
        delivery.note(text);
      case {'type': 'judged', 'id': final int id, 'told': final bool? wasTold}:
        judge.decide(id, wasTold: wasTold);
      case {'type': 'hang_up'}:
        unawaited(call.hangUp());
      case final unknown:
        throw FormatException('Unknown command', unknown);
    }
  }
  await stdout.flush();
  exit(0);
}

void _write(Map<String, Object?> happening) =>
    stdout.writeln(jsonEncode(happening));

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
  Future<double> microphoneLevel() async => level;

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
  Future<String> answer(
    String offer, {
    required String conversationId,
    String? voice,
  }) async => '';
}

final class _RemoteLog implements LogSink {
  const new();

  @override
  void write(LogEntry entry) => _write({'type': 'log', 'text': '$entry'});
}
