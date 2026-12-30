import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:flutter/services.dart';

final class MethodChannelAndroidControl(final MethodChannel _channel)
    implements AndroidControlPlatform {
  late final _changes = StreamController<void>.broadcast(
    onListen: () => _channel.setMethodCallHandler(_receive),
    onCancel: () => _channel.setMethodCallHandler(null),
  );

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<AndroidControlState> state() async {
    if (await _invoke('state') case {'enabled': final bool enabled}) {
      return (enabled: enabled);
    }
    throw const AndroidControlFailure(AndroidControlError.failed);
  }

  @override
  Future<void> openAccessibilitySettings() =>
      _invoke('openAccessibilitySettings');

  @override
  Future<void> openAppInfo() => _invoke('openAppInfo');

  @override
  Future<AndroidActionResult> perform(
    AndroidAction action, {
    required String task,
  }) async {
    final result = await _invoke('perform', {
      'task': task,
      ..._arguments(action),
    });
    if (result case {
      'app': final String? app,
      'target': final String? target,
      'elements': final String elements,
    }) {
      return (app: app, target: target, elements: elements);
    }
    throw const AndroidControlFailure(AndroidControlError.failed);
  }

  @override
  Future<ScreenDescription?> describe({required String task}) async =>
      switch (await _invoke('describe', {'task': task})) {
        null => null,
        {'app': final String? app, 'elements': final String elements} => (
          app: app,
          elements: elements,
        ),
        _ => throw const AndroidControlFailure(AndroidControlError.failed),
      };

  @override
  Future<void> end() => _invoke('end');

  Future<void> _receive(MethodCall call) async {
    if (call.method == 'changed') _changes.add(null);
  }

  Future<Object?> _invoke(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException catch (error) {
      throw _failure(error);
    }
  }
}

final Map<String, AndroidControlError> _errors = {
  for (final error in AndroidControlError.values) _wireName(error): error,
};

AndroidControlFailure _failure(PlatformException exception) {
  final error = _errors[exception.code] ?? AndroidControlError.failed;
  final details = exception.details;
  if (details is! Map<Object?, Object?>) return AndroidControlFailure(error);
  return AndroidControlFailure(
    error,
    detail: details['detail'] as String?,
    app: details['app'] as String?,
    elements: details['elements'] as String?,
  );
}

Map<String, Object?> _arguments(AndroidAction action) => switch (action) {
  OpenAppAction(:final app) => {'kind': 'open_app', 'app': app},
  OpenLinkAction(:final link) => {'kind': 'open_link', 'link': link},
  TapElementAction(:final element, :final gesture) => {
    'kind': 'tap',
    'element': element,
    'gesture': _wireName(gesture),
  },
  TapPointAction(:final point, :final gesture) => {
    'kind': 'tap',
    'x': point.x,
    'y': point.y,
    'gesture': _wireName(gesture),
  },
  TypeTextAction(:final text, :final element, :final replace, :final submit) =>
    {
      'kind': 'type',
      'text': text,
      'element': ?element,
      'replace': replace,
      'submit': submit,
    },
  ScrollAction(:final direction, :final element) => {
    'kind': 'scroll',
    'direction': _wireName(direction),
    'element': ?element,
  },
  SwipeAction(:final from, :final to, :final hold) => {
    'kind': 'swipe',
    'x': from.x,
    'y': from.y,
    'toX': to.x,
    'toY': to.y,
    'hold': hold,
  },
  PinchAction(
    :final element,
    :final point,
    :final scalePercent,
    :final rotation,
  ) =>
    {
      'kind': 'pinch',
      'element': ?element,
      'x': ?point?.x,
      'y': ?point?.y,
      'scalePercent': scalePercent,
      'rotation': rotation,
    },
  PressKeyAction(:final key) => {'kind': 'press_key', 'key': _wireName(key)},
  PerformElementAction(:final element, :final name, :final value) => {
    'kind': 'perform',
    'element': element,
    'name': name,
    'value': ?value,
  },
};

String _wireName(Enum value) => value.name.replaceAllMapped(
  RegExp('[A-Z]'),
  (letter) => '_${letter[0]!.toLowerCase()}',
);
