import 'dart:io';

import 'pip_shaders/agsl_source.dart';
import 'pip_shaders/pip_shaders.dart';

const _sources = 'android/app/src/main/res/raw';
const _ending = '.agsl';

/// Turns Android's shaders for Pip and his hats into Flutter's.
void main(List<String> args) {
  if (args case [final shaders, final kotlin]) {
    try {
      _generate(Directory(shaders), File(kotlin));
    } on AgslException catch (error) {
      stderr.writeln(error);
      exitCode = 1;
    }
    return;
  }
  stderr.writeln(
    'Usage: dart run tool/generate_pip_shaders.dart '
    '<folder for the shaders> <Kotlin file>',
  );
  exitCode = 64;
}

void _generate(Directory folder, File kotlin) {
  final generated = generatePipShaders(readAgslSources(Directory(_sources)));
  folder.createSync(recursive: true);
  for (final MapEntry(key: name, value: text) in generated.shaders.entries) {
    File('${folder.path}/$name').writeAsStringSync(text);
  }
  kotlin.parent.createSync(recursive: true);
  kotlin.writeAsStringSync(generated.kotlin);
  stdout.writeln(
    'Generated ${generated.shaders.length} files in ${folder.path} '
    'and ${kotlin.path} from $_sources.',
  );
}

/// The shaders in [folder] by their names without the ending.
Map<String, AgslSource> readAgslSources(Directory folder) {
  final files =
      folder
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith(_ending))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return {
    for (final file in files)
      file.uri.pathSegments.last.replaceFirst(_ending, ''): AgslSource(
        file.path,
        file.readAsStringSync(),
      ),
  };
}
