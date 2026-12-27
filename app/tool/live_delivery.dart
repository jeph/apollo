import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_voice_call.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/spoken_requests.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Lets `apollo-dev voice cases` hold a call with the app's own wording and
/// timing. Reads one command per line, and writes what the app does.
Future<void> main() async {
  final line = _RemoteLine();
  final chat = _RemoteChat();
  final phone = _RemoteScreen();
  final reader = _RemoteReader();
  final judge = _RemoteJudge();
  var typed = 0;
  ScreenSharing sharing = const NotSharing();
  late final LiveSession session;
  session = LiveSession(
    microphone: const _OpenMicrophone(),
    chat: chat,
    voice: ChatGptVoiceCall(
      openLine: () async => line,
      starter: const _StartedElsewhere(),
      startTimer: Timer.new,
      log: const AppLogger(minimumLevel: LogLevel.info, sink: _RemoteLog()),
    ),
    phoneAccess: () => (canShowScreen: false, canControlPhone: false),
    judge: judge,
    startTimer: Timer.new,
    onChanged: () {
      if (session.sharing == sharing) return;
      sharing = session.sharing;
      _write({'type': 'sharing', 'state': _nameOf(sharing)});
    },
    onRequestSent: (_) {},
    onStopAsked: () {},
    onTalk: (_) {},
    quietTime: null,
    screen: (share: phone, reader: reader),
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
      case {'type': 'screen', 'picture': final String path}:
        if (session.sharing is NotSharing) session.shareScreen();
        phone.show(path);
      case {'type': 'hide_screen'}:
        phone.hide();
      case {'type': 'decline_screen'}:
        phone.decline();
      case {'type': 'end_sharing'}:
        phone.end();
      case {
        'type': 'seen',
        'id': final int id,
        'text': final String? text,
        'failed': final bool failed,
      }:
        reader.finish(id, text, failed: failed);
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

String _nameOf(ScreenSharing sharing) => switch (sharing) {
  AskingToShare() => 'asking',
  Sharing() => 'on',
  NotSharing(:final problem) => problem?.name ?? 'off',
};

void _write(Map<String, Object?> happening) =>
    stdout.writeln(jsonEncode(happening));

final class _OpenMicrophone implements LiveMicrophone {
  const new();

  @override
  Stream<LiveMicrophoneEvent> hold() =>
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
    onScreenNeeded: (question) => emit(ScreenNeeded(question)),
    onScreenLeft: () {
      _write({'type': 'signal', 'signal': 'leave'});
      emit(const ScreenLeft());
    },
  );

  void emit(LiveChatEvent event) => _events.add(event);

  @override
  String get conversationId => 'voice-cases';

  @override
  Future<bool> get isSavedAlone async => false;

  @override
  Stream<LiveChatEvent> get events => _events.stream;

  @override
  void hear(
    VoiceEvent event, {
    required bool isTellingNews,
    required ScreenInCall? screen,
  }) => _spoken.hear(event, isTellingNews: isTellingNews, screen: screen);

  @override
  Future<String?> handOver({
    required String requestId,
    required String text,
    required PhoneAccess access,
    required LookFirst lookFirst,
  }) async {
    final taken = await _spoken.take(text);
    if (taken == null) {
      emit(RequestFinished(requestId));
      return null;
    }
    final (:request, :needsScreen) = taken;
    switch (await lookFirst(request.latest, needsScreen: needsScreen)) {
      case SeenOnScreen(:final text):
        emit(
          NewsArrived(
            News(
              id: 'screen-$requestId',
              kind: NewsKind.result,
              text: text,
              request: request.latest,
            ),
          ),
        );
        emit(RequestFinished(requestId));
      case ForHermes():
        _write({'type': 'request', 'text': request.text});
      case NotShown():
        emit(RequestFinished(requestId));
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

/// The time a real screen takes to be still.
const _settling = Duration(milliseconds: 400);

final _paths = Expando<String>();

final class _RemoteScreen implements ScreenShare {
  StreamController<ScreenShareEvent>? _events;
  ScreenLook? _picture;

  /// Also says yes to Android's question.
  void show(String path) {
    final events = _events;
    if (events == null) return;
    final isNew = _picture == null;
    final jpeg = File(path).readAsBytesSync();
    _paths[jpeg] = path;
    final picture = _picture = ScreenPicture(jpeg);
    events.add(isNew ? const ScreenShareStarted() : const ScreenChanged());
    Timer(_settling, () {
      if (_picture == picture) events.add(picture);
    });
  }

  void hide() {
    final hidden = _picture = const ScreenUnseen(ScreenObstacle.blocked);
    _events?.add(hidden);
  }

  void decline() =>
      _finish(const ScreenShareRefused(ScreenShareRefusal.declined));

  void end() => _finish(const ScreenShareEnded(ScreenShareEnding.stopped));

  void _finish(ScreenShareEvent last) {
    _events?.add(last);
    unawaited(_events?.close());
    _forget();
  }

  void _forget() {
    _events = null;
    _picture = null;
  }

  @override
  Stream<ScreenShareEvent> share() =>
      (_events = StreamController(onCancel: _forget)).stream;

  @override
  Future<ScreenLook?> look() async => _picture;
}

final class _RemoteReader implements ScreenReader {
  final _looks = <Completer<String?>>[];

  void finish(int id, String? text, {required bool failed}) => failed
      ? _looks[id].completeError(const LookFailure(LookProblem.unavailable))
      : _looks[id].complete(text);

  @override
  Future<String?> describe(Uint8List jpeg) => _look(jpeg);

  @override
  Future<String?> answer(String question, Uint8List jpeg) =>
      _look(jpeg, question);

  Future<String?> _look(Uint8List jpeg, [String? question]) {
    final look = Completer<String?>();
    _write({
      'type': 'look',
      'id': _looks.length,
      'picture': _paths[jpeg],
      'question': question,
    });
    _looks.add(look);
    return look.future;
  }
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
