@TestOn('mac-os || windows')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter_test/flutter_test.dart';

@Native<Pointer<Void> Function(Pointer<Uint16>, Int32)>(
  symbol: 'apollo_echo_create',
  assetId: apolloShared,
  isLeaf: true,
)
external Pointer<Void> _create(Pointer<Uint16> text, int length);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_echo_text',
  assetId: apolloShared,
  isLeaf: true,
)
external int _text(Pointer<Void> echo, Pointer<Uint16> into, int room);

@Native<Int32 Function(Pointer<Void>, Float, Pointer<Float>, Int32)>(
  symbol: 'apollo_echo_numbers',
  assetId: apolloShared,
  isLeaf: true,
)
external int _numbers(
  Pointer<Void> echo,
  double value,
  Pointer<Float> into,
  int room,
);

final class _Echo extends KotlinObject {
  new([String text = 'Pip']) : this._(kotlinText(text));

  new _(Uint16List text) : super(() => _create(text.address, text.length));

  String get text =>
      readKotlinText((into) => _text(handle, into.address, into.length));

  int numbers(double value, Float32List into) =>
      callKotlin(() => _numbers(handle, value, into.address, into.length));
}

void main() {
  for (final text in ['', 'Pip’s hat 🎩\u0000é', 'long 🎩' * 1000]) {
    test('should carry ${text.length} characters to Kotlin and back', () {
      final echo = _Echo(text);
      addTearDown(echo.close);

      expect(echo.text, text);
    });
  }

  test('should copy numbers into a list only if they fit', () {
    final echo = _Echo();
    addTearDown(echo.close);
    final roomy = Float32List(4)..[3] = 7;
    final tight = Float32List(2);

    expect(echo.numbers(1.5, roomy), 3);
    expect(roomy, [0, 1.5, 3, 7]);
    expect(echo.numbers(1.5, tight), 3);
    expect(tight, [0, 0]);
  });

  test('should throw a mistake in Kotlin and go on afterwards', () {
    final echo = _Echo('Hat');
    addTearDown(echo.close);
    final into = Float32List(3);

    expect(
      () => echo.numbers(double.nan, into),
      throwsA(
        isA<KotlinError>().having(
          (error) => error.message,
          'message',
          contains("“Hat” can't echo NaN"),
        ),
      ),
    );
    expect(echo.numbers(1, into), 3);
  });

  test('should keep objects apart', () {
    final first = _Echo('first');
    final second = _Echo('second');
    addTearDown(second.close);
    first.close();

    expect(second.text, 'second');
  });

  test('should refuse an object that is closed', () {
    final echo = _Echo()..close();

    expect(() => echo.text, throwsStateError);
    expect(echo.close, throwsStateError);
  });

  test('should not let an object leave its isolate', () async {
    final echo = _Echo();
    addTearDown(echo.close);

    await expectLater(Isolate.run(() => echo.text), throwsArgumentError);
  });

  test('should bind every Kotlin function with the types it has there', () {
    final target = Platform.isWindows ? 'mingwX64' : 'macosArm64';
    final library = Directory('shared/build/bin/$target/debugShared');
    final header = library.listSync().whereType<File>().singleWhere(
      (file) => file.path.endsWith('_api.h'),
    );
    final kotlin = {
      for (final function in RegExp(
        r'^extern (\S+) (apollo_(?!shared_symbols)\w+)\((.*)\);$',
        multiLine: true,
      ).allMatches(header.readAsStringSync()))
        function[2]!: [
          _type(function[1]!),
          for (final parameter in function[3]!.split(', '))
            if (parameter.isNotEmpty) _type(parameter.split(' ').first),
        ],
    };
    final dart = {
      for (final folder in ['lib/shared/native', 'test/shared/native'])
        for (final file in Directory(folder).listSync().whereType<File>())
          for (final function in RegExp(
            r"@Native<(.+?) Function\((.*?)\)>\(\s*symbol: '(\w+)'",
          ).allMatches(file.readAsStringSync()))
            function[3]!: [
              _type(function[1]!),
              for (final parameter in function[2]!.split(', '))
                if (parameter.isNotEmpty) _type(parameter),
            ],
    };

    expect(dart, kotlin);
  });
}

/// What a type is called in both Kotlin's header and Dart's annotations.
String _type(String name) =>
    switch (name.replaceFirst(RegExp('(lib)?apollo_shared_K'), '')) {
      'void*' => 'Pointer',
      'void' => 'Void',
      'Int32' => 'Int',
      'Boolean' => 'Bool',
      final type when type.startsWith('Pointer<') => 'Pointer',
      final type => type,
    };
