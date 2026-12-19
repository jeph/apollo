import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ExternalLinks extends InheritedWidget {
  const new({required this.launch, required super.child, super.key});

  final Future<bool> Function(Uri) launch;

  static Uri? destination(String? href) {
    if (href == null) return null;
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return null;
    return switch (uri.scheme) {
      'http' || 'https' when uri.host.isNotEmpty => uri,
      'mailto' when uri.path.isNotEmpty => uri,
      _ => null,
    };
  }

  static final _windowsPath = RegExp(
    r'^[a-z]:([\\/]|%5c)',
    caseSensitive: false,
  );
  static final _fileWithLineNumber = RegExp(r'^[^/:]+\.[^/:]+:\d');

  static bool _pointsToHostFile(String href) {
    if (_windowsPath.hasMatch(href) || _fileWithLineNumber.hasMatch(href)) {
      return true;
    }
    final uri = Uri.tryParse(href);
    if (uri == null) return false;
    return uri.scheme == 'file' || (uri.scheme.isEmpty && uri.path.isNotEmpty);
  }

  static Future<void> openHref(BuildContext context, String? href) async {
    final link = href?.trim() ?? '';
    if (_pointsToHostFile(link)) {
      _notify(
        context,
        'This file is on the computer running Hermes. Ask Hermes to send it.',
      );
      return;
    }
    await open(context, destination(link));
  }

  static Future<void> open(BuildContext context, Uri? uri) async {
    if (uri != null) {
      final links = context.getInheritedWidgetOfExactType<ExternalLinks>()!;
      if (await links._tryLaunch(uri)) return;
    }
    if (!context.mounted) return;
    _notify(context, 'Could not open this link.');
  }

  static void _notify(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _tryLaunch(Uri uri) async {
    try {
      return await launch(uri);
    } on PlatformException {
      return false;
    }
  }

  @override
  bool updateShouldNotify(ExternalLinks oldWidget) =>
      launch != oldWidget.launch;
}
