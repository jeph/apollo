import 'dart:convert';
import 'dart:io';

part 'wire_models.dart';

const _schemaPath = '../schema/wire_schema.json';
const _outputPath = 'lib/rpc/data/wire_types.g.dart';

Future<void> main(List<String> args) async {
  final checkOnly = args.contains('--check');

  if (!File(_schemaPath).existsSync()) {
    stderr.writeln('Wire schema file not found: $_schemaPath');
    exitCode = 1;
    return;
  }

  final generated = await _generateFormattedDart(_schemaPath);
  final outputFile = File(_outputPath);

  if (checkOnly) {
    exitCode = await _checkSync(
      outputFile: outputFile,
      expectedContent: generated,
    );
    return;
  }

  outputFile.parent.createSync(recursive: true);
  await outputFile.writeAsString(generated);
  stdout.writeln('Generated $_outputPath from $_schemaPath.');
}

Future<int> _checkSync({
  required File outputFile,
  required String expectedContent,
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
      '$_schemaPath. Run `dart run tool/generate_wire_types.dart` to '
      'regenerate.',
    );
    return 1;
  }
  stdout.writeln('Wire types are in sync with $_schemaPath.');
  return 0;
}

Future<String> _generateFormattedDart(String schemaPath) async {
  final tempDir = await Directory.systemTemp.createTemp('apollo_wire_codegen_');
  try {
    final tempFile = File('${tempDir.path}/wire_types.g.dart');
    final schema = jsonDecode(await File(schemaPath).readAsString()) as _Json;
    await tempFile.writeAsString('${_models(schema)}${_bindings(schema)}');
    await _runCommand('dart', ['format', tempFile.path]);
    return await tempFile.readAsString();
  } finally {
    await tempDir.delete(recursive: true);
  }
}

typedef _Json = Map<String, Object?>;

String _pascalCase(String name) => name
    .split('_')
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join();

String _camelCase(String name) =>
    '${name[0].toLowerCase()}${_pascalCase(name).substring(1)}';

String _bindings(_Json schema) {
  final rpc = schema['x-rpc']! as _Json;
  final methods = rpc['methods']! as _Json;
  final notifications = rpc['notifications']! as _Json;
  final events = rpc['events']! as _Json;
  final errors = rpc['errors']! as _Json;
  final dictionary = jsonEncode(rpc['compression_dictionary']! as String);
  final output = StringBuffer()
    ..writeln()
    ..writeln(
      'const rpcCompressionDictionary = '
      '${dictionary.replaceAll(r'$', r'\$')};',
    );

  void constants(String prefix, Iterable<String> names) {
    for (final name in names) {
      output.writeln("const $prefix${_pascalCase(name)} = '$name';");
    }
    output.writeln();
  }

  constants('rpcMethod', [...methods.keys, ...notifications.keys]);
  constants('rpcEvent', events.keys);
  constants('rpcReason', errors.keys);
  for (final entry in errors.entries) {
    output.writeln(
      'const rpcError${_pascalCase(entry.key)} = ${entry.value! as int};',
    );
  }

  output.writeln('''
final class WireRequest<T> {
  const new _(this.method, this.params, this.decode);

  final String method;
  final Map<String, dynamic> params;
  final T Function(Map<String, dynamic>) decode;

  WireRequest<R> map<R>(R Function(T) convert) =>
      WireRequest._(method, params, (json) => convert(decode(json)));
''');
  for (final entry in methods.entries) {
    final method = entry.value! as _Json;
    final params = method['params']! as String;
    final result = method['result']! as String;
    output.writeln('''
  static WireRequest<$result> ${_camelCase(entry.key)}($params params) =>
      WireRequest._(
        rpcMethod${_pascalCase(entry.key)},
        params.toJson(),
        $result.fromJson,
      );
''');
  }
  output.writeln('''
}

final class WireNotification {
  const new _(this.method, this.params);

  final String method;
  final Map<String, dynamic> params;
''');
  for (final entry in notifications.entries) {
    output.writeln('''
  factory ${_camelCase(entry.key)}(${entry.value} params) =>
      WireNotification._(rpcMethod${_pascalCase(entry.key)}, params.toJson());
''');
  }
  output.writeln('''
}

T? dispatchWireEvent<T>(String method, Map<String, dynamic>? json, {
''');
  for (final entry in events.entries) {
    output.writeln(
      'required T Function(${entry.value}) ${_camelCase(entry.key)},',
    );
  }
  output.writeln('''
}) => switch (method) {
''');
  for (final entry in events.entries) {
    output.writeln(
      'rpcEvent${_pascalCase(entry.key)} => '
      'json == null ? null : '
      '${_camelCase(entry.key)}(${entry.value}.fromJson(json)),',
    );
  }
  output.writeln('''
  _ => null,
};
''');
  return output.toString();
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
