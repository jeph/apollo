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

  bool get isSpeaking => _requests.isActive;
  int get stops => _requests.stops;

  void emit(SpeakEvent event) =>
      _requests.emit(event, last: event is! Speaking);

  @override
  Stream<SpeakEvent> speak(String text) =>
      _requests.open(onStart: () => texts.add(text));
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
