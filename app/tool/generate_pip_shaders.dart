import 'dart:io';

import 'pip_shaders/agsl_source.dart';
import 'pip_shaders/pip_shaders.dart';

const _sources = 'android/app/src/main/res/raw';
const _ending = '.agsl';
const _shaders = 'shaders/pip';
const _pubspec = 'pubspec.yaml';
const _kotlin =
    'shared/src/commonMain/kotlin/io/jeph/apollo/assistant/orb/pip/'
    'PipUniforms.kt';

/// Turns Android's shaders for Pip and his hats into Flutter's. With `--check`,
/// only tells whether that has to be done again.
void main(List<String> args) {
  try {
    final expected = _generate();
    final current = _read(expected.keys);
    final outdated = [
      for (final path in {...expected.keys, ...current.keys})
        if (expected[path] != current[path]) path,
    ];
    if (!args.contains('--check')) return _write(expected, outdated);
    if (outdated.isEmpty) return;
    stderr.writeln(
      'These files no longer match $_sources. '
      'Run `dart run tool/generate_pip_shaders.dart` in app/:\n'
      '${outdated.join('\n')}',
    );
  } on AgslException catch (error) {
    stderr.writeln(error);
  }
  exitCode = 1;
}

/// All generated files by their paths.
Map<String, String> _generate() {
  final (:shaders, :kotlin) = generatePipShaders(
    readAgslSources(Directory(_sources)),
  );
  final files = {
    for (final MapEntry(key: name, value: text) in shaders.entries)
      '$_shaders/$name': text,
  };
  return {
    ...files,
    _kotlin: kotlin,
    _pubspec: listShaders(
      File(_pubspec).readAsStringSync(),
      files.keys.where((path) => path.endsWith('.frag')),
    ),
  };
}

/// What [paths] and everything else among the shaders have in them now.
Map<String, String> _read(Iterable<String> paths) {
  final folder = Directory(_shaders);
  return {
    for (final file in {
      ...paths,
      if (folder.existsSync())
        for (final file in folder.listSync().whereType<File>())
          '$_shaders/${file.uri.pathSegments.last}',
    }.map(File.new))
      if (file.existsSync()) file.path: file.readAsStringSync(),
  };
}

void _write(Map<String, String> files, List<String> outdated) {
  Directory(_shaders).createSync(recursive: true);
  for (final path in outdated) {
    final file = File(path);
    if (files[path] case final text?) {
      file.writeAsStringSync(text);
    } else {
      file.deleteSync();
    }
  }
  stdout.writeln(
    'Changed ${outdated.length} of ${files.length} files '
    'generated from $_sources.',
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
