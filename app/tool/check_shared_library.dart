import 'dart:ffi';
import 'dart:io';

/// Calls Kotlin in the library of a finished app. `flutter test` covers the
/// calls themselves, but only with a debug library.
void main(List<String> arguments) {
  final library = DynamicLibrary.open(File(arguments.single).absolute.path);
  final create = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Uint16>, Int32),
        Pointer<Void> Function(Pointer<Uint16>, int)
      >('apollo_echo_create');
  final numbers = library
      .lookupFunction<
        Int32 Function(Pointer<Void>, Float, Pointer<Float>, Int32),
        int Function(Pointer<Void>, double, Pointer<Float>, int)
      >('apollo_echo_numbers');
  final hasFailed = library.lookupFunction<Bool Function(), bool Function()>(
    'apollo_has_failed',
  );

  final echo = create(nullptr, 0);
  if (echo == nullptr || numbers(echo, 1, nullptr, 0) != 0 || hasFailed()) {
    throw StateError('The shared Kotlin gives a wrong answer');
  }
  numbers(echo, double.nan, nullptr, 0);
  if (!hasFailed()) {
    throw StateError('The shared Kotlin hides its mistakes');
  }
  stdout.writeln('The shared Kotlin in ${arguments.single} works');
}
