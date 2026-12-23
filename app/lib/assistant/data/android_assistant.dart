import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:flutter/services.dart';

final class AndroidAssistant implements AssistantPlatform {
  new(this._channel);

  final MethodChannel _channel;
  late final _events = StreamController<AssistantEvent>.broadcast(
    sync: true,
    onListen: () => _channel.setMethodCallHandler(_receive),
    onCancel: () {
      _channel.setMethodCallHandler(null);
      _openingReported = false;
    },
  );
  var _openingReported = false;

  @override
  Stream<AssistantEvent> get events => _events.stream;

  @override
  Future<AssistantState> state() => _invokeState('state');
  @override
  Future<AssistantState> openAssistantSettings() =>
      _invokeState('openAssistantSettings');
  @override
  Future<AssistantState> requestScreenAccess() =>
      _invokeState('requestScreenAccess');
  @override
  Future<AssistantState> requestMicrophone() =>
      _invokeState('requestMicrophone');

  @override
  Future<void> render({
    required AssistantMood mood,
    required bool dark,
    required String? title,
    required AssistantOrb? orb,
  }) => _invoke('render', {
    'mood': mood.name,
    'dark': dark,
    'title': title,
    'orb': orb == null
        ? null
        : {
            'centerX': orb.centerX,
            'centerY': orb.centerY,
            'diameter': orb.diameter,
          },
  });

  @override
  Future<void> close() => _invoke('close');
  @override
  Future<void> openApp() => _invoke('openApp');

  @override
  Future<bool> openLink(Uri uri) async =>
      await _invoke('openLink', uri.toString()) == true;

  @override
  Future<ScreenCapture> capture() async {
    try {
      final result = await _channel.invokeMethod<Object?>('capture');
      if (result case {'image': final Uint8List image, 'app': final String? app}
          when image.isNotEmpty) {
        return (image: image, app: app);
      }
      throw ScreenCaptureFailure.failed;
    } on MissingPluginException {
      throw ScreenCaptureFailure.failed;
    } on PlatformException catch (error) {
      throw ScreenCaptureFailure.values.asNameMap()[error.code] ??
          ScreenCaptureFailure.failed;
    }
  }

  Future<void> _receive(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case ('opened', {'resume': final bool resume, 'open': true}):
        _reportOpening(resume: resume);
      case ('opened', {'open': false}):
        _events.add(const AssistantRequestedInApp());
      case ('closed', null):
        _openingReported = false;
        _events.add(const AssistantClosed());
      case ('tap', null):
        _events.add(const AssistantTapped());
      case ('dismissed', null):
        _events.add(const AssistantDismissed());
    }
  }

  void _reportOpening({required bool resume}) {
    _openingReported = true;
    _events.add(AssistantOpened(resume: resume));
  }

  Future<AssistantState> _invokeState(String method) async {
    final result = await _invoke(method);
    if (result case {
      'supported': final bool supported,
      'selected': final bool selected,
      'screenAccess': final String screenAccess && ('granted' || 'needed'),
      'microphone': final String microphone && ('granted' || 'needed'),
      'open': final bool open,
    }) {
      if (result['resume'] case final bool resume
          when open && !_openingReported) {
        _reportOpening(resume: resume);
      }
      return (
        supported: supported,
        selected: selected,
        screenAccess: screenAccess == 'granted',
        microphone: microphone == 'granted',
        open: open,
      );
    }
    throw AssistantFailure.failed;
  }

  Future<Object?> _invoke(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      throw AssistantFailure.unavailable;
    } on PlatformException catch (error) {
      throw error.code == 'unavailable'
          ? AssistantFailure.unavailable
          : AssistantFailure.failed;
    }
  }
}
