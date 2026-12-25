part of 'generate_wire_types.dart';

String _models(_Json schema) {
  final definitions = schema[r'$defs']! as _Json;
  final output = StringBuffer()
    ..writeln('// Generated code. Do not edit manually.')
    ..writeln(
      '// Regenerate with `cd app && dart run tool/generate_wire_types.dart`.',
    )
    ..writeln("import 'dart:typed_data';");
  for (final entry in definitions.entries) {
    final model = entry.value! as _Json;
    final name = entry.key;
    output.writeln(switch (model) {
      {'type': 'string', 'enum': final List<Object?> values} => _enum(
        name,
        values.cast<String>(),
      ),
      {'type': 'object', 'properties': final _Json properties} => _object(
        name,
        model,
        properties,
      ),
      _ => throw FormatException('Unsupported wire definition $name'),
    });
  }
  return output.toString();
}

String _enum(String name, List<String> values) =>
    '''
enum $name {
  ${values.map((v) => "${v.toUpperCase()}('$v')").join(',')};

  const $name(this.value);
  final String value;
  String toJson() => value;
  factory $name.fromJson(Object? json) => switch(json) {
    ${values.map((v) => "'$v' => $name.${v.toUpperCase()},").join()}
    _ => throw const FormatException('Invalid $name'),
  };
}
''';

String _object(String name, _Json model, _Json properties) {
  final requiredKeys = model['required'] as List<Object?>? ?? const [];
  final fields = [
    for (final entry in properties.entries)
      _Field(
        entry.key,
        entry.value! as _Json,
        required: requiredKeys.contains(entry.key),
      ),
  ];
  final args = fields.map((field) => field.parameter).join();
  final strict = model['additionalProperties'] == false;
  final allowed = properties.keys.map((key) => "'$key'").join(',');
  final extra = fields.isEmpty
      ? 'json.isNotEmpty'
      : 'json.keys.any((key) => !const {$allowed}.contains(key))';
  final check = strict
      ? "if ($extra) throw const FormatException('Unexpected field in $name');"
      : '';
  return '''
final class $name {
  $name(${fields.isEmpty ? '' : '{$args}'});

  ${fields.map((f) => 'final ${f.type} ${f.name};').join('\n')}

  factory $name.fromJson(Map<String, dynamic> json) {
    $check
    return $name(${fields.map((f) => '${f.name}: ${f.decode},').join()});
  }

  Map<String, dynamic> toJson() => {
    ${fields.map((f) => f.encode).join('\n')}
  };
}
''';
}

final class _Field {
  new(this.key, this.schema, {required this.required});

  final String key;
  final _Json schema;
  final bool required;

  String get name => _camelCase(key);
  String get parameter => '${required ? 'required ' : ''}this.$name,';
  bool get nullable => !required || schema.containsKey('anyOf');
  _Json get shape => switch (schema['anyOf']) {
    null => schema,
    [final _Json inner, {'type': 'null'}] => inner,
    _ => throw FormatException('Unsupported union for $key'),
  };

  String get type => '${_type(shape)}${nullable ? '?' : ''}';

  String get decode {
    final source = "json['$key']";
    final value = _decode(shape, source);
    return nullable ? '$source == null ? null : $value' : value;
  }

  String get encode {
    final guard = switch (shape) {
      _ when required => '',
      {'type': 'array', 'minItems': 1} => 'if ($name?.isNotEmpty ?? false)',
      {'default': false} => 'if ($name == true)',
      _ => 'if ($name != null)',
    };
    return "$guard '$key': ${_encode(shape, name, nullable: nullable)},";
  }
}

String _type(_Json shape) => switch (shape) {
  {r'$ref': final String ref} => ref.split('/').last,
  {'type': 'array', 'items': final _Json items} => 'List<${_type(items)}>',
  {'type': 'boolean'} => 'bool',
  {'type': 'integer'} => 'int',
  {'type': 'string', 'format': 'binary'} => 'Uint8List',
  {'type': 'string'} => 'String',
  _ => throw FormatException('Unsupported wire field $shape'),
};

String _decode(_Json shape, String source) => switch (shape) {
  {r'$ref': _} => '${_type(shape)}.fromJson($source)',
  {'type': 'array', 'items': final _Json items} =>
    '[for (final item in $source as List<dynamic>) ${_decode(items, 'item')}]',
  _ => '$source as ${_type(shape)}',
};

String _encode(_Json shape, String source, {bool nullable = false}) {
  final access = nullable ? '?.' : '.';
  return switch (shape) {
    {r'$ref': _} => '$source${access}toJson()',
    {'type': 'array', 'items': {r'$ref': _}} =>
      '$source${access}map((item) => item.toJson()).toList(growable: false)',
    _ => source,
  };
}
