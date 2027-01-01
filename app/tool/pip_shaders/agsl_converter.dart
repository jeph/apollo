import 'agsl_source.dart';
import 'uniform_layout.dart';

/// The array in Flutter's shaders that has all uniforms.
const packedName = 'packedValues';

/// What `main` of Android's shaders is called in Flutter's.
const colorName = 'colorAt';
const outputName = 'fragColor';

/// Turns one file of Android's shader language into GLSL for Flutter. The
/// uniforms in it are left out, and read from their place in [layout].
String convertAgsl(AgslSource source, UniformLayout layout) =>
    _AgslConverter(source, layout).convert();

const _types = {
  'void': 'void',
  'bool': 'bool',
  'int': 'int',
  'float': 'float',
  'float2': 'vec2',
  'float3': 'vec3',
  'float4': 'vec4',
  'half': 'float',
  'half2': 'vec2',
  'half3': 'vec3',
  'half4': 'vec4',
  'float2x2': 'mat2',
  'float3x3': 'mat3',
};

/// All names of types in AGSL, which also knows those of GLSL.
final RegExp _typeName = RegExp(
  r'^((half|float|int|uint|short|ushort|bool)\d?(x\d)?'
  r'|[biu]?vec\d|mat\d(x\d)?|shader|colorFilter|blender|struct)$',
);

const _agslOnly = {
  'layout',
  'saturate',
  'unpremul',
  'toLinearSrgb',
  'fromLinearSrgb',
};

/// Names that GLSL or Flutter's shaders need for something else.
const Set<String> _taken = {
  packedName, colorName, outputName, 'FlutterFragCoord', //
  'active', 'asm', 'attribute', 'buffer', 'cast', 'centroid', 'class',
  'coherent', 'common', 'double', 'enum', 'extern', 'external', 'filter',
  'fixed', 'flat', 'goto', 'inline', 'input', 'interface', 'invariant',
  'isampler2D', 'long', 'namespace', 'noinline', 'noperspective', 'output',
  'partition', 'patch', 'precise', 'precision', 'public', 'readonly',
  'resource', 'restrict', 'sample', 'sampler', 'sampler2D', 'shared',
  'sizeof', 'smooth', 'static', 'subroutine', 'superp', 'template',
  'texture', 'this', 'typedef', 'union', 'unsigned', 'using', 'varying',
  'volatile', 'writeonly',
};

class _AgslConverter(final AgslSource source, final UniformLayout layout) {
  final _out = StringBuffer();

  /// Up to where the source has been copied.
  int _copied = 0;
  int _blocks = 0;
  int _brackets = 0;

  /// Variables with the name of a uniform, each with the block that it ends
  /// with. An inner one can hide an outer one, so a name can be here twice.
  final _hidden = <({String name, int block})>[];

  /// Where the indices into packed arrays end.
  final _indices = <int>[];

  /// The brackets around the declaration that goes on, if there is one.
  int? _declaring;

  /// A variable that only hides its uniform after its own first value.
  String? _nextHidden;

  String convert() {
    final declarations = {
      for (final uniform in source.uniforms) uniform.first: uniform,
    };
    for (var i = 0; i < source.tokens.length; i++) {
      if (declarations[i] case final uniform?) {
        _leaveOut(uniform);
        i = uniform.last;
        continue;
      }
      final token = source.tokens[i];
      if (token.isWord) {
        _convertWord(i);
      } else {
        _convertSymbol(token);
      }
    }
    _out.write(source.text.substring(_copied));
    return _out.toString();
  }

  void _leaveOut(UniformDeclaration uniform) {
    if (!layout.places.containsKey(uniform.name.text)) {
      source.fail(
        uniform.name,
        "uniform '${uniform.name.text}' has no place, because other shaders "
        "with the same values don't have it",
      );
    }
    final end = source.tokens[uniform.last].end;
    _replace(source.tokens[uniform.first].start, end, '');
    if (source.text.startsWith('\n', end)) _copied++;
  }

  void _convertSymbol(AgslToken token) {
    switch (token.text) {
      case '{':
        _blocks++;
      case '}':
        _blocks--;
        _hidden.removeWhere((variable) => variable.block > _blocks);
      case '(' || '[':
        _brackets++;
      case ')' || ']':
        if (_indices.lastOrNull == _brackets) {
          _indices.removeLast();
          _replace(token.start, token.start, ')');
        }
        if (_declaring == _brackets) _declaring = null;
        _brackets--;
      case ',' when _declaring == _brackets:
        _hideNext();
      case ';':
        _hideNext();
        _declaring = null;
        if (_blocks == 0) _hidden.clear();
    }
  }

  void _hideNext() {
    if (_nextHidden case final name?) {
      _hidden.add((name: name, block: _blocks));
    }
    _nextHidden = null;
  }

  void _convertWord(int i) {
    final token = source.tokens[i];
    final word = token.text;
    final before = i > 0 ? source.tokens[i - 1].text : '';
    final after = source.tokens.elementAtOrNull(i + 1)?.text;
    if (before == '.') return;
    if (_types[word] case final type?) return _rewrite(token, type);
    if (_typeName.hasMatch(word)) {
      source.fail(token, "type '$word' isn't supported");
    }
    if (_agslOnly.contains(word)) {
      source.fail(token, "'$word' isn't supported");
    }
    if (_taken.contains(word)) {
      source.fail(token, "'$word' means something else in Flutter's shaders");
    }
    if (word == 'main') return _rewrite(token, colorName);

    final isFirst = _types.containsKey(before);
    final isNext = before == ',' && _declaring == _brackets;
    if (isFirst || isNext) return _declare(token, isFunction: after == '(');
    if (_hidden.any((variable) => variable.name == word)) return;
    if (layout.places[word] case final place?) _read(token, place, after);
  }

  void _declare(AgslToken token, {required bool isFunction}) {
    final name = token.text;
    final isInBlock = _blocks > 0;
    final isInBrackets = _brackets > 0;
    final isParameter = isInBrackets && !isInBlock;
    if (!isParameter && !isFunction) _declaring = _brackets;
    if (!layout.places.containsKey(name)) return;
    if (isParameter) return _hidden.add((name: name, block: 1));
    if (isInBrackets || !isInBlock) {
      source.fail(
        token,
        "'$name' is also the name of a uniform, which is only supported for "
        'parameters and for variables in a function, but not in a for loop',
      );
    }
    _nextHidden = name;
  }

  void _read(AgslToken token, UniformPlace place, String? after) {
    final (:offset, :size, :count, :isArray) = place;
    final vector = offset ~/ UniformLayout.vector;
    if (isArray) {
      if (after != '[') {
        source.fail(token, "all of '${token.text}' at once isn't supported");
      }
      _indices.add(_brackets + 1);
      final bracket = source.text.indexOf('[', token.end);
      return _replace(token.start, bracket + 1, '$packedName[$vector + (');
    }
    final first = offset % UniformLayout.vector;
    final parts = 'xyzw'.substring(first, first + size);
    final groups = [
      for (var i = 0; i < count; i++)
        if (size == UniformLayout.vector)
          '$packedName[${vector + i}]'
        else
          '$packedName[${vector + i}].$parts',
    ];
    _rewrite(token, count == 1 ? groups.single : 'mat3(${groups.join(', ')})');
  }

  void _rewrite(AgslToken token, String text) =>
      _replace(token.start, token.end, text);

  void _replace(int start, int end, String text) {
    _out
      ..write(source.text.substring(_copied, start))
      ..write(text);
    _copied = end;
  }
}
