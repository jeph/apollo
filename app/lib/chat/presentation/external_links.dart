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

  static Future<void> open(BuildContext context, Uri? uri) async {
    if (uri != null) {
      final links = context.getInheritedWidgetOfExactType<ExternalLinks>()!;
      if (await links._tryLaunch(uri)) return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Could not open this link.')));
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
