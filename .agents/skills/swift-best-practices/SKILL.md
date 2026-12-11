---
name: swift-best-practices
description: Use whenever writing or modifying Swift code.
---

# Swift Best Practices

Distilled from the [Google Swift Style Guide](https://google.github.io/swift/) and Apple's [Swift API Design Guidelines](https://swift.org/documentation/api-design-guidelines/).

> **Apollo precedence:** Repository `AGENTS.md` overrides this guide on any conflict:
> - **No comments by default** — rely on clear naming, types, and structure; add a comment only when non-obvious context is strictly necessary. Mandatory doc-comment and file-comment rules from the upstream guide are omitted. Tests serve as living documentation with behavioral sentence names ("should ...").
> - **No lint suppressions as escape hatches** — always refactor or rewrite code to satisfy the compiler, linter, and formatter cleanly; only suppress a rule as a last resort, scoped to the single rule and narrowest item with a brief reason.
> - **Architecture** — feature-first layout (vertical slices), Hexagonal Architecture (Ports & Adapters, keeping the domain isolated from UI/storage/transport/platform SDKs), and explicit Dependency Injection.

---

## Source File Basics

### File Names

All Swift source files end with `.swift` and are named after the primary entity they contain:

- Single type `MyType` (with or without top-level helpers): `MyType.swift`.
- Single extension adding conformance to `MyProtocol` on `MyType`: `MyType+MyProtocol.swift`.
- Multiple extensions adding conformances, nested types, or functionality to `MyType`: `MyType+Additions.swift`.
- Related top-level declarations without a single owning type (e.g., math helpers): descriptive name like `Math.swift`.

### File Encoding and Whitespace Characters

- Encode source files in UTF-8.
- Aside from line terminators, ASCII space (`U+0020`) is the only whitespace character allowed in a source file.
- Never use tabs for indentation; represent all other whitespace characters in string/character literals via escape sequences.

### Special Escape Sequences

Use the special escape sequence (`\t`, `\n`, `\r`, `\"`, `\'`, `\\`, `\0`) rather than the equivalent Unicode scalar escape (e.g., `\u{000a}`).

### Invisible Characters and Modifiers

- Always write invisible characters (e.g., zero-width space, control characters that do not affect graphical rendering) as Unicode escape sequences.
- Combining characters and variation selectors that visibly modify an adjacent character are written literally when attached to that character, and escaped when standing alone.

```swift
// Good
let size = "Übergröße"
let shrug = "🤷🏿‍️"
let diaeresis = "\u{0308}"
let skinToneType6 = "\u{1F3FF}"

// Bad
let diaeresis = "̈"
let skinToneType6 = "🏿"
```

### String Literals

Never mix Unicode escape sequences (`\u{????}`) and literal non-ASCII characters in the same string literal. A string literal is either:
- literal Unicode characters plus single-character escapes (`\t`, `\n`, etc., but not `\u{????}`), or
- 7-bit ASCII plus any escape sequences (including `\u{????}`).

Prefer literal Unicode over `\u{????}` escapes when readable.

```swift
// Good (preferred)
let size = "Übergröße\n"

// Good (allowed, but less readable)
let size = "\u{00DC}bergr\u{00F6}\u{00DF}e\n"

// Bad (mixes literal non-ASCII and \u{...} escapes)
let size = "Übergr\u{00F6}\u{00DF}e\n"
```

---

## Source File Structure

### Import Statements

- Import exactly the top-level modules the file uses — neither unused imports nor relying on transitive imports (e.g., import both `UIKit` and `Foundation` if using definitions from both).
- Prefer whole-module imports over individual declaration imports. Individual declaration imports (`import func ...`, `import struct ...`, etc.) are permitted when importing the whole module would pollute the global namespace (e.g., C interfaces).
- Submodule imports are permitted when a submodule exposes functionality not available from the top-level module (e.g., `UIKit.UIGestureRecognizerSubclass`).
- Never line-wrap `import` statements.
- Place `import` statements at the top of the file, grouped in the order below, sorted lexicographically within each group, with exactly one blank line between groups:
  1. Module and submodule imports (not under test)
  2. Individual declaration imports (`class`, `enum`, `func`, `struct`, `var`)
  3. `@testable` imports (test sources only)

```swift
// Good
import CoreLocation
import MyThirdPartyModule
import SpriteKit
import UIKit

import func Darwin.C.isatty

@testable import MyModuleUnderTest
```

### Type, Variable, and Function Declarations

- Most source files should contain one primary top-level type, especially when large. Multiple related types in one file are acceptable when tightly coupled (e.g., a type and its delegate protocol, or a type and small `fileprivate` helpers).
- Order declarations and type members using a consistent, logical structure (not chronological by date added).

### Overloaded Declarations

Place overloaded initializers, subscripts, or functions sharing the same base name sequentially within the same type or extension scope, with no other code in between.

### Extensions

Use extensions to organize a type's functionality into logical units (such as grouping protocol conformances).

---

## General Formatting

### Column Limit

- Column limit is **100 characters**. Wrap any line exceeding 100 characters.
- Exceptions: unbreakable meaningful units (such as a long URL), `import` statements, and generated code.

### Braces

Follow K&R style with Swift-specific rules:
- No line break before `{`, unless required by line-wrapping rules (e.g., when the final continuation line is indented +2).
- Line break after `{`, except:
  - closures whose signature fits on the same line (break after `in`),
  - single-statement blocks allowed on one line,
  - empty blocks written as `{}`.
- Line break before `}`, except in single-statement single-line blocks or empty blocks.
- Line break after `}` if and only if it terminates a statement or declaration body (so write `} else {` on one line).

### Semicolons

Never use semicolons (`;`) to terminate or separate statements.

```swift
// Good
func printSum(_ a: Int, _ b: Int) {
  let sum = a + b
  print(sum)
}

// Bad
func printSum(_ a: Int, _ b: Int) {
  let sum = a + b;
  print(sum);
}
```

### One Statement Per Line

Write at most one statement per line, except when a line ends with a block containing zero or one simple statement (e.g., early returns or trivial cleanup). When in doubt, use multiple lines.

```swift
// Good
guard let value = value else { return 0 }

defer { file.close() }

switch someEnum {
case .first: return 5
case .second: return 10
case .third: return 20
}

let squares = numbers.map { $0 * $0 }

var someProperty: Int {
  get { return otherObject.property }
  set { otherObject.property = newValue }
}

var someProperty: Int { return otherObject.somethingElse() }

required init?(coder aDecoder: NSCoder) { fatalError("no coder") }
```

### Line-Wrapping

Indentation is **2 spaces** per level. Cardinal line-wrapping rules:

1. If the entire declaration, statement, or expression fits on one line, keep it on one line.
2. Comma-delimited lists are either entirely horizontal (all elements on one line, no breaks before first or after last) or entirely vertical (each element on its own line, break before first and after each element except in control flow statements).
3. Continuation lines starting with an unbreakable token sequence (`)(`, `) ->`, `where`, etc.) align with the original line.
4. Continuation lines inside a vertically-oriented comma-delimited list are indented **+2** from the original line (never align to opening parentheses — avoid the "zig-zag" effect).
5. Place `{` on the same line as the last continuation line **unless** that continuation line is indented +2 from the original line; in that case, place `{` on its own line at the original indentation so continuation lines do not visually blend into the body.
6. For `where` clauses: if the constraint list exceeds the column limit on the return-type line, break before `where` (aligned with the original line). If it still exceeds the limit, break after `where` and orient the constraints vertically at +2.

```swift
// Good
public func index<Elements: Collection, Element>(
  of element: Element,
  in collection: Elements
) -> Elements.Index?
where
  Elements.Element == Element,
  Element: Equatable
{
  for current in elements {
    // ...
  }
}

// Bad (brace on +2 continuation line blends into body)
public func index<Elements: Collection, Element>(
  of element: Element,
  in collection: Elements
) -> Elements.Index?
where
  Elements.Element == Element,
  Element: Equatable {
  for current in elements {
    // ...
  }
}

// Bad (paren-aligned zig-zag)
public func index<Elements: Collection, Element>(of element: Element,
                                                 in collection: Elements) -> Elements.Index?
    where Elements.Element == Element, Element: Equatable {
  doSomething()
}
```

#### Function Declarations

Wrap breakable lists (generic parameters, formal parameters, return type, generic constraints) left to right. Protocol function declarations ending in `)` may place `)` on the last argument's line or on its own line. Prefer `typealias` to simplify overly complex signatures.

```swift
// Good
public func index<Elements: Collection, Element>(
  of element: Element,
  in collection: Elements
) -> Elements.Index? where Elements.Element == Element, Element: Equatable {
  for current in elements {
    // ...
  }
}

public protocol ContrivedExampleDelegate {
  func contrivedExample(
    _ contrivedExample: ContrivedExample,
    willDoSomethingTo someValue: SomeValue)
}

public protocol ContrivedExampleDelegate {
  func contrivedExample(
    _ contrivedExample: ContrivedExample,
    willDoSomethingTo someValue: SomeValue
  )
}

public func performanceTrackingIndex<Elements: Collection, Element>(
  of element: Element,
  in collection: Elements
) -> (
  Element.Index?,
  PerformanceTrackingIndexStatistics.Timings,
  PerformanceTrackingIndexStatistics.SpaceUsed
) {
  // ...
}
```

#### Type and Extension Declarations

Applies equally to `class`, `struct`, `enum`, `extension`, and `protocol`.

```swift
// Good
class MyClass:
  MySuperclass,
  MyProtocol,
  SomeoneElsesProtocol,
  SomeFrameworkProtocol
{
  // ...
}

class MyContainer<BaseCollection>:
  MyContainerSuperclass,
  MyContainerProtocol,
  SomeoneElsesContainerProtocol,
  SomeFrameworkContainerProtocol
where BaseCollection: Collection {
  // ...
}

class MyContainer<BaseCollection>:
  MyContainerSuperclass,
  MyContainerProtocol,
  SomeoneElsesContainerProtocol,
  SomeFrameworkContainerProtocol
where
  BaseCollection: Collection,
  BaseCollection.Element: Equatable,
  BaseCollection.Element: SomeOtherProtocolOnlyUsedToForceLineWrapping
{
  // ...
}
```

#### Function Calls

Place each wrapped argument on its own line indented +2. When a wrapped call ends with `)`, place `)` either on the final argument's line or on its own line. If a trailing closure's signature must wrap, place it on its own line with parentheses around the parameter list to separate it visually from the body.

```swift
// Good
let index = index(
  of: veryLongElementVariableName,
  in: aCollectionOfElementsThatAlsoHappensToHaveALongName)

let index = index(
  of: veryLongElementVariableName,
  in: aCollectionOfElementsThatAlsoHappensToHaveALongName
)

someAsynchronousAction.execute(withDelay: howManySeconds, context: actionContext) {
  (context, completion) in
  doSomething(withContext: context)
  completion()
}
```

#### Control Flow Statements

Indent the first continuation line to the token following `if`, `guard`, `while`, or `for`. Align syntactically parallel continuation lines to that same column (and +2 for nested expressions). Keep `else {` together for `guard`.

```swift
// Good
if aBooleanValueReturnedByAVeryLongOptionalThing() &&
   aDifferentBooleanValueReturnedByAVeryLongOptionalThing() &&
   yetAnotherBooleanValueThatContributesToTheWrapping() {
  doSomething()
}

if let value = aValueReturnedByAVeryLongOptionalThing(),
   let value2 = aDifferentValueReturnedByAVeryLongOptionalThing() {
  doSomething()
}

if let value = aValueReturnedByAVeryLongOptionalThing(),
   let value2 = aDifferentValueReturnedByAVeryLongOptionalThingThatForcesTheBraceToBeWrapped()
{
  doSomething()
}

guard let value = aValueReturnedByAVeryLongOptionalThing(),
      let value2 = aDifferentValueReturnedByAVeryLongOptionalThing() else {
  doSomething()
}

guard let value = aValueReturnedByAVeryLongOptionalThing(),
      let value2 = aDifferentValueReturnedByAVeryLongOptionalThing()
else {
  doSomething()
}

for element in collection
    where element.happensToHaveAVeryLongPropertyNameThatYouNeedToCheck {
  doSomething()
}
```

#### Other Expressions

Indent wrapped continuation lines in increments of **+2** (same level for parallel elements; split overly long expressions into temporary variables).

```swift
// Good
let result = anExpression + thatIsMadeUpOf * aLargeNumber +
  ofTerms / andTherefore % mustBeWrapped + (
    andWeWill - keepMakingItLonger * soThatWeHave / aContrivedExample)

// Bad
let result = anExpression + thatIsMadeUpOf * aLargeNumber +
    ofTerms / andTherefore % mustBeWrapped + (
        andWeWill - keepMakingItLonger * soThatWeHave / aContrivedExample)
```

### Horizontal Whitespace

Apart from literals and comments, place a single space in these places **only**:

1. Between a control-flow keyword (`if`, `guard`, `while`, `switch`) and a following `(`.
2. Before `{`, after `{` when followed by code on the same line, and before `}` when preceded by code on the same line.
3. On both sides of binary/ternary operators and operator-like symbols (`=`, `&` in protocol compositions, operator declaration symbols like `func == (`, and `->`).
   - **Exception:** No spaces around `.` for member access.
   - **Exception:** No spaces around range operators `...` and `..<`.
4. After (never before) `,` in parameter lists and tuple/array/dictionary literals.
5. After (never before) `:` in inheritance/conformance lists, generic constraints, argument/tuple labels, type annotations, shorthand dictionary types, and dictionary literals.
6. Outside (never inside) brackets of array/dictionary literals and parentheses of tuple literals.

```swift
// Good
if (x == 0 && y == 0) || z == 0 {
  // ...
}
let nonNegativeCubes = numbers.map { $0 * $0 * $0 }.filter { $0 >= 0 }
var x = 5
func sum(_ numbers: [Int], initialValue: Int = 0) -> Int { ... }
func sayHappyBirthday(to person: NameProviding & AgeProviding) { ... }
static func == (lhs: MyType, rhs: MyType) -> Bool { ... }
let width = view.bounds.width
for number in 1...5 { ... }
let substring = string[index..<string.endIndex]
let numbers = [1, 2, 3]
struct HashTable: Collection { ... }
struct AnyEquatable<Wrapped: Equatable>: Equatable { ... }
let tuple: (x: Int, y: Int)
let number: Int = 5
var nameAgeMap: [String: Int] = [:]
let ages = ["Ed": 40, "Timmy": 9]

// Bad
if(x == 0 && y == 0) || z == 0 { ... }
let nonNegativeCubes = numbers.map{$0 * $0 * $0}.filter{$0 >= 0}
var x=5
func sum(_ numbers:[Int], initialValue: Int=0)->Int { ... }
func sayHappyBirthday(to person: NameProviding&AgeProviding) { ... }
static func ==(lhs: MyType, rhs: MyType) -> Bool { ... }
let width = view . bounds . width
for number in 1 ... 5 { ... }
let numbers = [ 1 , 2 , 3 ]
struct HashTable : Collection { ... }
let ages = ["Ed" : 40, "Timmy":9]
```

### Horizontal Alignment

Horizontal alignment (padding spaces to line up tokens across adjacent lines) is forbidden except for obviously tabular data.

```swift
// Good
struct DataPoint {
  var value: Int
  var primaryColor: UIColor
}

// Bad
struct DataPoint {
  var value:        Int
  var primaryColor: UIColor
}
```

### Vertical Whitespace

Use a single blank line:
- Between consecutive type members (optional between single-line stored properties, single-line enum cases, or tightly paired backing + computed properties).
- Sparingly between statements to separate logical sections.
- Optionally before the first or after the last member of a type.

Avoid unnecessary multiple consecutive blank lines.

### Parentheses

Never wrap the top-level condition of `if`, `guard`, `while`, or `switch` in parentheses. Keep grouping parentheses in complex expressions when precedence could be misread.

```swift
// Good
if x == 0 {
  print("x is zero")
}

if (x == 0 || y == 1) && z == 2 {
  print("...")
}

// Bad
if (x == 0) {
  print("x is zero")
}

if ((x == 0 || y == 1) && z == 2) {
  print("...")
}
```

---

## Formatting Specific Constructs

### Properties and Variables

- Declare local variables close to their first use to minimize scope.
- Declare one variable per `let` or `var` statement, except for tuple destructuring.

```swift
// Good
var a = 5
var b = 10
let (quotient, remainder) = divide(100, 9)

// Bad
var a = 5, b = 10
```

### Switch Statements

Align `case` (and `default`) with `switch`; indent case bodies +2 spaces.

```swift
// Good
switch order {
case .ascending:
  print("Ascending")
case .descending:
  print("Descending")
case .same:
  print("Same")
}

// Bad (extra indent on case)
switch order {
  case .ascending:
    print("Ascending")
  case .descending:
    print("Descending")
}

// Bad (no indent on body)
switch order {
case .ascending:
print("Ascending")
case .descending:
print("Descending")
}
```

### Enum Cases

- Prefer one `case` per line. Comma-delimited cases are allowed only when no case has associated or raw values and all cases fit on one line.
- If all cases are `indirect`, mark the `enum` itself `indirect` instead of each case.
- Never write empty `()` on cases without associated values.
- Order cases logically (e.g., numerically by raw value with blank-line groupings), or lexicographically if no natural order exists.

```swift
// Good
public enum Token {
  case comma
  case semicolon
  case identifier(String)
}

public enum SimpleToken {
  case comma, semicolon, identifier
}

public indirect enum DependencyGraphNode {
  case userDefined(dependencies: [DependencyGraphNode])
  case synthesized(dependencies: [DependencyGraphNode])
}

public enum BinaryTree<Element> {
  indirect case node(element: Element, left: BinaryTree, right: BinaryTree)
  case empty
}

public enum HTTPStatus: Int {
  case ok = 200

  case badRequest = 400
  case notAuthorized = 401
  case forbidden = 403
  case notFound = 404

  case internalServerError = 500
}

// Bad
public enum Token {
  case comma, semicolon, identifier(String)
}

public enum DependencyGraphNode {
  indirect case userDefined(dependencies: [DependencyGraphNode])
  indirect case synthesized(dependencies: [DependencyGraphNode])
}

public enum BinaryTree<Element> {
  indirect case node(element: Element, left: BinaryTree, right: BinaryTree)
  case empty()
}
```

### Trailing Closures

- Do not overload functions such that two overloads differ **only** by the trailing closure argument label (it makes trailing closure calls ambiguous).
- If a call has multiple closure arguments, pass **all** of them labeled inside parentheses (do not use trailing closure syntax).
- If a function has a single final closure argument, always use trailing closure syntax — except to disambiguate overloads or inside control-flow conditions where `{` would parse as the statement body.
- Omit empty `()` when a trailing closure is the only argument.

```swift
// Good
func greetEnthusiastically(_ nameProvider: () -> String) { ... }
func greetApathetically(_ nameProvider: () -> String) { ... }
greetEnthusiastically { "John" }

UIView.animate(
  withDuration: 0.5,
  animations: {
    // ...
  },
  completion: { finished in
    // ...
  })

Timer.scheduledTimer(timeInterval: 30, repeats: false) { timer in
  print("Timer done!")
}

if let firstActive = list.first(where: { $0.isActive }) {
  process(firstActive)
}

let squares = [1, 2, 3].map { $0 * $0 }

// Bad
func greet(enthusiastically nameProvider: () -> String) { ... }
func greet(apathetically nameProvider: () -> String) { ... }
greet { "John" }  // Ambiguous

UIView.animate(
  withDuration: 0.5,
  animations: {
    // ...
  }) { finished in
    // ...
  }

Timer.scheduledTimer(timeInterval: 30, repeats: false, block: { timer in
  print("Timer done!")
})

let squares = [1, 2, 3].map({ $0 * $0 })
let squares = [1, 2, 3].map() { $0 * $0 }
```

### Trailing Commas

Require trailing commas in multi-line array and dictionary literals where each element is on its own line.

```swift
// Good
let configurationKeys = [
  "bufferSize",
  "compression",
  "encoding",
]

// Bad
let configurationKeys = [
  "bufferSize",
  "compression",
  "encoding"
]
```

### Numeric Literals

Group digits with `_` for readability in long numeric literals with numeric value or domain grouping: 3 digits for decimal, 4 for hex, 4 or 8 for binary, or 3 for octal permissions. Do not group opaque identifiers without numeric meaning.

### Attributes

- Write parameterized attributes (e.g., `@available(...)`, `@objc(...)`) on their own line immediately before the declaration, lexicographically ordered, at the same indentation.
- Parameterless attributes (e.g., `@objc`, `@IBOutlet`, `@NSManaged`) are lexicographically ordered and may sit on the same line as the declaration **only** if they do not force the declaration to wrap.

```swift
// Good
@available(iOS 15.0, *)
public func coolNewFeature() {
  // ...
}

public class MyViewController: UIViewController {
  @IBOutlet private var tableView: UITableView!
}

// Bad
@available(iOS 15.0, *) public func coolNewFeature() {
  // ...
}
```

---

## Naming

### Apple's API Design Guidelines

Follow Apple's [Swift API Design Guidelines](https://swift.org/documentation/api-design-guidelines/) in full: clarity at the point of use, `UpperCamelCase` for types and protocols, `lowerCamelCase` for everything else, grammatical method/argument phrasing, mutating (`sort()`) vs non-mutating (`sorted()`) naming pairs, and omitting needless words.

### Access Control Over Naming Conventions

Use Swift access control (`internal`, `fileprivate`, `private`) rather than leading underscores to hide implementation details. Only use a leading underscore when a symbol must be `public` across module boundaries due to language limitations.

### Identifiers

Use 7-bit ASCII identifiers by default. Unicode identifiers are permitted only when they carry standard domain meaning (e.g., mathematical symbols like `Δx`); never use emoji as identifiers.

```swift
// Good
let smile = "😊"
let deltaX = newX - previousX
let Δx = newX - previousX

// Bad
let 😊 = "😊"
```

### Initializers

Name initializer parameters identically to the stored properties they initialize, and use explicit `self.` to assign them.

```swift
// Good
public struct Person {
  public let name: String
  public let phoneNumber: String

  public init(name: String, phoneNumber: String) {
    self.name = name
    self.phoneNumber = phoneNumber
  }
}

// Bad
public struct Person {
  public let name: String
  public let phoneNumber: String

  public init(name otherName: String, phoneNumber otherPhoneNumber: String) {
    name = otherName
    phoneNumber = otherPhoneNumber
  }
}
```

### Static and Class Properties

Do not suffix static/class properties returning instances of the declaring type with the type name. Common names for shared instances are `shared` and `default`.

```swift
// Good
public class UIColor {
  public class var red: UIColor { ... }
}

public class URLSession {
  public class var shared: URLSession { ... }
}

// Bad
public class UIColor {
  public class var redColor: UIColor { ... }
}

public class URLSession {
  public class var sharedSession: URLSession { ... }
}
```

### Global Constants

Use `lowerCamelCase` for global constants. Never use Hungarian prefixes (`k`, `g`) or `SCREAMING_SNAKE_CASE`.

```swift
// Good
let secondsPerMinute = 60

// Bad
let SecondsPerMinute = 60
let kSecondsPerMinute = 60
let gSecondsPerMinute = 60
let SECONDS_PER_MINUTE = 60
```

### Delegate Methods

All delegate/data-source methods pass the source object as the first argument:
- **Source object is the only argument:**
  - Returns `Void`: base name is source type + indicative verb phrase; argument unlabeled (`func scrollViewDidBeginScrolling(_ scrollView: UIScrollView)`).
  - Returns `Bool`: base name is source type + indicative/conditional verb phrase; argument unlabeled (`func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool`).
  - Returns another value: base name is noun phrase; argument labeled with preposition (`func numberOfSections(in scrollView: UIScrollView) -> Int`).
- **Additional arguments after source object:** base name is the source type alone, first argument unlabeled, and the second argument label carries the verb phrase (`Void`/`Bool`) or noun phrase + preposition (value query):

```swift
// Good
func tableView(
  _ tableView: UITableView,
  willDisplayCell cell: UITableViewCell,
  forRowAt indexPath: IndexPath)

func tableView(
  _ tableView: UITableView,
  shouldSpringLoadRowAt indexPath: IndexPath,
  with context: UISpringLoadedInteractionContext
) -> Bool

func tableView(
  _ tableView: UITableView,
  heightForRowAt indexPath: IndexPath
) -> CGFloat
```

---

## Programming Practices

Core themes: avoid redundancy, avoid ambiguity, and prefer implicitness unless being explicit improves clarity or removes ambiguity.

### Compiler Warnings

Code should compile with zero warnings. Remove all actionable warnings (the only reasonable exception is temporary deprecation warnings during a migration).

### Initializers

- Rely on Swift's synthesized memberwise `init` on `struct`s when an explicit (e.g., `public`) initializer is not required.
- Never call `ExpressibleBy*Literal` initializers directly; use type annotations or `as`.
- Omit `.init(...)` when calling an initializer on a concrete type name. Use `.init` only on metatype variables or when passing an initializer as a function value.

```swift
// Good
struct Kilometers: ExpressibleByIntegerLiteral {
  init(integerLiteral value: Int) { ... }
}
let k1: Kilometers = 10
let k2 = 10 as Kilometers

let x = MyType(arguments)
let type = lookupType(context)
let y = type.init(arguments)
let z = makeValue(factory: MyType.init)

// Bad
let k = Kilometers(integerLiteral: 10)
let x = MyType.init(arguments)
```

### Read-Only Computed Properties

Omit the `get` block for read-only computed properties.

```swift
// Good
var totalCost: Int {
  return items.sum { $0.cost }
}

// Bad
var totalCost: Int {
  get {
    return items.sum { $0.cost }
  }
}
```

### Types with Shorthand Names

- Always use shorthand `[Element]`, `[Key: Value]`, and `Wrapped?` unless the compiler requires the long form (e.g., `Array<Element>.Index`).
- In function types/closures, write `() -> Void` (never `() -> ()` or `Void -> Result`). In `func` declarations returning nothing, omit `-> Void` entirely.

```swift
// Good
func enumeratedDictionary<Element>(
  from values: [Element],
  start: Array<Element>.Index? = nil
) -> [Int: Element] { ... }

func doSomething() { ... }
let callback: () -> Void

// Bad
func enumeratedDictionary<Element>(
  from values: Array<Element>,
  start: Optional<Array<Element>.Index> = nil
) -> Dictionary<Int, Element> { ... }

func doSomething() -> Void { ... }
func doSomething2() -> () { ... }
let callback: () -> ()
```

### Optional Types

- Avoid sentinel values (such as `-1` for "not found"); return `Optional` (`T?`) to represent absence of a value or a single, obvious domain failure (e.g., failable `init?`).
- When testing only whether an `Optional` is non-`nil` without using the wrapped value, compare to `nil` rather than binding to `_`.

```swift
// Good
func index(of thing: Thing, in things: [Thing]) -> Int? { ... }

if let index = index(of: thing, in: lotsOfThings) {
  use(index)
}

struct Int17 {
  init?(_ string: String) { ... }
}

if value != nil {
  print("value was not nil")
}

// Bad
func index(of thing: Thing, in things: [Thing]) -> Int { ... }
if index(of: thing, in: lotsOfThings) != -1 { ... }

if let _ = value {
  print("value was not nil")
}
```

### Error Types

- Use `Error` types and `throws` when an operation has multiple failure modes, cleanly separating normal control flow from error handling (`do`-`catch`, propagation with `throws`, or `try?`).
- Forbid `try!` in production code (use `do`-`catch` or `try?`, or fail with context).
  - **Exceptions:** unit tests, and single self-contained expressions that can only fail due to programmer error on a literal (e.g., `let regex = try! NSRegularExpression(pattern: "a*b+c?")`). Never use `try!` on dynamic or user-provided input.

```swift
// Good
struct Document {
  enum ReadError: Error {
    case notFound
    case permissionDenied
    case malformedHeader
  }

  init(path: String) throws { ... }
}

do {
  let document = try Document(path: "important.data")
} catch Document.ReadError.notFound {
  // ...
} catch Document.ReadError.permissionDenied {
  // ...
} catch {
  // ...
}
```

### Force Unwrapping and Force Casts

- Strongly discourage `!` force-unwrapping and `as!` force-casting. Prefer safe unwrapping (`guard let`, `if let`, `??`, `as?`).
- If a force-unwrap/cast is genuinely unavoidable in production code and the invariant is not immediately obvious from adjacent lines, document the exact invariant ensuring safety.
- Force-unwraps are permitted in unit tests where a crash is the desired failure behavior.

### Implicitly Unwrapped Optionals

Avoid implicitly unwrapped optionals (`T!`) in favor of non-optionals or regular `T?`. Permitted exceptions:
- UI lifecycle-bound properties (e.g., `@IBOutlet`, views initialized in `viewDidLoad`).
- Unannotated Objective-C APIs (contain them at the boundary; do not propagate `T!` through domain abstractions).
- Unit test fixtures initialized in `setUp()`.

### Access Levels

- Omitting `internal` (the default) is permitted.
- Never place an access-level modifier (`public`, `private`, etc.) on a file-level `extension` declaration; specify access levels on individual members instead so each member's visibility is explicit at its declaration.

```swift
// Good
extension String {
  public var isUppercase: Bool { ... }
  public var isLowercase: Bool { ... }
}

// Bad
public extension String {
  var isUppercase: Bool { ... }
  var isLowercase: Bool { ... }
}
```

### Nesting and Namespacing

- Nest scoped helper types and error enums inside their owning type rather than prefixing top-level names. (Protocols cannot be nested, so delegate protocols remain top-level.)
- Use a caseless `enum` as a namespace for grouping static constants or helper functions (cannot be instantiated, no `private init()` boilerplate needed).

```swift
// Good
class Parser {
  enum Error: Swift.Error {
    case invalidToken(String)
    case unexpectedEOF
  }

  func parse(text: String) throws { ... }
}

enum Dimensions {
  static let tileMargin: CGFloat = 8
  static let tilePadding: CGFloat = 4
  static let tileContentSize = CGSize(width: 80, height: 64)
}

// Bad
enum ParseError: Error {
  case invalidToken(String)
  case unexpectedEOF
}

struct Dimensions {
  private init() {}

  static let tileMargin: CGFloat = 8
  static let tilePadding: CGFloat = 4
  static let tileContentSize = CGSize(width: 80, height: 64)
}
```

### `guard` for Early Exits

Use `guard` (and `guard`-`continue` in loops) for early exits so preconditions stay next to their failure paths and the happy path stays flush left. Some nesting is normal and inevitable; only flatten (or extract a helper) when it genuinely improves readability. When modifying existing code, avoid wrapping an existing block in a new `if` just to minimize the diff—refactor the surrounding flow so it stays flat.

```swift
// Good
func discombobulate(_ values: [Int]) throws -> Int {
  guard let first = values.first else {
    throw DiscombobulationError.arrayWasEmpty
  }
  guard first >= 0 else {
    throw DiscombobulationError.negativeEnergy
  }

  var result = 0
  for value in values {
    result += invertedCombobulatoryFactor(of: value)
  }
  return result
}

// Bad
func discombobulate(_ values: [Int]) throws -> Int {
  if let first = values.first {
    if first >= 0 {
      var result = 0
      for value in values {
        result += invertedCombobulatoryFactor(of: value)
      }
      return result
    } else {
      throw DiscombobulationError.negativeEnergy
    }
  } else {
    throw DiscombobulationError.arrayWasEmpty
  }
}
```

Combine optional bindings and conditions in a single `guard` to avoid nested `if let` blocks inside loops:

```swift
// Good
for message in messages {
  guard let payload = message.payload, !payload.isExpired else {
    continue
  }
  dispatch(payload)
}

// Bad
for message in messages {
  if let payload = message.payload {
    if !payload.isExpired {
      dispatch(payload)
    }
  }
}
```

### `for`-`where` Loops

When an entire `for` loop body is a single `if` filtering the element, move the condition into a `where` clause.

```swift
// Good
for item in collection where item.hasProperty {
  // ...
}

// Bad
for item in collection {
  if item.hasProperty {
    // ...
  }
}
```

### `fallthrough` in `switch` Statements

Never write a `case` whose body contains only `fallthrough`. Combine patterns with ranges or comma-delimited lists instead. (`fallthrough` after executing real statements is permitted.)

```swift
// Good
switch value {
case 1: print("one")
case 2...4: print("two to four")
case 5, 7: print("five or seven")
default: break
}

// Bad
switch value {
case 1: print("one")
case 2: fallthrough
case 3: fallthrough
case 4: print("two to four")
case 5: fallthrough
case 7: print("five or seven")
default: break
}
```

### Pattern Matching

- Place `let`/`var` individually before each bound variable (never distribute `case let .foo(a, b)` across the whole pattern, which can accidentally shadow an existing local variable you meant to match by value).
- Omit redundant associated-value/tuple labels when binding to a variable with the same name.

```swift
// Good
let label = "goodbye"

switch DataPoint.labeled("hello", 100) {
case .labeled(label, let value):
  // Matches only label == "goodbye".
case .labeled(let label, let value):
  // Binds new local `label` and `value`.
}

switch treeNode {
case .subtree(let left, let right):
  // ...
case .leaf(let element):
  // ...
}

// Bad
switch DataPoint.labeled("hello", 100) {
case let .labeled(label, value):
  // Accidentally shadows `label`.
}

switch treeNode {
case .subtree(left: let left, right: let right):
  // ...
case .leaf(element: let element):
  // ...
}
```

### Tuple Patterns

Never use labels on the left-hand side of a tuple destructuring assignment (they look like type annotations and can declare misleading variable names).

```swift
// Good
let (a, b) = (y: 4, x: 5.0)

// Bad
let (x: a, y: b) = (y: 4, x: 5.0)
let (x: Int, y: Double) = (y: 4, x: 5.0)
```

### Numeric and String Literals

When initializing a non-default literal type (such as `Int32`, `UInt64`, `Character`, or `UnicodeScalar`) that cannot be inferred from context, use an explicit type annotation or `as` coercion — not initializer syntax, which can cause overflow compile errors or unnecessary runtime allocations/traps.

```swift
// Good
let x1 = 50
let x2: Int32 = 50
let x3 = 50 as Int32

let y1 = "a"
let y2: Character = "a"
let y3 = "a" as Character
let y4: UnicodeScalar = "a"
let y5 = "a" as UnicodeScalar

writeByte(50)  // Inferred as UInt8 from parameter type.

// Bad
let a1 = UInt64(0x8000_0000_0000_0000)  // Fails: doesn't fit in signed Int first.
let b = Character("a")                  // Allocates a String at runtime.
let c = Character("ab")                 // Traps at runtime instead of compile error.
```

### Playground Literals

Never use `#colorLiteral(...)`, `#imageLiteral(...)`, or `#fileLiteral(...)` in production code.

```swift
// Good
let color = UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

// Bad
let color = #colorLiteral(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
```

### Trapping vs. Overflowing Arithmetic

Use standard trapping operators (`+`, `-`, `*`, `<<`, `>>`) by default so overflow cannot silently corrupt state. Reserve masking operators (`&+`, `&-`, `&*`) for modular arithmetic (hashing, cryptography, big-integer math) or proven-safe performance-critical code (prefer debug preconditions alongside them).

```swift
// Good
let newBankBalance = oldBankBalance + recentHugeProfit

var hashValue: Int {
  return foo.hashValue &+ 31 &* (bar.hashValue &+ 31 &* baz.hashValue)
}

// Bad
let newBankBalance = oldBankBalance &+ recentHugeProfit
```

### Defining and Overloading Operators

- Avoid defining custom operators unless the operator has a well-established domain meaning (e.g., matrix dot/cross products) and substantially improves readability over a named method. Never invent ad-hoc operators for general tasks (such as JSON decoding). Wrap third-party custom-operator APIs in readable methods when practical.
- Overload existing operators only when semantically equivalent to standard library usage (e.g., `Equatable`, `Hashable`, numeric/matrix arithmetic), not to repurpose `+`/`*` for unrelated DSLs.

---

## Comments (Reconciled with `AGENTS.md`)

Per repository `AGENTS.md`, **write no comments or documentation comments by default** — rely on clear naming, types, structure, and behavioral tests. Only add a comment when non-obvious context or a safety invariant is strictly necessary (or a brief reason on a last-resort lint suppression).

When a comment is strictly necessary:
- Use `//` (never C-style `/* ... */`) for non-documentation comments.
- For end-of-line comments, use at least two spaces before `//` and exactly one space after `//`.
- If a documentation comment is ever genuinely needed for non-obvious domain semantics, use `///` (never `/** ... */`), begin with a concise single-sentence summary without redundant prefixes ("This method..."), and use `- Parameter` (singular) / `- Parameters:` (plural) / `- Returns:` / `- Throws:` only where non-obvious.
