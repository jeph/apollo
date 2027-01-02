import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/pip_shaders/agsl_converter.dart';
import '../../tool/pip_shaders/agsl_source.dart';
import '../../tool/pip_shaders/pip_shaders.dart';
import '../../tool/pip_shaders/uniform_layout.dart';

AgslSource _source(String text) => AgslSource('raw/hat.agsl', text);

String _convert(String text) {
  final source = _source(text);
  return convertAgsl(source, UniformLayout.of([source]));
}

Matcher _failsWith(String message) => throwsA(
  isA<AgslException>().having((error) => '$error', 'message', message),
);

void main() {
  group('AGSL converter', () {
    test('should rename types and leave everything else as it is', () {
      expect(
        _convert('''
// Turns a float2 by an angle.
float2x2 turn(float a) {
    return float2x2(cos(a), -sin(a), sin(a), cos(a));
}
/* half4
   over several lines */
const float3 SUN = float3(-.4, 1e-3, 2.);
half4 slice(float3 p, out float index, inout float4 c) {
    float2 a = float2(0.0, 1.0), b = p.xy;
    b.xy = turn(0.5) * b;
    for (int i = 0; i < 7; i++) {
        if (i > 3 || b.x <= 0.0) break;
        index += i == 2 ? 1.0 : -1.0;
    }
    return half4(half3(c.rgb), half(1.0));
}
'''),
        '''
// Turns a float2 by an angle.
mat2 turn(float a) {
    return mat2(cos(a), -sin(a), sin(a), cos(a));
}
/* half4
   over several lines */
const vec3 SUN = vec3(-.4, 1e-3, 2.);
vec4 slice(vec3 p, out float index, inout vec4 c) {
    vec2 a = vec2(0.0, 1.0), b = p.xy;
    b.xy = turn(0.5) * b;
    for (int i = 0; i < 7; i++) {
        if (i > 3 || b.x <= 0.0) break;
        index += i == 2 ? 1.0 : -1.0;
    }
    return vec4(vec3(c.rgb), float(1.0));
}
''',
      );
    });

    test('should turn main into a function that returns the colour', () {
      expect(
        _convert('half4 main(float2 position) { return half4(1.0); }'),
        'vec4 colorAt(vec2 position) { return vec4(1.0); }',
      );
    });

    test('should read packed uniforms instead of declaring them', () {
      expect(
        _convert('''
uniform float3x3 turned;
uniform float2 middle;
// How large it is.
uniform float radius;
uniform float4 tint;
float3 at(float2 p) {
    float3x3 m =
        turned;
    float2 q = (p - middle) / radius;
    return m * float3(q, middle.x) * tint.a;
}
'''),
        '''
// How large it is.
vec3 at(vec2 p) {
    mat3 m =
        mat3(packedValues[0].xyz, packedValues[1].xyz, packedValues[2].xyz);
    vec2 q = (p - packedValues[3].xy) / packedValues[0].w;
    return m * vec3(q, packedValues[3].xy.x) * packedValues[4].a;
}
''',
      );
    });

    test('should move the index into a packed array', () {
      expect(
        _convert('''
uniform float radius;
uniform float4 joints[9];
uniform float4 ways[9];
float4 f(int i) {
    float4 a = joints[i + 1] * joints[8];
    return a * ways[i > 2 ? 0 : int(joints[i].x)];
}
'''),
        '''
vec4 f(int i) {
    vec4 a = packedValues[1 + (i + 1)] * packedValues[1 + (8)];
    return a * packedValues[10 + (i > 2 ? 0 : int(packedValues[1 + (i)].x))];
}
''',
      );
    });

    test('should leave a parameter alone that hides a uniform', () {
      expect(
        _convert('''
uniform float light;
float early(float light);
float a(float2 p, float light) { return light; }
float b(float2 p) { return light; }
'''),
        '''
float early(float light);
float a(vec2 p, float light) { return light; }
float b(vec2 p) { return packedValues[0].x; }
''',
      );
    });

    test('should leave a variable alone from where it hides a uniform on', () {
      expect(
        _convert('''
uniform float light;
uniform float edge;
float f(float2 p) {
    float a = light,
        edge = max(edge, light),
        b = edge;
    if (a > 0.0) {
        float light = light * 2.0;
        a += light;
    }
    return a + edge;
}
float g() { return light + edge; }
'''),
        '''
float f(vec2 p) {
    float a = packedValues[0].x,
        edge = max(packedValues[0].y, packedValues[0].x),
        b = edge;
    if (a > 0.0) {
        float light = packedValues[0].x * 2.0;
        a += light;
    }
    return a + edge;
}
float g() { return packedValues[0].x + packedValues[0].y; }
''',
      );
    });

    test('should keep a uniform hidden after an inner variable ends', () {
      expect(
        _convert('''
uniform float light;
float f(float light) {
    if (light > 0.0) {
        float light = light * 2.0;
        light += 1.0;
    }
    return light;
}
float g() {
    float light = light;
    for (int i = 0; i < 3; i++) {
        float light = 1.0;
    }
    return light;
}
'''),
        '''
float f(float light) {
    if (light > 0.0) {
        float light = light * 2.0;
        light += 1.0;
    }
    return light;
}
float g() {
    float light = packedValues[0].x;
    for (int i = 0; i < 3; i++) {
        float light = 1.0;
    }
    return light;
}
''',
      );
    });

    test(
      'should leave a part of a vector alone that is named as a uniform',
      () {
        expect(
          _convert('uniform float x;\nfloat f(float2 p) { return p.x * x; }'),
          'float f(vec2 p) { return p.x * packedValues[0].x; }',
        );
      },
    );

    for (final (construct, text, problem) in [
      ('a child shader', 'uniform shader art;', "a uniform of type 'shader' "),
      (
        'another matrix',
        'uniform float4x4 m;',
        "a uniform of type 'float4x4' ",
      ),
      ('a uniform int', 'uniform int n;', "a uniform of type 'int' "),
      ('another array', 'uniform float3 a[2];', "an array of type 'float3' "),
      ('an unknown type', 'short s = 1;', "type 'short' "),
      ('a GLSL type', 'vec2 a;', "type 'vec2' "),
      ('a struct', 'struct Ball { float r; };', "type 'struct' "),
      ('a colour function', 'half4 c = unpremul(d);', "'unpremul' "),
      (
        'all of an array at once',
        'uniform float4 a[2]; float4 b[2] = a;',
        "all of 'a' at once ",
      ),
      ('a directive', '#define A 1', "'#' "),
    ]) {
      test('should refuse $construct with the file and the line', () {
        expect(
          () => _convert('// First line.\n/* Second\nand third. */\n$text'),
          _failsWith("raw/hat.agsl:4: ${problem}isn't supported"),
        );
      });
    }

    for (final name in ['sample', 'packedValues', 'colorAt', 'fragColor']) {
      test("should refuse the name '$name'", () {
        expect(
          () => _convert('\nfloat f(float $name) { return 1.0; }'),
          _failsWith(
            "raw/hat.agsl:2: '$name' means something else in Flutter's shaders",
          ),
        );
      });
    }

    for (final (place, text) in [
      ('a constant', 'const float light = 1.0;'),
      ('a second constant', 'const float a = 1.0, light = 2.0;'),
      ('a function', 'float light(float a) { return a; }'),
      ('a loop', 'void f() { for (int light = 0; light < 2; light++) {} }'),
    ]) {
      test('should refuse the name of a uniform for $place', () {
        expect(
          () => _convert('uniform float light;\n$text'),
          _failsWith(
            "raw/hat.agsl:2: 'light' is also the name of a uniform, which is "
            'only supported for parameters and for variables in a function, '
            'but not in a for loop',
          ),
        );
      });
    }

    for (final text in [
      'uniform float a, b;',
      'uniform float4 a[COUNT];',
      'uniform a;',
    ]) {
      test("should refuse the declaration '$text'", () {
        expect(
          () => _convert(text),
          _failsWith(
            "raw/hat.agsl:1: only 'uniform type name;' and "
            "'uniform type name[number];' are supported",
          ),
        );
      });
    }

    test('should refuse a uniform that the layout has no place for', () {
      expect(
        () => convertAgsl(
          _source('\n\nuniform float sparkle;'),
          UniformLayout.of([_source('uniform float shine;')]),
        ),
        _failsWith(
          "raw/hat.agsl:3: uniform 'sparkle' has no place, because other "
          "shaders with the same values don't have it",
        ),
      );
    });
  });

  group('Uniform layout', () {
    test('should fill the gaps without splitting a value', () {
      final layout = UniformLayout.of([
        _source('uniform float3x3 turned; uniform float3 low;'),
        _source('uniform float2 a; uniform float4 joints[3]; uniform float b;'),
        _source('uniform float2 c; uniform float3 high; uniform float4 d;'),
      ]);

      expect(layout.places, {
        'turned': (offset: 0, size: 3, count: 3, isArray: false),
        'low': (offset: 12, size: 3, count: 1, isArray: false),
        'a': (offset: 16, size: 2, count: 1, isArray: false),
        'joints': (offset: 20, size: 4, count: 3, isArray: true),
        'b': (offset: 3, size: 1, count: 1, isArray: false),
        'c': (offset: 18, size: 2, count: 1, isArray: false),
        'high': (offset: 32, size: 3, count: 1, isArray: false),
        'd': (offset: 36, size: 4, count: 1, isArray: false),
      });
      expect(layout.vectors, 10);
    });

    test('should refuse a uniform that two files declare', () {
      expect(
        () => UniformLayout.of([
          _source('uniform float a;'),
          _source('\nuniform float a;'),
        ]),
        _failsWith(
          "raw/hat.agsl:2: uniform 'a' is declared twice, so move it to a "
          'file that all of these shaders share',
        ),
      );
    });
  });

  group("Pip's shaders", () {
    final small = {
      for (final MapEntry(key: name, value: text) in {
        'shader_tools': 'float half_(float a) { return 0.5 * a; }',
        'assistant_pip': 'uniform float side;',
        'pip_back': 'half4 main(float2 p) { return half4(side); }',
        'pip_front': 'half4 main(float2 p) { return half4(half_(side)); }',
        'pip_whole': 'half4 main(float2 p) { return half4(1.0); }',
        'hat_shapes': 'uniform float3x3 hatTurn; uniform float radius;',
        'hat_cap': 'float hat(float3 p) { return radius; }',
        'hat_light': 'uniform float2 stretch;',
        'hat_draw': 'uniform float glass;\nhalf4 main(float2 p) {}',
        'hat_shade': 'half4 main(float2 p) {}',
      }.entries)
        name: AgslSource('raw/$name.agsl', text),
    };

    test('should put a shader together in the order that Android does', () {
      final shader = generatePipShaders(small, [
        'cap',
      ]).shaders['hat_cap_shade.frag']!;

      expect(shader.replaceFirst(RegExp('[0-9a-f]{64}'), '<checksum>'), '''
#version 460 core
// Generated by app/tool/generate_pip_shaders.dart from Android's shaders.
// Checksum of the included files: <checksum>

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec4 packedValues[4];
out vec4 fragColor;

#include "shader_tools.glsl"
#include "hat_shapes.glsl"
#include "hat_cap.glsl"
#include "hat_light.glsl"
#include "hat_shade.glsl"

void main() {
    fragColor = colorAt(FlutterFragCoord().xy);
}
''');
    });

    test('should change exactly the shaders that include a changed file', () {
      final before = generatePipShaders(small, ['cap']).shaders;
      final after = generatePipShaders(
        {
          ...small,
          'hat_light': AgslSource(
            'raw/hat_light.agsl',
            'uniform float2 stretch;\nconst float GLOW = 0.5;',
          ),
        },
        ['cap'],
      ).shaders;

      expect(
        [
          for (final name in before.keys)
            if (before[name] != after[name]) name,
        ],
        ['hat_light.glsl', 'hat_cap_draw.frag', 'hat_cap_shade.frag'],
      );
    });

    test('should tell Kotlin where every value goes', () {
      final kotlin = generatePipShaders(small, ['cap']).kotlin;

      expect(kotlin.substring(kotlin.indexOf('enum class HatUniform')), '''
enum class HatUniform(
    override val key: String,
    override val offset: Int,
    override val size: Int,
    override val count: Int
) : Uniform {
    HAT_TURN("hatTurn", offset = 0, size = 3, count = 3),
    RADIUS("radius", offset = 3, size = 1, count = 1),
    STRETCH("stretch", offset = 12, size = 2, count = 1),
    GLASS("glass", offset = 7, size = 1, count = 1);

    companion object {
        /** The length of the array that Flutter's shaders read. */
        const val FLOATS = 16
    }
}
''');
    });

    test('should refuse values in the tools that Pip and his hats share', () {
      expect(
        () => generatePipShaders(
          {
            ...small,
            'shader_tools': AgslSource('tools.agsl', 'uniform float side;'),
          },
          ['cap'],
        ),
        _failsWith(
          "tools.agsl:1: uniform 'side' has no place, because other shaders "
          "with the same values don't have it",
        ),
      );
    });

    test('should list the hats in the order that Kotlin has', () {
      expect(
        writeDartHats(
          readPipHats(
            '''
enum class PipHat(val fit: HatFit) {
    CAP(
        HatFit(
            box = HatBox(x = -0.96f..0.96f)
        )
    ),
    BEANIE(HatFit())
}
''',
            ['shader_tools', 'hat_shapes', 'hat_draw', 'hat_beanie', 'hat_cap'],
          ),
        ),
        '''
// Generated by app/tool/generate_pip_shaders.dart from Kotlin's PipHat.

/// What Pip can wear. The `PipHat` that draws them has the same names.
enum PipHat {
  none,
  cap,
  beanie,
}
''',
      );
    });

    test('should refuse a hat without a shader and a shader without one', () {
      expect(
        () => readPipHats('    CAP(\n    FEZ(\n', ['hat_cap', 'hat_bow']),
        throwsA(
          isA<PipHatException>().having(
            (error) => error.message,
            'message',
            "hat 'fez' has no shader hat_fez.agsl\n"
                "shader hat_bow.agsl has no hat in Kotlin's PipHat",
          ),
        ),
      );
    });

    test('should replace the shaders in pubspec.yaml and nothing else', () {
      expect(
        listShaders(
          '''
flutter:
  assets:
    - LICENSE
  shaders:
    - path: shaders/pip/old.frag
      platforms: [macos, windows]
  fonts:
    - family: Geist Mono
''',
          ['shaders/pip/pip_back.frag', 'shaders/pip/hat_cap_draw.frag'],
        ),
        '''
flutter:
  assets:
    - LICENSE
  shaders:
    - path: shaders/pip/pip_back.frag
      platforms: [macos, windows]
    - path: shaders/pip/hat_cap_draw.frag
      platforms: [macos, windows]
  fonts:
    - family: Geist Mono
''',
      );
    });

    test('should be generated again after a change in Android', () async {
      final result = await Process.run('dart', [
        'run',
        'tool/generate_pip_shaders.dart',
        '--check',
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
    });
  });
}
