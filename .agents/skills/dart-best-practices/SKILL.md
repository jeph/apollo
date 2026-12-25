---
name: dart-best-practices
description: Use whenever writing or modifying Dart code.
---

# Dart Best Practices

Distilled from Google's official [Effective Dart](https://dart.dev/effective-dart) guides (Style, Usage, and Design).

> **Apollo precedence:** Repository `AGENTS.md` overrides this guide on any conflict:
> - **No comments by default** — rely on clear naming, types, and structure; add a comment only when non-obvious context is strictly necessary. Mandatory doc-comment rules from Effective Dart's Documentation guide are omitted (`public_member_api_docs: false`). Tests serve as living documentation (`group` / `test('should ...')`).
> - **No lint suppressions as escape hatches** — refactor to satisfy `dart format`, `dart analyze --fatal-infos`, and `very_good_analysis` (which also enforces `avoid_dynamic_calls`, `cancel_subscriptions`, `discarded_futures`, `unawaited_futures`, `use_build_context_synchronously`, and `document_ignores` as errors).
> - **Architecture** — feature-first layout, Hexagonal Architecture (domain isolated from Flutter/Drift/transport types), and explicit dependency injection.

---

## Style

### Identifiers

Dart uses three naming styles:
- `UpperCamelCase`: capitalize the first letter of each word, including the first.
- `lowerCamelCase`: capitalize the first letter of each word except the first, which is always lowercase (even for acronyms).
- `lowercase_with_underscores`: all lowercase letters separated by `_`.

#### DO name types and extensions using `UpperCamelCase`
Classes, enum types, typedefs, type parameters, extensions, and metadata annotation classes use `UpperCamelCase`. For zero-argument annotation classes, you may also define a `lowerCamelCase` constant.

```dart
// Good
class SliderMenu { ... }
class HttpRequest { ... }
typedef Predicate<T> = bool Function(T value);

extension MyFancyList<T> on List<T> { ... }
extension SmartIterable<T> on Iterable<T> { ... }

class Foo {
  const Foo([Object? arg]);
}
const foo = Foo();

@Foo(anArg)
class A { ... }

@foo
class C { ... }
```

#### DO name packages, directories, and source files using `lowercase_with_underscores`

```text
// Good
my_package
└─ lib
   └─ file_system.dart
   └─ slider_menu.dart

// Bad
mypackage
└─ lib
   └─ file-system.dart
   └─ SliderMenu.dart
```

#### DO name import prefixes using `lowercase_with_underscores`

```dart
// Good
import 'dart:math' as math;
import 'package:angular_components/angular_components.dart' as angular_components;
import 'package:web/web.dart' as web;

// Bad
import 'dart:math' as Math;
import 'package:angular_components/angular_components.dart' as angularComponents;
import 'package:web/web.dart' as Web;
```

#### DO name other identifiers and constants using `lowerCamelCase`
Class members, top-level definitions, variables, parameters, named parameters, constants, and enum values all use `lowerCamelCase`. Do not use `SCREAMING_CAPS` in new code.

```dart
// Good
var count = 3;
HttpRequest httpRequest;
void align(bool clearItems) { ... }

const pi = 3.14;
const defaultTimeout = 1000;
final urlScheme = RegExp('^([a-z]+):');

class Dice {
  static final numberGenerator = Random();
}

// Bad
const PI = 3.14;
const DefaultTimeout = 1000;
final URL_SCHEME = RegExp('^([a-z]+):');

class Dice {
  static final NUMBER_GENERATOR = Random();
}
```

#### DO capitalize acronyms and abbreviations longer than two letters like words
Two-letter acronyms stay uppercase if both letters are capitalized in English (`ID`, `TV`, `UI`); otherwise capitalize like a word (`Mr`, `St`, `Rd`). At the start of a `lowerCamelCase` identifier, any abbreviation is all lowercase.

```dart
// Good
Http, Nasa, Uri, Esq, Ave, HttpsFtp
ID, TV, UI
Mr, St, Rd

var httpConnection = connect();
var tvSet = Television();
var mrRogers = 'hello, neighbor';

// Bad
HTTP, NASA, URI, esq, ave
Id, Tv, Ui
MR, ST, RD
```

#### PREFER using wildcards (`_`) for unused callback parameters
In anonymous local callbacks, name unused parameters `_` (multiple `_` parameters are non-binding in Dart 3.7+). Top-level functions and method declarations must still name their parameters descriptively even if unused.

```dart
// Good
futureOfVoid.then((_) {
  print('Operation complete.');
});

future.onError((_, _) {
  print('Operation failed.');
});
```

#### DON'T use a leading underscore for identifiers that aren't private
Never use a leading `_` on local variables, parameters, local functions, or library prefixes — `_` signals library privacy.

#### DON'T use prefix letters (Hungarian notation)

```dart
// Good
defaultTimeout

// Bad
kDefaultTimeout
```

#### DON'T explicitly name libraries
If a `library` directive is needed (e.g., for metadata annotations), omit the name.

```dart
// Good
@TestOn('browser')
library;

// Bad
library my_library;
```

### Ordering

Separate each directive section with a blank line and sort alphabetically within each section (`directives_ordering`):
1. `dart:` imports
2. `package:` imports
3. Relative imports
4. `export` directives in a separate section after all imports

```dart
// Good
import 'dart:async';
import 'dart:collection';

import 'package:bar/bar.dart';
import 'package:foo/foo.dart';

import 'foo.dart';
import 'foo/foo.dart';
import 'src/error.dart';

export 'src/error.dart';

// Bad
import 'package:foo/foo.dart';
import 'package:bar/bar.dart';
import 'src/error.dart';
export 'src/error.dart';
import 'foo/foo.dart';
import 'foo.dart';
```

### Formatting

- **DO format your code using `dart format`.**
- **CONSIDER restructuring code to be formatter-friendly**: shorten verbose local names or hoist nested expressions into local variables when formatted output is hard to read.
- **PREFER lines 80 characters or fewer**: manually split long string literals. Exceptions: URIs/file paths in directives or strings, and multi-line strings where newlines are significant.
- **DO use curly braces for all flow control statements** (avoids dangling `else`). Exception: an `if` with no `else` that fits on a single line — never omit braces if the body wraps to the next line.

```dart
// Good
if (isWeekDay) {
  print('Bike to work!');
} else {
  print('Go dancing or read a book!');
}

if (arg == null) return defaultValue;

if (overflowChars != other.overflowChars) {
  return overflowChars < other.overflowChars;
}

// Bad
if (overflowChars != other.overflowChars)
  return overflowChars < other.overflowChars;
```

---

## Usage

### Libraries

#### DO use URI strings in `part of` directives

```dart
// Good
part of '../../my_library.dart';

// Bad
part of my_library;
```

#### DON'T import libraries inside `lib/src` of another package
`lib/src` is private to that package's implementation and may change without notice.

#### DON'T allow an import path to reach into or out of `lib`; PREFER relative imports otherwise
Never use `/lib/` in import paths or `../` to escape `lib/`. Use `package:` imports from `test/` into `lib/`, and relative imports between files on the same side of `lib/`.

```dart
// Good (in lib/api.dart)
import 'src/stuff.dart';
import 'src/utils.dart';

// Good (in lib/src/utils.dart)
import '../api.dart';
import 'stuff.dart';

// Good (in test/api_test.dart)
import 'package:my_package/api.dart';

import 'test_utils.dart';

// Bad (in test/api_test.dart)
import '../lib/api.dart';
```

### Null Safety

#### DON'T explicitly initialize variables to `null` or write explicit `= null` defaults

```dart
// Good
Item? bestDeal(List<Item> cart) {
  Item? bestItem;
  for (final item in cart) {
    if (bestItem == null || item.price < bestItem.price) {
      bestItem = item;
    }
  }
  return bestItem;
}

void error([String? message]) {
  stderr.write(message ?? '\n');
}

// Bad
Item? bestItem = null;
void error([String? message = null]) { ... }
```

#### DON'T use `true` or `false` in equality operations

```dart
// Good
if (nonNullableBool) { ... }
if (!nonNullableBool) { ... }

if (nullableBool ?? false) { ... }
if (nullableBool != null && nullableBool) { ... }

// Bad
if (nonNullableBool == true) { ... }
if (nonNullableBool == false) { ... }
if (nullableBool == true) { ... }
```

#### AVOID `late` variables if you need to check whether they are initialized
Dart has no way to test whether a `late` variable is initialized without triggering initialization or throwing. Prefer a non-`late` nullable variable and check for `null` (unless `null` is a valid initialized value).

#### CONSIDER type promotion or null-check patterns for nullable types
Type promotion works on local variables, parameters, and private `final` fields. For public or mutable nullable fields, prefer a null-check pattern or local copy over repeated `!`:

```dart
// Good (null-check pattern)
class UploadException {
  final Response? response;
  UploadException([this.response]);

  @override
  String toString() {
    if (this.response case final response?) {
      return 'Could not complete upload to ${response.url} '
          '(error code ${response.errorCode}): ${response.reason}.';
    }
    return 'Could not upload (no response).';
  }
}

// Good (local variable)
@override
String toString() {
  final response = this.response;
  if (response != null) {
    return 'Could not complete upload to ${response.url} '
        '(error code ${response.errorCode}): ${response.reason}.';
  }
  return 'Could not upload (no response).';
}

// Bad (repeated !)
@override
String toString() {
  if (response != null) {
    return 'Could not complete upload to ${response!.url} '
        '(error code ${response!.errorCode}): ${response!.reason}.';
  }
  return 'Could not upload (no response).';
}
```

### Strings

#### DO use adjacent strings to concatenate string literals

```dart
// Good
raiseAlarm(
  'ERROR: Parts of the spaceship are on fire. Other '
  'parts are overrun by martians. Unclear which are which.',
);

// Bad
raiseAlarm(
  'ERROR: Parts of the spaceship are on fire. Other ' +
      'parts are overrun by martians. Unclear which are which.',
);
```

#### PREFER interpolation over `+` and AVOID unnecessary `{}` in interpolation
Using `.toString()` is fine when converting a single object to a string.

```dart
// Good
'Hello, $name! You are ${year - birth} years old.';
var greeting = 'Hi, $name! I love your ${decade}s costume.';

// Bad
'Hello, ' + name + '! You are ' + (year - birth).toString() + ' years old.';
var greeting = 'Hi, ${name}! I love your ${decade}s costume.';
```

### Collections

#### DO use collection literals, spreads, and collection `if`/`for` when possible

```dart
// Good
var points = <Point>[];
var addresses = <String, Address>{};
var counts = <int>{};

var arguments = [
  ...options,
  command,
  ...?modeFlags,
  for (final path in filePaths)
    if (path.endsWith('.dart')) path.replaceAll('.dart', '.js'),
];

// Bad
var addresses = Map<String, Address>();
var counts = Set<int>();

var arguments = <String>[];
arguments.addAll(options);
arguments.add(command);
if (modeFlags != null) arguments.addAll(modeFlags);
arguments.addAll(
  filePaths
      .where((path) => path.endsWith('.dart'))
      .map((path) => path.replaceAll('.dart', '.js')),
);
```

#### DON'T use `.length` to see if a collection is empty

```dart
// Good
if (lunchBox.isEmpty) return 'so hungry...';
if (words.isNotEmpty) return words.join(' ');

// Bad
if (lunchBox.length == 0) return 'so hungry...';
if (!words.isEmpty) return words.join(' ');
```

#### AVOID using `Iterable.forEach()` with a function literal
Use `for-in` loops. Passing an existing function tear-off (`people.forEach(print)`) and `Map.forEach()` are fine.

```dart
// Good
for (final person in people) {
  ...
}
people.forEach(print);

// Bad
people.forEach((person) {
  ...
});
```

#### DON'T use `List.from()` unless you intend to change the element type
`iterable.toList()` preserves the element type; `List.from()` produces `List<dynamic>` unless given a type argument.

```dart
// Good
var copy = iterable.toList();
var ints = List<int>.from(numbers);

// Bad
var copy = List.from(iterable);
```

#### DO use `whereType()` to filter a collection by type

```dart
// Good
var objects = [1, 'a', 2, 'b', 3];
var ints = objects.whereType<int>();

// Bad
var ints = objects.where((e) => e is int).cast<int>();
```

#### DON'T use `cast()` when a nearby operation will do; AVOID `cast()` in general
`cast()` creates a lazy wrapper that type-checks every access. Prefer creating the collection with the right type, passing a type argument to `map<T>()`, casting elements on access, or eagerly converting with `List<T>.from()`.

```dart
// Good
var ints = List<int>.from(stuff);
var reciprocals = stuff.map<double>((n) => n * 2);

List<int> singletonList(int value) {
  var list = <int>[];
  list.add(value);
  return list;
}

void printEvens(List<Object> objects) {
  for (final n in objects) {
    if ((n as int).isEven) print(n);
  }
}

int median(List<Object> objects) {
  var ints = List<int>.from(objects);
  ints.sort();
  return ints[ints.length ~/ 2];
}

// Bad
var ints = stuff.toList().cast<int>();
var reciprocals = stuff.map((n) => n * 2).cast<double>();
var list = [];
return list.cast<int>();
for (final n in objects.cast<int>()) { ... }
var ints = objects.cast<int>();
```

### Functions

#### DO use a function declaration to bind a function to a name

```dart
// Good
void main() {
  void localFunction() { ... }
}

// Bad
void main() {
  var localFunction = () { ... };
}
```

#### DON'T create a lambda when a tear-off will do

```dart
// Good
charCodes.forEach(print);
charCodes.forEach(buffer.write);
var strings = charCodes.map(String.fromCharCode);
var buffers = charCodes.map(StringBuffer.new);

// Bad
charCodes.forEach((code) { print(code); });
charCodes.forEach((code) { buffer.write(code); });
var strings = charCodes.map((code) => String.fromCharCode(code));
var buffers = charCodes.map((code) => StringBuffer(code));
```

### Variables

#### DO follow a consistent rule for `var` and `final` on local variables
With `very_good_analysis`, `prefer_final_locals` enforces `final` for non-reassigned locals and `var` for reassigned locals.

#### AVOID storing what you can calculate
Keep a single source of truth via getters; only cache after profiling confirms a bottleneck.

```dart
// Good
class Circle {
  double radius;
  Circle(this.radius);

  double get area => pi * radius * radius;
  double get circumference => pi * 2.0 * radius;
}

// Bad
class Circle {
  double radius;
  double area;
  double circumference;

  Circle(double radius)
    : radius = radius,
      area = pi * radius * radius,
      circumference = pi * 2.0 * radius;
}
```

### Members

#### DON'T wrap a field in a getter and setter unnecessarily; PREFER a `final` field for read-only properties
Fields and getters/setters are source-compatible in Dart. Use a private field + public getter only when internal mutation after construction is required.

```dart
// Good
class Box {
  Object? contents;
}

class ReadOnlyBox {
  final contents = <Object>[];
}

// Bad
class Box {
  Object? _contents;
  Object? get contents => _contents;
  set contents(Object? value) {
    _contents = value;
  }
}
```

#### CONSIDER using `=>` for simple members
Use `=>` for single-expression getters, methods, and matching small setters; use a block body when a member spans multiple lines or contains nested conditionals/cascades.

```dart
// Good
double get area => (right - left) * (bottom - top);
num get x => center.x;
set x(num value) => center = Point(value, center.y);

Treasure? openChest(Chest chest, Point where) {
  if (_opened.containsKey(chest)) return null;

  var treasure = Treasure(where);
  treasure.addAll(chest.contents);
  _opened[chest] = treasure;
  return treasure;
}

// Bad
Treasure? openChest(Chest chest, Point where) => _opened.containsKey(chest)
    ? null
    : _opened[chest] = (Treasure(where)..addAll(chest.contents));
```

#### DON'T use `this.` except to redirect to a named constructor or to avoid shadowing

```dart
// Good
class Box {
  Object? value;

  void clear() {
    update(null);
  }

  void update(Object? value) {
    this.value = value;
  }
}

class ShadeOfGray {
  final int brightness;
  ShadeOfGray(int val) : brightness = val;
  ShadeOfGray.black() : this(0);
  ShadeOfGray.alsoBlack() : this.black();
}

// Bad
void clear() {
  this.update(null);
}
```

#### DO initialize fields at their declaration when possible

```dart
// Good
class ProfileMark {
  final String name;
  final DateTime start = DateTime.now();

  ProfileMark(this.name);
  ProfileMark.unnamed() : name = '';
}

// Bad
class ProfileMark {
  final String name;
  final DateTime start;

  ProfileMark(this.name) : start = DateTime.now();
  ProfileMark.unnamed() : name = '', start = DateTime.now();
}
```

### Constructors

#### DO use initializing formals when possible

```dart
// Good
class Point {
  double x, y;
  Point(this.x, this.y);
}

// Bad
class Point {
  double x, y;
  Point(double x, double y) : x = x, y = y;
}
```

#### DON'T use `late` when a constructor initializer list will do

```dart
// Good
class Point {
  double x, y;
  Point.polar(double theta, double radius)
    : x = cos(theta) * radius,
      y = sin(theta) * radius;
}

// Bad
class Point {
  late double x, y;
  Point.polar(double theta, double radius) {
    x = cos(theta) * radius;
    y = sin(theta) * radius;
  }
}
```

#### DO use `;` instead of `{}` for empty constructor bodies

```dart
// Good
Point(this.x, this.y);

// Bad
Point(this.x, this.y) {}
```

#### PREFER using concise constructor syntax (Dart 3.13+)
Use `factory` and `new` in constructor declarations instead of repeating the class name. (This applies only to declarations; never use `new` at call sites.)

```dart
// Good
class Logger {
  final String name;

  factory(String name) => _cache[name] ??= Logger._internal(name);

  new _internal(this.name);
  new fromJson(Map<String, Object?> json) : name = json['name'] as String;

  static final Map<String, Logger> _cache = {};
}

// Bad
class Logger {
  final String name;

  factory Logger(String name) => _cache[name] ??= Logger._internal(name);

  Logger._internal(this.name);
  Logger.fromJson(Map<String, Object?> json) : name = json['name'] as String;

  static final Map<String, Logger> _cache = {};
}
```

#### PREFER a primary constructor for classes that mostly store their parameters (Dart 3.13+)
Declare each field once in the class header. Setup code goes in a `this { ... }` body. Keep an in-body `new` for `@immutable` classes that copy or validate a parameter (such as `List.unmodifiable`), because `prefer_const_constructors_in_immutables` wrongly asks for `const` there. Don't add `()` to plain enums.

```dart
// Good
class const UserTile({required final User user, super.key})
    extends StatelessWidget { ... }

// Bad
class UserTile extends StatelessWidget {
  const new({required this.user, super.key});

  final User user;
  ...
}
```

#### DON'T use `new` at call sites and DON'T use `const` redundantly
Omit `const` inside already-const contexts (const collection literals, const constructor calls, metadata annotations, const initializers, switch case patterns — not default parameter values).

```dart
// Good
const primaryColors = [
  Color('red', [255, 0, 0]),
  Color('green', [0, 255, 0]),
  Color('blue', [0, 0, 255]),
];

// Bad
const primaryColors = const [
  const Color('red', const [255, 0, 0]),
  const Color('green', const [0, 255, 0]),
  const Color('blue', const [0, 0, 255]),
];
```

### Error Handling

- **AVOID catches without `on` clauses**: filter to specific expected runtime failures (or `on Exception` at insulating boundaries).
- **DON'T discard errors from catches without `on` clauses**: if you must catch everything, log, surface, or rethrow it.
- **DO throw objects that implement `Error` only for programmatic errors** (bugs, invalid arguments, broken invariants); throw `Exception` or domain error types for runtime failures.
- **DON'T explicitly catch `Error` or types that implement it** — let programmatic bugs unwind and be fixed at the source.
- **DO use `rethrow` to rethrow a caught exception** so the original stack trace is preserved.

```dart
// Good
try {
  somethingRisky();
} catch (e) {
  if (!canHandle(e)) rethrow;
  handle(e);
}

// Bad
try {
  somethingRisky();
} catch (e) {
  if (!canHandle(e)) throw e;
  handle(e);
}
```

### Asynchrony

#### PREFER `async`/`await` over raw futures

```dart
// Good
Future<int> countActivePlayers(String teamName) async {
  try {
    final team = await downloadTeam(teamName);
    if (team == null) return 0;

    final players = await team.roster;
    return players.where((player) => player.isActive).length;
  } on DownloadException catch (e) {
    log.error(e);
    return 0;
  }
}

// Bad
Future<int> countActivePlayers(String teamName) {
  return downloadTeam(teamName)
      .then((team) {
        if (team == null) return Future.value(0);
        return team.roster.then((players) {
          return players.where((player) => player.isActive).length;
        });
      })
      .onError<DownloadException>((e, _) {
        log.error(e);
        return 0;
      });
}
```

#### DON'T use `async` when it has no useful effect
Keep `async` only when using `await`, throwing an asynchronous error, or implicitly wrapping a synchronous value in a `Future`.

```dart
// Good
Future<int> fastestBranch(Future<int> left, Future<int> right) {
  return Future.any([left, right]);
}
Future<void> asyncError() async {
  throw 'Error!';
}
Future<String> asyncValue() async => 'value';

// Bad
Future<int> fastestBranch(Future<int> left, Future<int> right) async {
  return Future.any([left, right]);
}
```

#### CONSIDER using higher-order methods to transform a stream
Stream methods like `map` and `where` propagate errors and closing automatically.

#### AVOID using `Completer` directly
Reserve `Completer` for low-level async primitives and bridging non-`Future` callback APIs.

```dart
// Good
Future<bool> fileContainsBear(String path) async {
  final contents = await File(path).readAsString();
  return contents.contains('bear');
}

// Bad
Future<bool> fileContainsBear(String path) {
  final completer = Completer<bool>();
  File(path).readAsString().then((contents) {
    completer.complete(contents.contains('bear'));
  });
  return completer.future;
}
```

#### DO test for `Future<T>` when disambiguating a `FutureOr<T>` whose type argument could be `Object`
`Future<Object>` implements `Object`, so `value is T` returns `true` even for a `Future` when `T` is unbounded or `Object`.

```dart
// Good
Future<T> logValue<T>(FutureOr<T> value) async {
  if (value is Future<T>) {
    final result = await value;
    print(result);
    return result;
  } else {
    print(value);
    return value;
  }
}

// Bad
Future<T> logValue<T>(FutureOr<T> value) async {
  if (value is T) {
    print(value);
    return value;
  } else {
    final result = await value;
    print(result);
    return result;
  }
}
```

### Control Flow & Reducing Nesting

Some nesting is normal and inevitable—especially in declarative Flutter widget trees. Do not contort logic or over-fragment code just to eliminate every indent. When nesting obscures the happy path, prefer guard clauses, pattern matching, or extracting a meaningful helper (or small `StatelessWidget` when a `build()` subtree grows deep). When adding behavior to existing code, avoid wrapping an existing block in a new `if` just to minimize the diff—refactor the surrounding flow so it stays flat.

#### PREFER guard clauses and early exits over nested conditionals
Drop redundant `else` blocks after an early `return`, `continue`, or `throw`; Dart's flow analysis promotes non-null locals automatically.

```dart
// Good
bool sendReceipt(Order? order) {
  if (order == null || !order.isPaid) return false;
  final email = order.customerEmail;
  if (email == null) return false;

  deliverEmail(email, order.summary);
  return true;
}

// Bad
bool sendReceipt(Order? order) {
  if (order != null) {
    if (order.isPaid) {
      final email = order.customerEmail;
      if (email != null) {
        deliverEmail(email, order.summary);
        return true;
      }
    }
  }
  return false;
}
```

#### PREFER pattern matching (`switch` expressions / `if-case`) over nested `is` checks

```dart
// Good
String formatEvent(Event event) => switch (event) {
  MessageEvent(:final sender, :final body) when body.isNotEmpty =>
    '$sender: $body',
  MessageEvent() => 'Empty message',
  DisconnectEvent(:final reason) => 'Disconnected: $reason',
};

// Bad
String formatEvent(Event event) {
  if (event is MessageEvent) {
    if (event.body.isNotEmpty) {
      return '${event.sender}: ${event.body}';
    } else {
      return 'Empty message';
    }
  } else if (event is DisconnectEvent) {
    return 'Disconnected: ${event.reason}';
  }
  return '';
}
```

---

## Design

### Names

- **DO use terms consistently** and follow core-library and domain precedent (`pageCount` / `updatePageCount()`, `toSomething()`, `asSomething()`).
- **AVOID abbreviations** unless more common than the full term (`pageCount`, `buildRectangles`, `IOStream`, `HttpRequest`; not `numPages`, `buildRects`, `InputOutputStream`).
- **PREFER putting the most descriptive noun last** (`pageCount`, `ChunkedConversionSink`, `CssFontFaceRule`; not `numPages`, `CanvasRenderingContext2D`, `RuleFontFaceCss`).
- **CONSIDER making code read like a sentence** without overdoing articles:
  ```dart
  // Good
  if (errors.isEmpty) { ... }
  subscription.cancel();
  monsters.where((monster) => monster.hasClaws);

  // Bad
  if (errors.empty) { ... }
  subscription.toggle();
  monsters.filter((monster) => monster.hasClaws);
  if (theCollectionOfErrors.isEmpty) { ... }
  ```
- **PREFER a noun phrase for non-boolean properties/variables** (`list.length`, `context.lineWidth`).
- **PREFER a non-imperative verb phrase for boolean properties/variables** (`isEmpty`, `hasElements`, `canClose`, `shouldConsume`, or unambiguous active verbs like `closesWindow`; not `empty`, `closeable`, `closingWindow`, `showPopup`).
- **CONSIDER omitting the verb for named boolean parameters**:
  ```dart
  Isolate.spawn(entryPoint, message, paused: false);
  var copy = List.from(elements, growable: true);
  var regExp = RegExp(pattern, caseSensitive: false);
  ```
- **PREFER the positive name for boolean properties/variables** unless callers overwhelmingly check the negative case:
  ```dart
  // Good
  if (socket.isConnected && database.hasData) { ... }

  // Bad
  if (!socket.isDisconnected && !database.isEmpty) { ... }
  ```
- **Functions & methods**:
  - Side effect is primary: imperative verb phrase (`list.add('element')`, `queue.removeFirst()`, `window.refresh()`).
  - Returning a value is primary: noun phrase or non-imperative verb phrase (`list.elementAt(3)`, `list.firstWhere(test)`, `string.codeUnitAt(4)`).
  - Drawing attention to heavy/fallible work: imperative verb phrase (`database.downloadData()`, `packageGraph.solveConstraints()`).
  - **AVOID starting names with `get`**: use a getter, a noun phrase, or a more specific verb (`create`, `download`, `fetch`, `calculate`, `request`).
  - **PREFER `to___()`** when copying state to a new object (`list.toSet()`, `dateTime.toLocal()`).
  - **PREFER `as___()`** when returning a live view backed by the receiver (`table.asMap()`, `bytes.asFloat32List()`, `subscription.asFuture()`).
  - **AVOID describing parameters in the method name** (`list.add(element)`, `map.remove(key)`; not `list.addElement(element)`), except to disambiguate (`map.containsKey(key)` vs `map.containsValue(value)`).
- **DO follow mnemonic conventions for type parameters**:
  - `E`: element type in a collection (`List<E>`, `HashSet<E>`).
  - `K`, `V`: key and value types (`Map<K, V>`).
  - `R`: return type (visitors, typedefs).
  - `T`, `S`, `U`: single-parameter generics and nested generic methods (`Future<S> then<S>(...)`).
  - Otherwise, another clear single-letter or descriptive name (`Graph<Node, Edge>`).

### Libraries

- **PREFER making declarations private (`_`)** by default to narrow public APIs and allow unused-code detection.
- **CONSIDER declaring multiple related classes in the same library** — Dart's library-level privacy enables clean friend-class collaboration.

### Classes and Mixins

#### AVOID defining a one-member abstract class when a simple function will do

```dart
// Good
typedef Predicate<E> = bool Function(E element);

// Bad
abstract class Predicate<E> {
  bool test(E element);
}
```

#### AVOID defining a class that contains only static members
Put standalone functions and constants at top level in a library (grouping related enum-like constants in a class is an acceptable exception).

```dart
// Good
DateTime mostRecent(List<DateTime> dates) {
  return dates.reduce((a, b) => a.isAfter(b) ? a : b);
}
const _favoriteMammal = 'weasel';

// Acceptable exception
class Color {
  static const red = '#f00';
  static const green = '#0f0';
  static const blue = '#00f';
}

// Bad
class DateUtils {
  static DateTime mostRecent(List<DateTime> dates) {
    return dates.reduce((a, b) => a.isAfter(b) ? a : b);
  }
}
```

#### Class modifiers & mixins
- **AVOID extending or implementing a class not intended for it.**
- **DO use Dart 3 class modifiers** (`final`, `base`, `interface`, `sealed`) to enforce whether a class can be extended or implemented outside its library.
- **PREFER defining a pure `mixin` or pure `class` over `mixin class`.**

### Constructors

- **CONSIDER making constructors `const`** for simple immutable value types whose fields are all `final` (noting that `const` is a commitment for callers).

### Members

- **PREFER making fields and top-level variables `final`** (or `late final` when initialized after construction).
- **DO use getters for field-like operations**: takes no arguments, returns a result, caller cares about the result rather than heavy work, no user-visible side effects, idempotent, and exposes part of the object's state rather than converting the entire object (`rectangle.area`, `collection.isEmpty`, `button.canShow`; not `DateTime.now`, `list.clear`, `connection.nextIncomingMessage`).
- **DO use setters for field-like property mutations**: takes one argument, returns nothing, changes object state, and is idempotent (`rectangle.width = 3`, `button.visible = false`).
- **DON'T define a setter without a corresponding getter** — use a method instead.
- **AVOID using runtime `is` tests to fake overloading**: define distinct named methods when callers know the type.
- **AVOID public `late final` fields without initializers** (they implicitly create a public setter). Prefer non-`late` fields, a factory constructor, a declaration initializer, or a private `late final` field with a public getter.
- **AVOID returning nullable `Future`, `Stream`, or collection types**: prefer an empty collection, `Future<T?>`, or an empty stream unless `null` carries a distinct meaning.
- **AVOID returning `this` just to enable a fluent interface** — use method cascades (`..`):
  ```dart
  // Good
  final buffer = StringBuffer()
    ..write('one')
    ..write('two')
    ..write('three');

  // Bad
  final buffer = StringBuffer()
      .write('one')
      .write('two')
      .write('three');
  ```

### Types

#### Annotation rules
- **DO type-annotate variables without initializers**:
  ```dart
  // Good
  List<AstNode> parameters;
  if (node is Constructor) {
    parameters = node.signature;
  } else if (node is Method) {
    parameters = node.parameters;
  }

  // Bad
  var parameters;
  ```
- **DO type-annotate fields and top-level variables if the type isn't obvious** (literals, constructor calls, well-known factories like `int.parse()` are obvious; annotate when in doubt or when relying on another library's type).
- **DON'T redundantly type-annotate initialized local variables** (unless intentionally widening the type):
  ```dart
  // Good
  final desserts = <List<Ingredient>>[];
  for (final recipe in cookbook) { ... }

  Widget result = Text('You won!');
  if (applyPadding) {
    result = Padding(padding: const EdgeInsets.all(8), child: result);
  }

  // Bad
  final List<List<Ingredient>> desserts = <List<Ingredient>>[];
  for (final List<Ingredient> recipe in cookbook) { ... }
  ```
- **DO annotate return types and parameter types on non-local function declarations**:
  ```dart
  // Good
  String makeGreeting(String who) => 'Hello, $who!';
  void sayRepeatedly(String message, {int count = 2}) { ... }

  // Bad
  makeGreeting(String who) => 'Hello, $who!';
  void sayRepeatedly(message, {count = 2}) { ... }
  ```
- **DON'T annotate inferred parameter types on function expressions**:
  ```dart
  // Good
  final names = people.map((person) => person.name);

  // Bad
  final names = people.map((Person person) => person.name);
  ```
- **DON'T type-annotate initializing formals or super parameters**:
  ```dart
  // Good
  Point(this.x, this.y);
  MyWidget({super.key});

  // Bad
  Point(double this.x, double this.y);
  MyWidget({Key? super.key});
  ```

#### Generics & `dynamic`
- **DO write type arguments on generic invocations that aren't inferred; DON'T write them when inferred**:
  ```dart
  // Good
  final playerScores = <String, int>{};
  final events = StreamController<Event>();
  final Completer<String> response = Completer();
  final items = Future.value([1, 2, 3]);

  // Bad
  final playerScores = {};
  final events = StreamController();
  final Completer<String> response = Completer<String>();
  final items = Future<List<int>>.value(<int>[1, 2, 3]);
  ```
- **AVOID writing incomplete (raw) generic types**:
  ```dart
  // Good
  List<num> numbers = [1, 2, 3];
  final completer = Completer<Map<String, int>>();

  // Bad
  List numbers = [1, 2, 3];
  final completer = Completer<Map>();
  ```
- **DO annotate with `dynamic` instead of letting inference fail** (propagating already-inferred `dynamic` is fine; `_` unused parameters may omit types):
  ```dart
  // Good
  dynamic mergeJson(dynamic original, dynamic changes) => ...

  // Bad
  mergeJson(original, changes) => ...
  ```
- **AVOID using `dynamic` unless you want to disable static checking**: prefer `Object` or `Object?` with `is` checks and type promotion (note `avoid_dynamic_calls` is enforced as an error):
  ```dart
  // Good
  bool convertToBool(Object arg) {
    if (arg is bool) return arg;
    if (arg is String) return arg.toLowerCase() == 'true';
    throw ArgumentError('Cannot convert $arg to a bool.');
  }
  ```

#### Function types, setters & async return types
- **PREFER full signatures in function type annotations** (`bool Function(String) test`, not `Function test`; bare `Function` only when accepting multiple arities).
- **DON'T specify a return type for a setter or `operator []=`**:
  ```dart
  // Good
  set foo(Foo value) { ... }
  operator []=(K key, V value) { ... }

  // Bad
  void set foo(Foo value) { ... }
  void operator []=(K key, V value) { ... }
  ```
- **DON'T use legacy typedef syntax; PREFER inline function types over one-off typedefs; PREFER function type syntax for parameters**:
  ```dart
  // Good
  typedef Comparison<T> = int Function(T a, T b);
  Iterable<T> where(bool Function(T) predicate) => ...

  // Bad
  typedef int Comparison<T>(T a, T b);
  Iterable<T> where(bool predicate(T element)) => ...
  ```
- **DO use `Future<void>`** for awaitable async members that don't produce a value (use `void` only for fire-and-forget callbacks that callers never await).
- **AVOID using `FutureOr<T>` as a return type**: return `Future<T>` instead. Use `FutureOr<T>` only in contravariant positions (parameters or callback return types):
  ```dart
  // Good
  Future<int> triple(FutureOr<int> value) async => (await value) * 3;

  Stream<S> asyncMap<T, S>(
    Iterable<T> iterable,
    FutureOr<S> Function(T) callback,
  ) async* {
    for (final element in iterable) {
      yield await callback(element);
    }
  }

  // Bad
  FutureOr<int> triple(FutureOr<int> value) {
    if (value is int) return value * 3;
    return value.then((v) => v * 3);
  }
  ```

### Parameters

- **AVOID positional boolean parameters** (setters are exempt):
  ```dart
  // Good
  Task.oneShot();
  Task.repeating();
  ListBox(scroll: true, showScrollbars: true);
  Button(ButtonState.enabled);

  // Bad
  Task(true);
  ListBox(false, true, true);
  ```
- **AVOID optional positional parameters if callers may want to omit earlier ones** — use named parameters instead (`Duration({int days = 0, int hours = 0, ...})`).
- **AVOID mandatory parameters accepting a sentinel "no argument" value** (`string.substring(start)`, not `string.substring(start, null)`).
- **DO use inclusive `start` and exclusive `end` parameters for ranges** (`[0, 1, 2, 3].sublist(1, 3)` → `[1, 2]`, `'abcd'.substring(1, 3)` → `'bc'`).

### Equality

- **DO override `hashCode` if you override `==`.**
- **DO make `==` reflexive, symmetric, and transitive.**
- **AVOID defining custom equality for mutable classes.**
- **DON'T make the parameter to `==` nullable** (Dart guarantees `other` is non-null):
  ```dart
  // Good
  class Person {
    final String name;
    const Person(this.name);

    @override
    bool operator ==(Object other) => other is Person && name == other.name;

    @override
    int get hashCode => name.hashCode;
  }

  // Bad
  bool operator ==(Object? other) =>
      other != null && other is Person && name == other.name;
  ```
