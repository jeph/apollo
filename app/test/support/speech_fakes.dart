import 'dart:async';

import 'package:apollo/assistant/domain/speech.dart';

final class FakeSpeechInput implements SpeechInput {
  final _requests = _FakeRequests<ListenEvent>();
  SpeechStatus currentStatus = (
    recognition: SpeechRecognition.ready,
    language: 'English (United States)',
    interrupt: false,
  );
  SpeechFailure? failure;
  int downloads = 0;
  int finishes = 0;
  bool isOverReply = false;

  bool get isListening => _requests.isActive;
  int get starts => _requests.starts;
  int get stops => _requests.stops;

  void emit(ListenEvent event) =>
      _requests.emit(event, last: event is! HeardPartial);

  @override
  Future<SpeechStatus> status() async {
    if (failure case final failure?) throw failure;
    return currentStatus;
  }

  @override
  Future<SpeechStatus> downloadLanguage() {
    downloads++;
    return status();
  }

  @override
  Stream<ListenEvent> listen({bool overReply = false}) =>
      _requests.open(onStart: () => isOverReply = overReply);

  @override
  Future<void> finish() async {
    if (isListening) finishes++;
  }
}

final class FakeSpeechOutput implements SpeechOutput {
  final _requests = _FakeRequests<SpeakEvent>();
  final List<String> texts = [];
  final List<String?> spokenVoices = [];
  final List<String> downloads = [];
  List<SpeechVoice> currentVoices = const [
    (
      id: 'en-us-x-iog-local',
      accent: 'United States',
      gender: VoiceGender.female,
      isInstalled: true,
    ),
    (
      id: 'en-gb-x-gba-local',
      accent: 'United Kingdom',
      gender: VoiceGender.female,
      isInstalled: true,
    ),
    (
      id: 'en-gb-x-gbb-local',
      accent: 'United Kingdom',
      gender: VoiceGender.male,
      isInstalled: true,
    ),
    (
      id: 'en-gb-x-new-local',
      accent: 'United Kingdom',
      gender: null,
      isInstalled: true,
    ),
    (
      id: 'en-gb-x-rjs-local',
      accent: 'United Kingdom',
      gender: VoiceGender.male,
      isInstalled: true,
    ),
  ];
  SpeechFailure? voicesFailure;
  Completer<List<SpeechVoice>>? pendingDownload;

  bool get isSpeaking => _requests.isActive;
  int get stops => _requests.stops;

  void emit(SpeakEvent event) =>
      _requests.emit(event, last: event is! Speaking);

  @override
  Future<List<SpeechVoice>> voices() async {
    if (voicesFailure case final failure?) throw failure;
    return currentVoices;
  }

  @override
  Future<List<SpeechVoice>> downloadVoice(String id) async {
    downloads.add(id);
    return await pendingDownload?.future ?? currentVoices;
  }

  @override
  Stream<SpeakEvent> speak(String text, {String? voice}) => _requests.open(
    onStart: () {
      texts.add(text);
      spokenVoices.add(voice);
    },
  );
}

final class _FakeRequests<T> {
  StreamController<T>? _active;
  int starts = 0;
  int stops = 0;

  bool get isActive => _active != null;

  Stream<T> open({void Function()? onStart}) {
    final events = StreamController<T>();
    events
      ..onListen = () {
        final replaced = _active;
        _active = events;
        unawaited(replaced?.close());
        starts++;
        onStart?.call();
      }
      ..onCancel = () {
        if (_active != events) return;
        _active = null;
        stops++;
      };
    return events.stream;
  }

  void emit(T event, {required bool last}) {
    final active = _active;
    if (active == null) throw StateError('Nothing is listening for $event');
    active.add(event);
    if (!last) return;
    _active = null;
    unawaited(active.close());
  }
}
