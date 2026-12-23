import 'dart:async';

import 'package:apollo/assistant/domain/speech.dart';
import 'package:flutter/services.dart';

final class AndroidSpeech implements SpeechInput, SpeechOutput {
  new(this._channel) {
    _channel.setMethodCallHandler(_receive);
  }

  final MethodChannel _channel;
  final _listening = _RequestSlot<ListenEvent>();
  final _speaking = _RequestSlot<SpeakEvent>();
  var _lastId = 0;

  @override
  Future<SpeechStatus> status() => _invokeStatus('status');
  @override
  Future<SpeechStatus> downloadLanguage() => _invokeStatus('downloadLanguage');

  @override
  Stream<ListenEvent> listen({bool overReply = false}) {
    final id = ++_lastId;
    return _listening.open(
      id,
      start: () =>
          _invoke('listen', {'id': id, if (overReply) 'overReply': true}),
      stop: () => _invoke('stopListening'),
      onStartFailed: (failure) => ListenFailed(switch (failure) {
        SpeechFailure.unavailable => ListenFailure.unavailable,
        SpeechFailure.failed => ListenFailure.failed,
      }),
    );
  }

  @override
  Future<void> finish() async {
    if (_listening.isActive) await _invoke('finishListening');
  }

  @override
  Future<List<SpeechVoice>> voices() => _invokeVoices('voices');

  @override
  Future<List<SpeechVoice>> downloadVoice(String id) =>
      _invokeVoices('downloadVoice', {'voice': id});

  @override
  Stream<SpeakEvent> speak(String text, {String? voice}) {
    final id = ++_lastId;
    return _speaking.open(
      id,
      start: () => _invoke('speak', {'id': id, 'text': text, 'voice': ?voice}),
      stop: () => _invoke('stopSpeaking'),
      onStartFailed: (_) => const SpeechFailed(),
    );
  }

  Future<void> _receive(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case ('partial', {'id': final int id, 'text': final String text}):
        _listening.add(id, HeardPartial(text));
      case ('heard', {'id': final int id, 'text': final String text})
          when text.isNotEmpty:
        _listening.finish(id, Heard(text));
      case ('listenFailed', {'id': final int id, 'reason': final String name}):
        if (ListenFailure.values.asNameMap()[name] case final reason?) {
          _listening.finish(id, ListenFailed(reason));
        }
      case (
            'progress',
            {
              'id': final int id,
              'start': final int start,
              'end': final int end,
            },
          )
          when start >= 0 && end >= start:
        _speaking.add(id, Speaking(start, end));
      case ('spoken', {'id': final int id}):
        _speaking.finish(id, const Spoken());
      case ('speechFailed', {'id': final int id}):
        _speaking.finish(id, const SpeechFailed());
    }
  }

  Future<SpeechStatus> _invokeStatus(String method) async {
    if (await _invoke(method) case {
      'recognition': final String name,
      'language': final String language,
      'interrupt': final bool interrupt,
    }) {
      if (SpeechRecognition.values.asNameMap()[name] case final recognition?) {
        return (
          recognition: recognition,
          language: language,
          interrupt: interrupt,
        );
      }
    }
    throw SpeechFailure.failed;
  }

  Future<List<SpeechVoice>> _invokeVoices(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    if (await _invoke(method, args) case final List<Object?> voices) {
      return [for (final voice in voices) _voice(voice)];
    }
    throw SpeechFailure.failed;
  }

  SpeechVoice _voice(Object? wire) => switch (wire) {
    {
      'id': final String id,
      'accent': final String accent,
      'gender': final String? gender,
      'installed': final bool isInstalled,
    } =>
      (
        id: id,
        accent: accent,
        gender: VoiceGender.values.asNameMap()[gender],
        isInstalled: isInstalled,
      ),
    _ => throw SpeechFailure.failed,
  };

  Future<Object?> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      throw SpeechFailure.unavailable;
    } on PlatformException catch (error) {
      throw error.code == 'unavailable'
          ? SpeechFailure.unavailable
          : SpeechFailure.failed;
    }
  }
}

final class _RequestSlot<T> {
  ({int id, StreamController<T> events})? _active;

  bool get isActive => _active != null;

  Stream<T> open(
    int id, {
    required Future<void> Function() start,
    required Future<void> Function() stop,
    required T Function(SpeechFailure) onStartFailed,
  }) {
    final events = StreamController<T>();
    events
      ..onListen = () async {
        final replaced = _active;
        _active = (id: id, events: events);
        unawaited(replaced?.events.close());
        try {
          await start();
        } on SpeechFailure catch (failure) {
          finish(id, onStartFailed(failure));
        }
      }
      ..onCancel = () async {
        if (_active?.id != id) return;
        _active = null;
        await stop();
      };
    return events.stream;
  }

  void add(int id, T event) {
    if (_active case final active? when active.id == id) {
      active.events.add(event);
    }
  }

  void finish(int id, T event) {
    final active = _active;
    if (active == null || active.id != id) return;
    _active = null;
    active.events.add(event);
    unawaited(active.events.close());
  }
}
