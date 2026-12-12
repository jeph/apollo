import 'dart:io';

const _quicktypePackage = 'quicktype@26.0.0';
const _topLevelType = 'ApolloWireSchema';
const _defaultSchemaPath = '../schema/wire_schema.json';
const _defaultOutputPath = 'lib/rpc/data/wire_types.g.dart';

Future<void> main(List<String> args) async {
  final checkOnly = args.contains('--check');
  final schemaPath = _optionValue(args, '--schema') ?? _defaultSchemaPath;
  final outputPath = _optionValue(args, '--output') ?? _defaultOutputPath;

  final schemaFile = File(schemaPath);
  if (!schemaFile.existsSync()) {
    stderr.writeln('Wire schema file not found: $schemaPath');
    exitCode = 1;
    return;
  }

  final generated = await _generateFormattedDart(schemaFile.path);
  final outputFile = File(outputPath);

  if (checkOnly) {
    exitCode = await _checkSync(
      outputFile: outputFile,
      expectedContent: generated,
      schemaPath: schemaPath,
    );
    return;
  }

  outputFile.parent.createSync(recursive: true);
  await outputFile.writeAsString(generated);
  stdout.writeln('Generated $outputPath from $schemaPath.');
}

Future<int> _checkSync({
  required File outputFile,
  required String expectedContent,
  required String schemaPath,
}) async {
  if (!outputFile.existsSync()) {
    stderr.writeln(
      'Generated wire types file missing at ${outputFile.path}. '
      'Run `dart run tool/generate_wire_types.dart` to generate it.',
    );
    return 1;
  }
  final current = await outputFile.readAsString();
  if (current != expectedContent) {
    stderr.writeln(
      'Generated wire types at ${outputFile.path} are out of date with '
      '$schemaPath. Run `dart run tool/generate_wire_types.dart` to regenerate.',
    );
    return 1;
  }
  stdout.writeln('Wire types are in sync with $schemaPath.');
  return 0;
}

String? _optionValue(List<String> args, String flag) {
  final index = args.indexOf(flag);
  if (index == -1 || index + 1 >= args.length) {
    return null;
  }
  return args[index + 1];
}

Future<String> _generateFormattedDart(String schemaPath) async {
  final tempDir = await Directory.systemTemp.createTemp('apollo_wire_codegen_');
  try {
    final tempFile = File('${tempDir.path}/wire_types.g.dart');
    await _runCommand('pnpm', [
      'dlx',
      _quicktypePackage,
      '--src-lang',
      'schema',
      '--lang',
      'dart',
      '--final-props',
      '--top-level',
      _topLevelType,
      '--out',
      tempFile.path,
      schemaPath,
    ]);
    await _runCommand('dart', ['format', tempFile.path]);
    return await tempFile.readAsString();
  } finally {
    await tempDir.delete(recursive: true);
  }
}

Future<void> _runCommand(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    throw ProcessException(
      executable,
      arguments,
      '${result.stdout}\n${result.stderr}',
      result.exitCode,
    );
  }
}
