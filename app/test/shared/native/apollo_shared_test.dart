@TestOn('mac-os || windows')
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';
import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter_test/flutter_test.dart';

import 'echo.dart';

void main() {
  for (final text in ['', 'Pip’s hat 🎩\u0000é', 'long 🎩' * 1000]) {
    test('should carry ${text.length} characters to Kotlin and back', () {
      final echo = Echo(text);
      addTearDown(echo.close);

      expect(echo.text, text);
    });
  }

  test('should copy numbers into a list only if they fit', () {
    final echo = Echo();
    addTearDown(echo.close);
    final roomy = Float32List(4)..[3] = 7;
    final tight = Float32List(2);

    expect(echo.numbers(1.5, roomy), 3);
    expect(roomy, [0, 1.5, 3, 7]);
    expect(echo.numbers(1.5, tight), 3);
    expect(tight, [0, 0]);
  });

  test('should throw a mistake in Kotlin and go on afterwards', () {
    final echo = Echo('Hat');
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

  for (final discs in [2, 1000]) {
    test('should play a drawing of $discs discs twice', () async {
      final echo = Echo('x' * discs);
      addTearDown(echo.close);
      final player = DrawingPlayer(shaders: (_) => throw UnimplementedError());
      addTearDown(player.dispose);

      for (var frame = 0; frame < 2; frame++) {
        echo.draw();
        final recorder = PictureRecorder();
        player.play(echo.takeFrame(), Canvas(recorder));
        final image = await recorder.endRecording().toImage(
          discs * 10 + 10,
          10,
        );
        final pixels = (await image.toByteData())!;
        image.dispose();
        int rgba(int x) => pixels.getUint32((5 * image.width + x) * 4);

        expect(rgba(5), 0xFF0000FF);
        expect(rgba(discs * 10 - 5), 0xFF0000FF);
        expect(rgba(discs * 10 + 5), 0);
      }
      expect(echo.takeFrame(), isEmpty);
    });
  }

  test('should have text measured before it is drawn', () {
    final echo = Echo('Pip’s hat');
    addTearDown(echo.close);
    final seen = <Object>[];

    echo.write(room: 70);
    expect(echo.draw, throwsA(isA<KotlinError>()));
    echo
      ..takeFrame()
      ..measure((words) {
        seen.add((words.text, words.fontSize, words.color, words.room));
        return const Size(44, 12);
      })
      ..measure((_) => fail('There is no more text'))
      ..draw();

    expect(seen, [('Pip’s hat', 10.0, const Color(0xFFFF0000), 70.0)]);
    expect(echo.takeFrame().reversed.take(8).toList().reversed, [
      DrawingStep.rectangle.index,
      0,
      0,
      44,
      12,
      0,
      0xFFFF,
      0,
    ]);
  });

  test('should name the shaders of a drawing by their numbers', () {
    final echo = Echo('hat');
    addTearDown(echo.close);

    expect(echo.shaderNames, ['pip', 'hat']);
    expect(echo.shaderNames, ['pip', 'hat']);
  });

  test('should keep objects apart', () {
    final first = Echo('first');
    final second = Echo('second');
    addTearDown(second.close);
    first.close();

    expect(second.text, 'second');
  });

  test('should refuse an object that is closed', () {
    final echo = Echo()..close();

    expect(() => echo.text, throwsStateError);
    expect(echo.close, throwsStateError);
  });

  test('should not let an object leave its isolate', () async {
    final echo = Echo();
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
      for (final folder in ['lib', 'test/shared/native'])
        for (final file
            in Directory(folder)
                .listSync(recursive: true)
                .whereType<File>()
                .where((file) => file.path.endsWith('.dart')))
          for (final function in RegExp(
            r"@Native<\s*(\S+) Function\(([^()]*)\)\s*>\(\s*symbol: '(\w+)'",
          ).allMatches(file.readAsStringSync()))
            function[3]!: [
              _type(function[1]!),
              for (final parameter
                  in function[2]!.split(',').map((type) => type.trim()))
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
      'Int64' => 'Long',
      'Boolean' => 'Bool',
      final type when type.startsWith('Pointer<') => 'Pointer',
      final type => type,
    };
