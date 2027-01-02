import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

/// An app for `flutter build -t` that draws with every shader of Pip and prints
/// how long each takes. Only the first draw makes the graphics driver compile,
/// so neither Flutter's compiler nor loading a shader notices one that fails.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = File(Platform.resolvedExecutable).parent.path;
  final assets = Platform.isMacOS
      ? '$app/../Frameworks/App.framework/Resources/flutter_assets'
      : '$app/data/flutter_assets';
  final names = [
    for (final file in Directory('$assets/shaders/pip').listSync())
      file.uri.pathSegments.last,
  ]..sort();
  var failed = 0;
  for (final name in names) {
    try {
      final program = await FragmentProgram.fromAsset('shaders/pip/$name');
      final paint = Paint()
        ..shader = program.fragmentShader()
        ..isAntiAlias = false;
      final firstMs = await _draw(paint);
      final secondMs = await _draw(paint);
      stdout.writeln(
        jsonEncode({'shader': name, 'firstMs': firstMs, 'secondMs': secondMs}),
      );
    } on Object catch (error) {
      failed++;
      stdout.writeln(jsonEncode({'shader': name, 'error': '$error'}));
    }
  }
  stdout.writeln(jsonEncode({'shaders': names.length, 'failed': failed}));
  await stdout.flush();
  exit(failed == 0 && names.isNotEmpty ? 0 : 1);
}

Future<int> _draw(Paint paint) async {
  final watch = Stopwatch()..start();
  final recorder = PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 64, 64), paint);
  final image = await recorder.endRecording().toImage(64, 64);
  // Waits until the picture is really drawn.
  await image.toByteData();
  image.dispose();
  return watch.elapsedMilliseconds;
}
