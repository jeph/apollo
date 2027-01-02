/// How Dart talks to the Kotlin in `shared/` on a Mac and a Windows PC. Android
/// uses that Kotlin directly and has no such library.
///
/// - Kotlin runs at once, on the thread that calls it, and never calls back. So
///   every function is a leaf and can be given the address of a Dart list.
/// - Kotlin copies its answer into that list. Nobody keeps the other's memory.
/// - Bindings wrap every call in [callKotlin].
library;

import 'dart:ffi' hide Size;
import 'dart:typed_data';
import 'dart:ui';

import 'package:apollo/shared/drawing/drawing_player.dart';

/// Names the library in the [Native] annotations of other files.
const apolloShared = 'package:apollo/shared/native/apollo_shared.dart';

@Native<Bool Function()>(symbol: 'apollo_has_failed', isLeaf: true)
external bool _hasFailed();

@Native<Int32 Function(Pointer<Uint16>, Int32)>(
  symbol: 'apollo_failure',
  isLeaf: true,
)
external int _failure(Pointer<Uint16> into, int room);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'apollo_frame',
  isLeaf: true,
)
external int _frame(Pointer<Void> drawing, Pointer<Float> into, int room);

@Native<Int32 Function(Pointer<Void>, Int32, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_shader_name',
  isLeaf: true,
)
external int _shaderName(
  Pointer<Void> drawing,
  int number,
  Pointer<Uint16> into,
  int room,
);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'apollo_words_look',
  isLeaf: true,
)
external int _wordsLook(Pointer<Void> drawing, Pointer<Float> into, int room);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint16>, Int32)>(
  symbol: 'apollo_words_text',
  isLeaf: true,
)
external int _wordsText(Pointer<Void> drawing, Pointer<Uint16> into, int room);

@Native<Void Function(Pointer<Void>, Float, Float)>(
  symbol: 'apollo_words_measured',
  isLeaf: true,
)
external void _wordsMeasured(
  Pointer<Void> drawing,
  double width,
  double height,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'apollo_release', isLeaf: true)
external void _release(Pointer<Void> handle);

/// A mistake in Kotlin. The message holds Kotlin's stack trace.
final class KotlinError(final String message) extends Error {
  @override
  String toString() => 'KotlinError: $message';
}

/// Throws a [KotlinError] if something went wrong in Kotlin during the [call].
T callKotlin<T>(T Function() call) {
  final result = call();
  if (_hasFailed()) {
    throw KotlinError(_read((into) => _failure(into.address, into.length)));
  }
  return result;
}

/// A text as Kotlin takes it.
Uint16List kotlinText(String text) => Uint16List.fromList(text.codeUnits);

/// Gets a text from a Kotlin function that copies it into a list if it fits,
/// and returns its length.
String readKotlinText(int Function(Uint16List into) write) =>
    _read((into) => callKotlin(() => write(into)));

String _read(int Function(Uint16List into) write) {
  var into = Uint16List(256);
  var length = write(into);
  if (length > into.length) {
    into = Uint16List(length);
    length = write(into);
  }
  return String.fromCharCodes(into, 0, length);
}

/// An object that lives in Kotlin until [close]. Kotlin doesn't check what it
/// is handed, so every Kotlin class gets a Dart class of its own. Dart doesn't
/// send a [Finalizable] to other isolates, so it stays where it was created.
abstract base class KotlinObject implements Finalizable {
  new(Pointer<Void> Function() create) : _handle = callKotlin(create);

  Pointer<Void>? _handle;

  Pointer<Void> get handle =>
      _handle ?? (throw StateError('$runtimeType is closed'));

  void close() {
    final open = handle;
    _handle = null;
    callKotlin(() => _release(open));
  }
}

/// An object that draws in Kotlin.
abstract base class KotlinDrawing extends KotlinObject {
  new(super.create);

  final _shaderNames = <String>[];
  var _room = Float32List(1024);

  /// The shaders in the steps of the last frame and all before it, by number.
  List<String> get shaderNames {
    while (true) {
      final name = readKotlinText(
        (into) =>
            _shaderName(handle, _shaderNames.length, into.address, into.length),
      );
      if (name.isEmpty) return _shaderNames;
      _shaderNames.add(name);
    }
  }

  /// Has all new text measured, which has to happen before it is drawn.
  void measure(Size Function(DrawnWords words) size) {
    final look = Float32List(5);
    while (callKotlin(() => _wordsLook(handle, look.address, look.length)) >
        0) {
      final text = readKotlinText(
        (into) => _wordsText(handle, into.address, into.length),
      );
      final Size(:width, :height) = size(DrawnWords(look, text));
      callKotlin(() => _wordsMeasured(handle, width, height));
    }
  }

  /// Takes the steps that were drawn since the last time, to be played once.
  /// The next frame overwrites them.
  Float32List takeFrame() {
    var size = _copyFrame();
    if (size > _room.length) {
      _room = Float32List(size * 2);
      size = _copyFrame();
    }
    return Float32List.sublistView(_room, 0, size);
  }

  int _copyFrame() =>
      callKotlin(() => _frame(handle, _room.address, _room.length));
}
