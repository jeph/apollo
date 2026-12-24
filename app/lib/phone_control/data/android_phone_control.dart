import 'dart:async';

import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:flutter/services.dart';

final class AndroidPhoneControl implements PhoneControlPlatform {
  new(this._channel);

  final MethodChannel _channel;
  late final _changes = StreamController<void>.broadcast(
    onListen: () => _channel.setMethodCallHandler(_receive),
    onCancel: () => _channel.setMethodCallHandler(null),
  );

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<PhoneControlState> state() async {
    try {
      final result = await _channel.invokeMethod<Object?>('state');
      if (result case {
        'supported': final bool supported,
        'enabled': final bool enabled,
      }) {
        return (supported: supported, enabled: enabled);
      }
      throw const PhoneControlFailure(PhoneControlError.failed);
    } on MissingPluginException {
      return (supported: false, enabled: false);
    } on PlatformException catch (error) {
      throw _failure(error);
    }
  }

  @override
  Future<void> openAccessibilitySettings() =>
      _invoke('openAccessibilitySettings');

  @override
  Future<void> openAppInfo() => _invoke('openAppInfo');

  @override
  Future<PhoneActionResult> perform(
    PhoneAction action, {
    required String task,
    required bool confirmSensitive,
  }) async {
    final result = await _invoke('perform', {
      'task': task,
      'confirmSensitive': confirmSensitive,
      ..._arguments(action),
    });
    if (result case {
      'app': final String? app,
      'target': final String? target,
      'elements': final String? elements,
    }) {
      return (app: app, target: target, elements: elements);
    }
    throw const PhoneControlFailure(PhoneControlError.failed);
  }

  @override
  Future<ScreenDescription?> describe({required String task}) async =>
      switch (await _invoke('describe', {'task': task})) {
        null => null,
        {'app': final String? app, 'elements': final String elements} => (
          app: app,
          elements: elements,
        ),
        _ => throw const PhoneControlFailure(PhoneControlError.failed),
      };

  @override
  Future<void> end() => _invoke('end');

  @override
  Future<List<AllowedApp>> allowedApps() async {
    final result = await _invoke('allowedApps');
    if (result is! List<Object?>) {
      throw const PhoneControlFailure(PhoneControlError.failed);
    }
    return [for (final app in result) _allowedApp(app)];
  }

  @override
  Future<void> forgetApp(String package) =>
      _invoke('forgetApp', {'package': package});

  Future<void> _receive(MethodCall call) async {
    if (call.method == 'changed') _changes.add(null);
  }

  Future<Object?> _invoke(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw const PhoneControlFailure(PhoneControlError.failed);
    } on PlatformException catch (error) {
      throw _failure(error);
    }
  }
}

final Map<String, PhoneControlError> _errors = {
  for (final error in PhoneControlError.values) _wireName(error): error,
};

PhoneControlFailure _failure(PlatformException exception) {
  final error = _errors[exception.code] ?? PhoneControlError.failed;
  final details = exception.details;
  if (details is! Map<Object?, Object?>) return PhoneControlFailure(error);
  return PhoneControlFailure(
    error,
    detail: details['detail'] as String?,
    app: details['app'] as String?,
    elements: details['elements'] as String?,
  );
}

AllowedApp _allowedApp(Object? app) => switch (app) {
  {'package': final String package, 'label': final String label} => (
    package: package,
    label: label,
  ),
  _ => throw const PhoneControlFailure(PhoneControlError.failed),
};

Map<String, Object?> _arguments(PhoneAction action) => switch (action) {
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
