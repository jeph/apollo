---
name: kotlin-best-practices
description: Use whenever writing or modifying Kotlin code.
---

# Kotlin Best Practices

Distilled from Google's official [Kotlin Style Guide](https://developer.android.com/kotlin/style-guide).

> **Apollo precedence:** Repository `AGENTS.md` overrides this guide on any conflict:
> - **No comments by default** — rely on clear naming, types, and structure; add a comment only when non-obvious context is strictly necessary. Mandatory KDoc rules for `public`/`protected` types and members from the upstream guide are omitted. Tests serve as living documentation with behavioral sentence names.
> - **No lint suppressions as escape hatches** — never suppress linter, formatter, or type-checker rules (such as `@Suppress(...)`) as an escape hatch; refactor to satisfy checks cleanly, and only suppress narrowly with a brief reason as a last resort.
> - **Architecture** — feature-first layout (vertical slices), Hexagonal Architecture (domain core isolated from external frameworks, storage, transport, or platform SDKs), and explicit dependency injection.

---

## Source Files

All source files must be encoded as UTF-8.

### Naming

If a source file contains only a single top-level class, the file name reflects the case-sensitive class name plus the `.kt` extension. Otherwise, if a source file contains multiple top-level declarations, choose a name describing the contents, apply `PascalCase` (`camelCase` is acceptable if the filename is plural), and append `.kt`.

```kotlin
// MyClass.kt
class MyClass { }
```

```kotlin
// Bar.kt
class Bar { }

fun Runnable.toBar(): Bar = Bar()
```

```kotlin
// Map.kt
fun <T, O> Set<T>.map(func: (T) -> O): List<O> = emptyList()
fun <T, O> List<T>.map(func: (T) -> O): List<O> = emptyList()
```

```kotlin
// extensions.kt
fun MyClass.process() = { /* ... */ }
fun MyResult.print() = { /* ... */ }
```

### Special Characters

#### Whitespace characters

Aside from the line terminator sequence, the ASCII horizontal space character (`0x20`) is the only whitespace character that appears anywhere in a source file:
- Escape all other whitespace characters in string and character literals.
- Never use tab characters for indentation.

#### Special escape sequences

For any character that has a special escape sequence (`\b`, `\n`, `\r`, `\t`, `\'`, `\"`, `\\`, and `\$`), use that sequence rather than the corresponding Unicode escape (e.g., `\u000a`).

#### Non-ASCII characters

For remaining non-ASCII characters, use either the actual Unicode character (e.g., `∞`) or the equivalent Unicode escape (e.g., `\u221e`), whichever makes the code easier to read. Discourage Unicode escapes for printable characters anywhere, and strongly discourage them outside string literals and comments.

| Example | Discussion |
| --- | --- |
| `val unitAbbrev = "μs"` | Best: perfectly clear without a comment. |
| `val unitAbbrev = "\u03bcs" // μs` | Poor: no reason to escape a printable character. |
| `val unitAbbrev = "\u03bcs"` | Poor: the reader has no idea what this is. |
| `return "\ufeff" + content` | Good: use escapes for non-printable characters, and comment only if necessary. |

### Structure

A `.kt` file comprises the following sections, in order, separated by exactly one blank line:
1. File-level annotations
2. Package statement
3. Import statements
4. Top-level declarations

#### File-level annotations

Place annotations with the `file` use-site target at the top of the file before the `package` declaration.

#### Package statement

The `package` statement is not subject to the column limit and is never line-wrapped.

#### Import statements

- Group imports for classes, functions, and properties together in a single list, sorted in ASCII order.
- Wildcard imports (of any type) are not allowed.
- Import statements are not subject to the column limit and are never line-wrapped.

#### Top-level declarations

- Focus each file's contents on a single theme (such as a single public type or a set of extension functions performing the same operation on multiple receiver types). Separate unrelated declarations into their own files and minimize public declarations within a single file.
- Order declarations logically from top to bottom so higher declarations inform understanding of those below them. Never append new functions chronologically at the end of a file.

#### Class member ordering

Order members within a class using the same logical top-to-bottom rules as top-level declarations.

---

## Formatting

### Braces

Braces are not required for `when` branches and `if` expressions that have no more than one `else` branch and fit on a single line.

```kotlin
// Good
if (string.isEmpty()) return

val result =
    if (string.isEmpty()) DEFAULT_VALUE else string

when (value) {
    0 -> return
    // ...
}
```

Otherwise, braces are required for all `if`, `for`, `when` branch, `do`, and `while` statements and expressions, even when the body is empty or contains a single statement.

```kotlin
// Bad
if (string.isEmpty())
    return

// Good
if (string.isEmpty()) {
    return
}

// Bad
if (string.isEmpty()) return
else doLotsOfProcessingOn(string, otherParametersHere)

// Good
if (string.isEmpty()) {
    return
} else {
    doLotsOfProcessingOn(string, otherParametersHere)
}
```

#### Non-empty blocks

Follow Kernighan and Ritchie style ("Egyptian brackets") for non-empty blocks and block-like constructs:
- No line break before the opening brace.
- Line break after the opening brace.
- Line break before the closing brace.
- Line break after the closing brace only if it terminates a statement or the body of a function, constructor, or named class (no line break when followed by `else` or a comma).

```kotlin
// Good
return Runnable {
    while (condition()) {
        foo()
    }
}
```

```kotlin
// Good
return object : MyClass() {
    override fun foo() {
        if (condition()) {
            try {
                something()
            } catch (e: ProblemException) {
                recover()
            }
        } else if (otherCondition()) {
            somethingElse()
        } else {
            lastThing()
        }
    }
}
```

#### Empty blocks

Empty blocks and block-like constructs must also follow K&R style.

```kotlin
// Bad
try {
    doSomething()
} catch (e: Exception) {}

// Good
try {
    doSomething()
} catch (e: Exception) {
}
```

#### Expressions

An `if`/`else` expression may omit braces only if the entire expression fits on one line.

```kotlin
// Good
val value = if (string.isEmpty()) 0 else 1

// Bad
val value = if (string.isEmpty())
    0
else
    1

// Good
val value = if (string.isEmpty()) {
    0
} else {
    1
}
```

### Indentation

Each time a new block or block-like construct opens, increase the indent by 4 spaces. When the block ends, return to the previous indent level. Indentation applies to both code and comments throughout the block.

### One Statement Per Line

Follow each statement with a line break. Do not use semicolons.

### Line Wrapping

Code has a column limit of 100 characters. Wrap any line that would exceed this limit, with these exceptions:
- Lines where obeying the column limit is not possible (for example, a long URL).
- `package` and `import` statements.
- Command lines in a comment intended to be copied and pasted into a shell.

#### Where to break

Prefer breaking at a higher syntactic level, prioritizing clarity over minimizing line count:
- When breaking at an operator or infix function name, break **after** the operator or infix function name.
- When breaking at `.`, `?.`, or `::` (member reference), break **before** the symbol.
- Keep a method or constructor name attached to the opening parenthesis `(` that follows it.
- Keep a comma `,` attached to the token that precedes it.
- Keep a lambda arrow `->` attached to the argument list that precedes it.

### Functions

When a function signature does not fit on a single line, place each parameter declaration on its own line with a single indent (+4 spaces). Place the closing parenthesis `)` and return type on their own line with no additional indent.

```kotlin
// Good
fun <T> Iterable<T>.joinToString(
    separator: CharSequence = ", ",
    prefix: CharSequence = "",
    postfix: CharSequence = ""
): String {
    // ...
}
```

#### Expression functions

When a function contains only a single expression, represent it as an expression function.

```kotlin
// Before
override fun toString(): String {
    return "Hey"
}

// Good
override fun toString(): String = "Hey"
```

### Properties

When a property initializer does not fit on a single line, break after `=` and indent (+4 spaces).

```kotlin
// Good
private val defaultCharset: Charset? =
    EncodingRegistry.getInstance().getDefaultCharsetForPropertiesFiles(file)
```

For properties declaring a `get` and/or `set` function, place each on its own line with a normal indent (+4 spaces) and format them like functions.

```kotlin
// Good
var directory: File? = null
    set(value) {
        // ...
    }
```

Read-only properties may use the shorter single-line syntax when they fit on one line.

```kotlin
// Good
val defaultExtension: String get() = "kt"
```

### Whitespace

#### Vertical

Use a single blank line:
- Between consecutive members of a class (properties, constructors, functions, nested classes, etc.).
  - Exception: a blank line between consecutive properties with no other code between them is optional (use blank lines to form logical groupings or associate a property with its backing property).
  - Exception: enum constants (see Enum classes below).
- Between statements as needed to organize code into logical subsections.
- Optionally before the first statement in a function, before the first member of a class, or after the last member of a class.
- Between file structure sections.

Multiple consecutive blank lines are permitted but neither encouraged nor required.

#### Horizontal

Beyond what the language or other style rules require (and outside literals and comments), place a single ASCII space only in the following positions:

- Separating a reserved word (`if`, `for`, `catch`, etc.) from a following `(` on the same line:

```kotlin
// Bad
for(i in 0..1) {
}

// Good
for (i in 0..1) {
}
```

- Separating a reserved word (`else`, `catch`, etc.) from a preceding `}` on the same line:

```kotlin
// Bad
}else {
}

// Good
} else {
}
```

- Before any open curly brace `{`:

```kotlin
// Bad
if (list.isEmpty()){
}

// Good
if (list.isEmpty()) {
}
```

- On both sides of any binary operator and the lambda arrow `->`:

```kotlin
// Bad
val two = 1+1
ints.map { value->value.toString() }

// Good
val two = 1 + 1
ints.map { value -> value.toString() }
```

- **Not** around `::` (member reference), `.` (dot separator), or `..` (range operator):

```kotlin
// Bad
val toString = Any :: toString
it . toString()
for (i in 1 .. 4) {
    print(i)
}

// Good
val toString = Any::toString
it.toString()
for (i in 1..4) {
    print(i)
}
```

- Before a colon `:` only in class supertype declarations, generic upper-bound constraints, and `where` clauses:

```kotlin
// Bad
class Foo: Runnable
fun <T: Comparable<T>> max(a: T, b: T)
fun <T> max(a: T, b: T) where T: Comparable<T>

// Good
class Foo : Runnable
fun <T : Comparable<T>> max(a: T, b: T)
fun <T> max(a: T, b: T) where T : Comparable<T> {}
```

- After a comma `,` or colon `:`:

```kotlin
// Bad
val oneAndTwo = listOf(1,2)
class Foo :Runnable

// Good
val oneAndTwo = listOf(1, 2)
class Foo : Runnable
```

- On both sides of `//` for an end-of-line comment (multiple spaces are allowed but not required):

```kotlin
// Bad
var debugging = false//disabled by default

// Good
var debugging = false // disabled by default
```

### Specific Constructs

#### Enum classes

An enum with no functions and no documentation on its constants may be formatted on a single line.

```kotlin
// Good
enum class Answer { YES, NO, MAYBE }
```

When constants are placed on separate lines, omit blank lines between them except where a constant defines a body.

```kotlin
// Good
enum class Answer {
    YES,
    NO,

    MAYBE {
        override fun toString() = """¯\_(ツ)_/¯"""
    }
}
```

All other class formatting rules apply to enum classes.

#### Annotations

Place member or type annotations on separate lines immediately before the annotated construct.

```kotlin
// Good
@Retention(SOURCE)
@Target(FUNCTION, PROPERTY_SETTER, FIELD)
annotation class Global
```

Annotations without arguments may be placed together on a single line.

```kotlin
// Good
@JvmField @Volatile
var disposable: Disposable? = null
```

A single annotation without arguments may be placed on the same line as the declaration.

```kotlin
// Good
@Volatile var disposable: Disposable? = null

@Test fun selectAll() {
    // ...
}
```

Use `@[...]` syntax only with an explicit use-site target and only to combine 2 or more annotations without arguments on a single line.

```kotlin
// Good
@field:[JvmField Volatile]
var disposable: Disposable? = null
```

#### Implicit return and property types

When an expression function body or property initializer is a scalar value or its type is clearly inferred from the body, the explicit type may be omitted. Retain explicit types when they are part of a library's public API.

```kotlin
// Good (explicit type omitted when clearly inferred)
override fun toString() = "Hey"

private val ICON = IconLoader.getIcon("/icons/kotlin.png")
```

---

## Naming

Identifiers use only ASCII letters and digits, and underscores only in the specific cases below (matching `\w+`). Do not use Hungarian notation or special prefixes/suffixes such as `name_`, `mName`, `s_name`, or `kName` (except backing properties).

### Package Names

Use all lowercase letters with consecutive words concatenated together (no underscores, no camelCase).

```kotlin
// Good
package com.example.deepspace

// Bad
package com.example.deepSpace
package com.example.deep_space
```

### Type Names

- Write class names in `PascalCase` as nouns or noun phrases (e.g., `Character`, `ImmutableList`).
- Write interface names in `PascalCase` as nouns/noun phrases (e.g., `List`) or adjectives/adjective phrases (e.g., `Readable`).
- Name test classes after the class under test followed by `Test` (e.g., `HashTest`, `HashIntegrationTest`).

### Function Names

- Write function names in `camelCase` as verbs or verb phrases (e.g., `sendMessage`, `stop`).
- Underscores are permitted in test function names to separate logical components.

```kotlin
// Good
@Test fun pop_emptyStack() {
    // ...
}
```

- Name `@Composable` functions returning `Unit` in `PascalCase` as nouns, as if they were types.

```kotlin
// Good
@Composable
fun NameTag(name: String) {
    // ...
}
```

- Do not use spaces in backtick-quoted function names (not supported across all platforms).

```kotlin
// Bad
fun `test every possible case`() {}

// Good
fun testEveryPossibleCase() {}
```

### Constant Names

Use `UPPER_SNAKE_CASE` for constants: `val` properties with no custom `get`, whose contents are deeply immutable and whose functions have no detectable side effects (including immutable collections of immutable types, and scalar/string `const val`s).

- Define constants only inside an `object` or at the top level. Immutable properties defined inside a `class` must use non-constant (`camelCase`) names.
- Scalar and string constants must use the `const` modifier.

```kotlin
// Good
const val NUMBER = 5
val NAMES = listOf("Alice", "Bob")
val AGES = mapOf("Alice" to 35, "Bob" to 32)
val COMMA_JOINED = NAMES.joinToString(", ")
val EMPTY_ARRAY = arrayOf<SomeMutableType>()
```

### Non-Constant Names

Use `camelCase` nouns or noun phrases for instance properties, local properties, and parameters.

```kotlin
// Good
val variable = "var"
val nonConstScalar = "non-const"
val mutableCollection: MutableSet<String> = HashSet()
val mutableElements = listOf(mutableInstance)
val mutableValues = mapOf("Alice" to mutableInstance, "Bob" to mutableInstance2)
val logger = Logger.getLogger(MyClass::class.java.name)
val nonEmptyArray = arrayOf("these", "can", "change")
```

#### Backing properties

When a backing property is needed, give it the exact same name as the public property prefixed with a single underscore `_`.

```kotlin
// Good
private var _table: Map<String, Int>? = null

val table: Map<String, Int>
    get() {
        if (_table == null) {
            _table = HashMap()
        }
        return _table ?: throw AssertionError()
    }
```

### Type Variable Names

Name each type variable in one of two styles:
- A single capital letter, optionally followed by a single numeral (e.g., `E`, `T`, `X`, `T2`).
- A class-style name followed by capital `T` (e.g., `RequestT`, `FooBarT`).

### Camel Case

To convert an English phrase (including acronyms or constructs like "IPv6" or "iOS") predictably into `PascalCase` or `camelCase`:
1. Convert the phrase to plain ASCII and remove apostrophes (e.g., "Müller's algorithm" → "Muellers algorithm").
2. Split into words on spaces and remaining punctuation (such as hyphens); split words that already have conventional camel-case appearance in common usage (e.g., "AdWords" → "ad words"; words like "iOS" are not conventional camel case).
3. Lowercase everything (including acronyms), then uppercase the first character of every word (`PascalCase`) or every word except the first (`camelCase`).
4. Join all words into a single identifier.

| Prose form | Good | Bad |
| --- | --- | --- |
| "XML Http Request" | `XmlHttpRequest` | `XMLHTTPRequest` |
| "new customer ID" | `newCustomerId` | `newCustomerID` |
| "inner stopwatch" | `innerStopwatch` | `innerStopWatch` |
| "supports IPv6 on iOS" | `supportsIpv6OnIos` | `supportsIPv6OnIOS` |
| "YouTube importer" | `YouTubeImporter` | `YoutubeImporter` |

---

## Control Flow & Reducing Nesting

Some nesting is normal and inevitable; do not contort logic or over-fragment code just to eliminate shallow blocks. When nesting obscures the happy path, prefer Elvis early exits (`?: return` / `?: continue`), guard clauses, flat `when` expressions, or extracting a meaningful helper function. When modifying existing code, avoid wrapping an existing block in a new `if` or `?.let` just to minimize the diff—refactor the surrounding flow so it stays flat.

### Elvis Early Exits & Guard Clauses

Prefer `?: return` or `?: continue` over nested null checks or `?.let` pyramids.

```kotlin
// Good
fun sendReceipt(order: Order?): Boolean {
    if (order == null || !order.isPaid) return false
    val email = order.customerEmail ?: return false

    deliverEmail(email, order.summary)
    return true
}

// Bad
fun sendReceipt(order: Order?): Boolean {
    if (order != null) {
        if (order.isPaid) {
            order.customerEmail?.let { email ->
                deliverEmail(email, order.summary)
                return true
            }
        }
    }
    return false
}
```

### Flat `when` Expressions

Prefer a single `when` expression over nested `if`/`else` chains.

```kotlin
// Good
fun describeStatus(status: SyncStatus): String =
    when {
        !status.isConnected -> "Offline"
        status.pendingCount > 0 -> "Syncing ${status.pendingCount} items"
        else -> "Up to date"
    }

// Bad
fun describeStatus(status: SyncStatus): String {
    if (status.isConnected) {
        if (status.pendingCount > 0) {
            return "Syncing ${status.pendingCount} items"
        } else {
            return "Up to date"
        }
    } else {
        return "Offline"
    }
}
```

---

## Comments & KDoc (Reconciled with `AGENTS.md`)

Per `AGENTS.md`, **write no comments or KDoc by default** — do not add KDoc to `public` or `protected` types and members unless non-obvious context is strictly necessary.

When a KDoc block is strictly necessary, follow Google's formatting hygiene:
- Standard multi-line form (always acceptable) or single-line form when the entire block fits on one line and has no block tags:

```kotlin
/**
 * Multiple lines of KDoc text are written here,
 * wrapped normally.
 */
fun method(arg: String) {
    // ...
}

/** An especially short bit of KDoc. */
```

- Start with a concise summary fragment (noun or verb phrase, capitalized and punctuated like a sentence; avoid "A `Foo` is a..." or "This method returns...").
- Place one blank line (containing only the aligned leading `*`) between paragraphs and before block tags.
- Order standard block tags as `@constructor`, `@receiver`, `@param`, `@property`, `@return`, `@throws`, `@see`, never with an empty description, and indent continuation lines 4 spaces from the `@`.
