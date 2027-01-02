import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:flutter/services.dart';

final class const MacComputerApps(final MethodChannel _channel)
    implements ComputerApps {
  @override
  Future<List<ComputerApp>> installed() async => [
    for (final app in (await _call<List<Object?>>('installed'))!)
      _decodeApp(app),
  ];

  @override
  Future<void> open(ComputerApp app) async {
    if (app.isApollo) throw AppsFailure.failed;
    await _call<void>('open', app.id);
  }

  @override
  Future<void> openLink(String link) => _call<void>('openLink', _forMac(link));

  Future<T?> _call<T>(String command, [String? argument]) async {
    try {
      return await _channel.invokeMethod<T>(command, argument);
    } on PlatformException catch (error) {
      throw AppsFailure.values.asNameMap()[error.code] ?? AppsFailure.failed;
    }
  }
}

ComputerApp _decodeApp(Object? value) => switch (value) {
  {
    'id': final String id,
    'names': final List<Object?> names,
    'isApollo': final bool isApollo,
  } =>
    ComputerApp(id: id, names: names.cast(), isApollo: isApollo),
  _ => throw FormatException('Unexpected app', value),
};

/// No app on a Mac opens `geo` and `smsto` links, which mean the same as these.
String _forMac(String link) {
  final end = link.indexOf(':');
  final rest = link.substring(end + 1);
  return switch (link.substring(0, end)) {
    'geo' => _mapLink(rest),
    'smsto' => 'sms:$rest',
    _ => link,
  };
}

/// A `geo` link with a search has the place 0,0 if it means any place.
String _mapLink(String geo) {
  final [position, ...query] = geo.split('?');
  final place = position.split(';').first;
  final search = query
      .expand((part) => part.split('&'))
      .where((part) => part.startsWith('q=') && part.length > 2)
      .firstOrNull;
  if (search == null) return 'maps://?q=$place';
  return place == '0,0' ? 'maps://?$search' : 'maps://?$search&sll=$place';
}
