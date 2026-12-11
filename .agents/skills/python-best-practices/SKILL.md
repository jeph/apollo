---
name: python-best-practices
description: Use whenever writing or modifying Python code.
---

# Python Best Practices

Distilled from the [Google Python Style Guide](https://google.github.io/styleguide/pyguide.html) (CC-BY 3.0).

**Apollo precedence:** Where this guide conflicts with repository `AGENTS.md`, `AGENTS.md` always wins:
- **No comments or docstrings by default** (rely on clear naming, types, and structure; tests document behavior with `test_should_...` names).
- **Never suppress linter, formatter, or type-checker rules** (`# noqa`, `# type: ignore`, `# ty: ignore`) as an escape hatch; refactor instead.
- **Architecture:** Feature-first vertical slices, Hexagonal Architecture (Ports & Adapters), and explicit Dependency Injection.
- **Toolchain:** Python 3.11–3.14, `uv`, `ruff format`, `ruff check` (`select = ["ALL"]`), and strict `ty check`.

---

## 1. Imports & Packages

- **Import packages and modules only**—not individual classes, functions, or constants—so call sites show where each symbol lives (`module.Class`).
  - `import x` for packages/modules.
  - `from x import y` where `x` is the package prefix and `y` is the module name.
  - `from x import y as z` only when two modules share the name `y`, `y` collides with a local/public-API name, `y` is inconveniently long, or `y` is too generic in context (e.g., `from storage.file_system import options as fs_options`).
  - `import y as z` only for standard abbreviations (e.g., `import numpy as np`).
- **Exemptions:** Importing individual symbols (and multiple symbols on one line) is allowed and preferred from `typing`, `collections.abc`, and `typing_extensions`.
- **Full package paths only:** Never use relative imports, even within the same package. Never assume the script directory is on `sys.path`.

```python
# Good
from sound.effects import echo
...
echo.EchoFilter(input_data, output_data, delay=0.7, atten=4)
```

```python
# Good (even when this file lives in doctor/who/ alongside jodie.py)
import mypkg.config
from doctor.who import jodie

# Good (module-name form)
from mypkg import config
from doctor.who import jodie

# Bad (ambiguous relative-to-sys.path import)
import jodie
```

- **Formatting & ordering:** Place imports at the top of the file, one module per line (except typing exemptions). Group in order, sorted lexicographically (case-insensitive) by full package path:
  1. `from __future__ import ...`
  2. Standard library
  3. Third-party packages
  4. First-party repository sub-packages

```python
# Good
from collections.abc import Mapping, Sequence
import os
import sys
from typing import Any, NewType

# Bad
import os, sys
```

```python
# Good (grouped and sorted)
from __future__ import annotations

import collections
import queue
import sys

import bs4
import cryptography
import httpx

from book.genres import scifi
from myproject.backend import huxley
from myproject.backend.hgwells import time_machine
from otherproject.ai import mind
```

---

## 2. Exceptions & Assertions

- **Use built-in exceptions** when appropriate (e.g., `ValueError` for violated preconditions or invalid arguments).
- **Never use `assert` for precondition validation or control flow.** `assert` is not guaranteed to execute (stripped under `-O`); removing an `assert` must not break application logic. (`assert` is standard and expected in `pytest` tests.)

```python
# Good
def connect_to_next_port(self, minimum: int) -> int:
    if minimum < 1024:
        raise ValueError(f"Min. port must be at least 1024, not {minimum}.")
    port = self._find_next_open_port(minimum)
    if port is None:
        raise ConnectionError(
            f"Could not connect to service on port {minimum} or higher."
        )
    assert port >= minimum, f"Unexpected port {port} when minimum was {minimum}."
    return port

# Bad
def connect_to_next_port(self, minimum: int) -> int:
    assert minimum >= 1024, "Minimum port must be at least 1024."
    port = self._find_next_open_port(minimum)
    assert port is not None
    return port
```

- **Custom exceptions:** Inherit from an existing exception class, end names in `Error`, and avoid repeating the module name (prefer `foo.TimeoutError` over `foo.FooError`).
- **Never use bare `except:` or broad `except Exception:`** unless:
  - re-raising the exception, or
  - acting as an explicit isolation boundary (e.g., guarding a thread's outermost block) that logs and suppresses faults.
- **Minimize `try` block bodies** so unexpected errors from unrelated lines are not hidden. Use `finally` (or context managers) for cleanup.

---

## 3. Mutable Global State & Constants

- **Avoid mutable global state** (module-level variables or class attributes mutated at runtime); it breaks encapsulation, complicates testing, and causes import-time side effects.
- In the rare case global state is unavoidable, prefix it with `_` (internal) and expose access only through public functions or class methods.
- **Module-level constants** are encouraged and named `CAPS_WITH_UNDER` (public) or `_CAPS_WITH_UNDER` (internal):

```python
_MAX_HOLY_HANDGRENADE_COUNT = 3
SIR_LANCELOTS_FAVORITE_COLOR = "blue"
```

---

## 4. Nested Definitions & Lexical Scoping

- **Nested functions and classes** are allowed when closing over a local variable other than `self` or `cls` (e.g., decorators, small closures). Inner classes are fine.
- **Do not nest a function merely to hide it** from callers; define it at module level with a leading `_` so it remains directly testable.
- **Lexical scoping:** Any assignment to a name inside a function makes that name local throughout the entire function body, and closures capture variables by reference.

```python
# Good
def get_adder(summand1: float) -> Callable[[float], float]:
    def adder(summand2: float) -> float:
        return summand1 + summand2

    return adder
```

```python
# Bad: `i` is local to `foo` because of the `for` loop, so `bar()` prints 3, not 4
i = 4

def foo(x: Iterable[int]) -> None:
    def bar() -> None:
        print(i, end="")

    for i in x:
        print(i, end="")
    bar()
```

---

## 5. Comprehensions, Generators & Iteration

- **Comprehensions & generator expressions:** Allowed for simple cases. **Multiple `for` clauses or multiple filter expressions are not permitted**—write an explicit loop instead. Optimize for readability, not conciseness.

```python
# Good
result = [mapping_expr for value in iterable if filter_expr]

result = [
    is_valid(metric={"key": value})
    for value in interesting_iterable
    if a_longer_filter_expression(value)
]

result = []
for x in range(10):
    for y in range(5):
        if x * y > 10:
            result.append((x, y))

mapping = {
    x: complicated_transform(x)
    for x in long_generator_function(parameter)
    if x is not None
}

squares = (x**2 for x in range(10))
unique_names = {user.name for user in users if user is not None}

# Bad
result = [(x, y) for x in range(10) for y in range(5) if x * y > 10]

triples = (
    (x, y, z)
    for x in range(5)
    for y in range(5)
    if x != y
    for z in range(5)
    if y != z
)
```

- **Default iterators and operators:** Use direct iteration and `in`/`not in` rather than `.keys()` or `.readlines()`. Prefer iterator methods over list-returning methods, and never mutate a container while iterating over it.

```python
# Good
for key in adict: ...
if obj in alist: ...
for line in afile: ...
for k, v in adict.items(): ...

# Bad
for key in adict.keys(): ...
for line in afile.readlines(): ...
```

- **Generators:** Use for lazy sequences and lower memory usage. If a generator manages an expensive resource, guarantee cleanup by wrapping it with a context manager (PEP 533).

---

## 6. Lambdas & Conditional Expressions

- **Lambdas:** Allowed only for short one-liners (roughly <= 60–80 chars). Prefer generator expressions over `map()`/`filter()` with a `lambda`. Prefer functions from the `operator` module (e.g., `operator.mul`) over trivial lambdas (`lambda x, y: x * y`). Use a named `def` for anything longer.
- **Conditional expressions (`a if cond else b`):** Allowed for simple cases where each portion (true-expression, `if`-expression, `else`-expression) fits on one line. Use a full `if`/`else` statement when things get more complicated.

```python
# Good
one_line = "yes" if predicate(value) else "no"
slightly_split = (
    "yes" if predicate(value)
    else "no, nein, nyet"
)
longest_acceptable = (
    "yes, true, affirmative, confirmed, correct"
    if predicate(value)
    else "no, false, negative, nay"
)

# Bad
bad_line_breaking = ("yes" if predicate(value) else
                     "no")
portion_too_long = (
    "yes"
    if some_long_module.some_long_predicate_function(
        really_long_variable_name
    )
    else "no, false, negative, nay"
)
```

---

## 7. Default Argument Values

- **Never use mutable objects** (`[]`, `{}`, `set()`) or import-time expressions (e.g., `time.time()`) as default argument values—defaults are evaluated once at module load time.
- Use `None` (with an explicit `is None` check) or immutable defaults like `()`.

```python
# Good
def foo(a: int, b: list[int] | None = None) -> None:
    if b is None:
        b = []

def bar(a: int, b: Sequence[int] = ()) -> None:
    ...

# Bad
def foo(a: int, b: list[int] = []) -> None:
    ...

def bar(a: int, b: float = time.time()) -> None:
    ...

def baz(a: int, b: Mapping[str, int] = {}) -> None:
    ...
```

---

## 8. Properties, Getters & Setters

- **Public attributes first:** Do not write a `@property` or `get_x()`/`set_x()` pair that merely reads and writes a private attribute; expose the attribute directly.
- **`@property`:** Use only for cheap, straightforward, unsurprising attribute access or trivially derived values. Always use the `@property` decorator (manual descriptors are a power feature). Do not use properties for computations subclasses may want to override and extend.
- **Getters & setters (`get_foo()` / `set_foo()`):** Use when getting or setting is complex, expensive, or triggers side effects (e.g., invalidating or rebuilding state). Never bind an expensive getter/setter behind an existing property—let callers break visibly so they notice the change in complexity.

---

## 9. True/False Evaluations

Use implicit false for empty collections/strings (`if items:`, `if not name:`), with these strict caveats:
- **Always use `is None` / `is not None`** when checking for `None` (never `if x:` or `x = x or []`, which mishandles `0`, `""`, `False`, `[]`, and fails `ty`'s `truthiness-test-of-none-union` rule).
- **Never compare booleans with `== True` or `== False`.** Use `if x:` / `if not x:`, or chain `if not x and x is not None:` when distinguishing `False` from `None`.
- **Prefer `if seq:` / `if not seq:`** over `if len(seq):` / `if len(seq) == 0:`.
- **Compare known integers explicitly against `0`** (when not a `len()` result) to avoid confusing `0` with `None`.
- Note that `'0'` is truthy, and NumPy arrays require `.size` in boolean contexts (`if not arr.size:`).

```python
# Good
if not users:
    print("no users")

if i % 10 == 0:
    self.handle_multiple_of_ten()

def f(x: list[int] | None = None) -> None:
    if x is None:
        x = []

# Bad
if len(users) == 0:
    print("no users")

if not i % 10:
    self.handle_multiple_of_ten()

def f(x: list[int] | None = None) -> None:
    x = x or []
```

---

## 10. Decorators, `staticmethod` & `classmethod`

- **Decorators:** Use judiciously when there is a clear advantage (eliminating repetition, enforcing invariants). Decorators execute at definition/import time, so they must not depend on external I/O (files, sockets, databases) and should be unit-tested.
- **Avoid `staticmethod`:** Write a module-level function instead unless forced to integrate with an external library API.
- **Limit `classmethod`:** Use only for named constructors or class-specific routines that update necessary class-level state (e.g., a process-wide cache).

---

## 11. Threading

- **Never rely on the atomicity of built-in types** (like `dict` or `list`) or variable assignment—custom `__hash__`/`__eq__` or interpreter internals break apparent atomicity.
- Prefer `queue.Queue` to communicate data between threads. Otherwise, use `threading` locking primitives, preferring `threading.Condition` over lower-level locks.

---

## 12. Power Features

- **Avoid** custom metaclasses, bytecode manipulation, on-the-fly compilation, dynamic inheritance, object reparenting, import hacks, unnecessary reflection (`getattr` where static structure works), modifying system internals, and `__del__` cleanup hooks.
- Standard library abstractions that use these internally (`abc.ABCMeta`, `dataclasses`, `enum`) are fine.

---

## 13. Strings, Logging & Error Messages

- **Formatting:** Use f-strings, `%`, or `.format()`, even when all arguments are strings. A single `a + b` join is fine, but do not format with `+`.

```python
# Good
x = f"name: {name}; score: {n}"
x = "%s, %s!" % (imperative, expletive)
x = "{}, {}".format(first, second)
x = a + b

# Bad
x = first + ", " + second
x = "name: " + name + "; score: " + str(n)
```

- **No `+`/`+=` string accumulation in loops** (can be $O(n^2)$). Append to a list and call `"".join(items)`, or write to `io.StringIO`.

```python
# Good
items = ["<table>"]
for last_name, first_name in employee_list:
    items.append(f"<tr><td>{last_name}, {first_name}</td></tr>")
items.append("</table>")
employee_table = "".join(items)

# Bad
employee_table = "<table>"
for last_name, first_name in employee_list:
    employee_table += f"<tr><td>{last_name}, {first_name}</td></tr>"
employee_table += "</table>"
```

- **Quotes & multiline strings:** Be consistent with quote style within a file (`ruff format` standardizes on `"`), switching quotes only to avoid backslash-escaping. Use `"""` for multiline strings, and avoid unwanted leading indentation via parenthesized adjacent string literals or `textwrap.dedent()`.

```python
# Good
long_string = (
    "And this is fine if you cannot accept\n"
    "extraneous leading spaces."
)

long_string = textwrap.dedent("""\
    This is also fine, because textwrap.dedent()
    will collapse common leading spaces in each line.""")

# Bad
long_string = """This is pretty ugly.
Don't do this.
"""
```

- **Logging:** Always pass a `%`-pattern string literal as the first argument and values as subsequent arguments—**never an f-string**—so formatting is skipped when the log level is disabled and log collectors can aggregate by template.

```python
# Good
logger.info("Current $PAGER is: %s", os.getenv("PAGER", default=""))

homedir = os.getenv("HOME")
if homedir is None or not os.access(homedir, os.W_OK):
    logger.error("Cannot write to home directory, $HOME=%r", homedir)

# Bad
logger.info("Current $PAGER is:")
logger.info(os.getenv("PAGER", default=""))

if homedir is None or not os.access(homedir, os.W_OK):
    logger.error(f"Cannot write to home directory, $HOME={homedir!r}")
```

- **Error messages:**
  1. Precisely match the actual error condition.
  2. Clearly delimit interpolated values (e.g., `{p=}` or `%r`).
  3. Keep static phrasing greppable and unambiguous regardless of interpolated values.

```python
# Good
if not 0 <= p <= 1:
    raise ValueError(f"Not a probability: {p=}")

try:
    os.rmdir(workdir)
except OSError as error:
    logger.warning("Could not remove directory (reason: %r): %r", error, workdir)

# Bad: `p < 0 or p > 1` misses float('nan')
if p < 0 or p > 1:
    raise ValueError(f"Not a probability: {p=}")

# Bad: guesses cause and produces ambiguous text if workdir == "deleted"
try:
    os.rmdir(workdir)
except OSError:
    logger.warning("Directory already was deleted: %s", workdir)
    logger.warning("The %s directory could not be deleted.", workdir)
```

---

## 14. Files, Sockets & Stateful Resources

- **Always close stateful resources explicitly** (files, sockets, DB connections, `mmap`, etc.) using `with`, or `contextlib.closing()` for objects without context manager support. Never rely on garbage collection or `__del__`.

```python
# Good
with open("hello.txt") as hello_file:
    for line in hello_file:
        print(line)

with contextlib.closing(urllib.request.urlopen("https://example.com")) as page:
    for line in page:
        print(line)
```

---

## 15. Type Annotations

- **Coverage:** Annotate public APIs, complex logic, and error-prone code. Annotating `self`/`cls` is unnecessary unless `typing.Self` is needed for subclass typing.

```python
from typing import Self

class BaseClass:
    @classmethod
    def create(cls) -> Self:
        ...

    def difference(self, other: Self) -> float:
        ...
```

- **Line breaking:** Break between parameters (never between a parameter name and its type). Put a trailing comma after the last parameter so the return type gets its own line; align the closing `)` with `def`.

```python
# Good
def my_method(
    self,
    first_var: int,
    second_var: Foo,
    third_var: Bar | None,
) -> int:
    ...

# Bad: closing parenthesis aligned with opening parenthesis
def my_method(self,
              other_arg: MyLongType | None,
             ) -> dict[OtherLongType, MyLongType]:
    ...

# Bad: breaking inside a qualified type name
def my_function(
    long_variable_name: long_module_name.
        LongTypeName,
) -> None:
    ...
```

- **Forward declarations:** Use `from __future__ import annotations` or quote the class name as a string (`"OtherClass"`).
- **Default value spacing:** Use spaces around `=` *only* when a type annotation is present (`def func(a: int = 0) -> int:`, not `def func(a:int=0) -> int:`).
- **`NoneType`:** Always declare nullable types explicitly with `X | None`—never implicit optional `a: str = None`.

```python
# Good
def modern_or_union(a: str | int | None, b: str | None = None) -> str:
    ...

# Bad
def implicit_optional(a: str = None) -> str:
    ...
```

- **Type aliases:** Name in `CapWords` (`_Private` if module-internal). Declare with `TypeAlias` (for Python 3.11 compatibility) or `type Name = ...` (Python 3.12+). Never use bare assignment or alias a symbol to bypass the module-only import rule.

```python
# Good (Python 3.12+)
type _LossAndGradient = tuple[Tensor, Tensor]
type ComplexMap[K] = Mapping[K, _LossAndGradient]

# Good (Python 3.11+)
from typing import TypeAlias

_LossAndGradient: TypeAlias = tuple[Tensor, Tensor]

# Bad: bare assignment looks like an ordinary variable, or re-exports a class
immutabledict = immutabledict.immutabledict
_LossAndGradient = tuple[Tensor, Tensor]
```

- **Typing variables:** Use annotated assignments (`a: Foo = some_func()`), never legacy `# type: Foo` comments.
- **Tuples vs lists:** `list[int]` is homogeneous; `tuple[int, ...]` is variable-length homogeneous; `tuple[int, str, float]` is fixed-length heterogeneous.
- **Type variables:** Must have descriptive names unless both module-private and unconstrained. Use `typing.AnyStr` when `str`/`bytes` arguments and return must match.

```python
# Good
_T = TypeVar("_T")
_P = ParamSpec("_P")
AddableType = TypeVar("AddableType", int, float, str)
AnyFunction = TypeVar("AnyFunction", bound=Callable[..., Any])

# Bad
T = TypeVar("T")
P = ParamSpec("P")
_T = TypeVar("_T", int, float, str)
_F = TypeVar("_F", bound=Callable[..., Any])
```

- **String types:** Use `str` for text and `bytes` for binary data.
- **Imports for typing & abstract containers:** Import symbols directly from `collections.abc` and `typing` (alias on name collision, e.g., `from typing import Any as AnyType`). Prefer abstract container types (`Sequence`, `Mapping`) in signatures and built-in generics (`list`, `dict`, `tuple`) over `typing.List`/`typing.Tuple`.

```python
# Good
from collections.abc import Sequence

def transform_coordinates(
    original: Sequence[tuple[float, float]],
) -> Sequence[tuple[float, float]]:
    ...

# Bad
from typing import List, Tuple

def transform_coordinates(
    original: List[Tuple[float, float]],
) -> List[Tuple[float, float]]:
    ...
```

- **Explicit generic parameters:** Always specify type arguments on generics (never bare `Sequence` or `Mapping`). Prefer a `TypeVar` over `Any` when relating input and output types.

```python
# Good
def get_names(employee_ids: Sequence[int]) -> Mapping[int, str]:
    ...

_T = TypeVar("_T")

def get_names_generic(employee_ids: Sequence[_T]) -> Mapping[_T, str]:
    ...

# Bad: implicit Any or overly loose Any
def get_names(employee_ids: Sequence) -> Mapping:
    ...

def get_names_loose(employee_ids: Sequence[Any]) -> Mapping[Any, str]:
    ...
```

- **Conditional imports & circular dependencies:** Treat `if TYPE_CHECKING:` blocks and circular typing dependencies as code smells—refactor to eliminate them. If `if TYPE_CHECKING:` is strictly unavoidable, place it immediately after normal imports (sorted normally, no blank lines inside) and quote the referenced types if not using `from __future__ import annotations`.
- **No `# type: ignore` / `# ty: ignore` escape hatches:** Per `AGENTS.md`, fix the types or refactor instead of suppressing.

---

## 16. Formatting, Statements & Structure

Let `ruff format` handle mechanical layout (4-space indentation, whitespace, trailing commas on multiline containers, quote normalization). Follow these structural rules:
- **No semicolons** to terminate or join statements.
- **No backslash line continuations:** Use implicit line joining inside `()`, `[]`, or `{}` (backslash newline-escapes inside string literals are fine). Break lines at the highest syntactic level.

```python
# Good
if (
    config is None
    or "editor.language" not in config
    or config["editor.language"].use_spaces is False
):
    use_tabs()

with (
    very_long_first_expression_function() as spam,
    very_long_second_expression_function() as beans,
    third_thing() as eggs,
):
    place_order(eggs, beans, spam, beans)

# Bad: backslash continuation or breaking inside a subscript
if width == 0 and height == 0 and \
        color == "red" and emphasis == "strong":
    ...

if (config is None or "editor.language" not in config or config[
    "editor.language"].use_spaces is False):
    use_tabs()
```

- **Parentheses:** Use sparingly—never wrap `if`/`while` conditions or `return` values unless needed for line continuation or a tuple (use `(item,)` for 1-element tuples).

```python
# Good
if foo:
    bar()
onesie = (foo,)
return foo
return spam, beans

# Bad
if (x):
    bar()
if not(x):
    bar()
return (foo)
```

- **Trailing commas:** Use on multiline sequences when the closing bracket is on its own line, and on 1-element tuples; never put a trailing comma on the same line as the closing bracket (`[0, 1, 4, 6,]`).
- **Whitespace:** Never vertically align tokens (`=`, `:`, `#`) across consecutive lines; never put spaces around `=` for keyword arguments or unannotated defaults.

```python
# Good
foo = 1000
long_name = 2

# Bad
foo       = 1000
long_name = 2
```

- **Blank lines:** Two blank lines between top-level definitions; one between methods; none immediately after `def`.
- **One statement per line:** Never put `if`/`else` or `try`/`except` bodies inline on the header line.

```python
# Good
if foo:
    bar(foo)

# Bad
if foo: bar(foo)
else:   baz(foo)

try:               bar(foo)
except ValueError: baz(foo)
```

- **Executable modules (`main`):** Modules must be safely importable with no top-level side effects. Guard executable entry points with `if __name__ == "__main__": main()`. Omit `#!` on library modules; use `#!/usr/bin/env python3` only on directly executable scripts.

```python
def main() -> None:
    ...

if __name__ == "__main__":
    main()
```

- **Function length:** Prefer small, focused functions. While there is no hard cap, consider splitting any function exceeding ~40 lines if it improves clarity and testability.
- **Reducing nesting:** Some nesting is normal and inevitable—do not contort logic or over-fragment code just to remove every indent. When nesting obscures the happy path, prefer guard clauses (early `return`, `raise`, or `continue` in loops), drop redundant `else` blocks after an early exit, or extract a deeply nested branch/loop body into a named helper. When modifying existing code, avoid wrapping an existing block in a new `if` just to keep the diff small—refactor the surrounding flow so it stays flat.

```python
# Good: guard clauses keep the happy path flush left
def send_receipt(order: Order | None) -> bool:
    if order is None or not order.is_paid:
        return False
    if order.customer_email is None:
        return False
    deliver_email(order.customer_email, order.summary)
    return True

# Bad: nested checks obscure the main flow
def send_receipt(order: Order | None) -> bool:
    if order is not None:
        if order.is_paid:
            if order.customer_email is not None:
                deliver_email(order.customer_email, order.summary)
                return True
    return False
```

```python
# Good: skip non-matching items early with continue
def notify_active(users: list[User]) -> None:
    for user in users:
        if not user.is_active or user.email is None:
            continue
        send_notification(user.email)

# Bad
def notify_active(users: list[User]) -> None:
    for user in users:
        if user.is_active:
            if user.email is not None:
                send_notification(user.email)
```

---

## 17. Naming Conventions

- **Descriptive, unabbreviated names:** Avoid ambiguous or vowel-dropped abbreviations. Do not embed the type in variable names (prefer `id_to_name` over `id_to_name_dict`).
- **Filenames:** `lower_with_under.py`; never use dashes (`-`) in package or module names.
- **Acronyms in `CapWords`:** Capitalize the entire acronym (`HTTPServerError`, not `HttpServerError`).
- **Avoid double-leading underscores (`__attr`):** Name mangling hurts readability and testability; prefer a single leading underscore (`_internal`). Never invent `__dunder__` names.
- **Avoid single-character names** except: loop counters/iterators (`i`, `j`, `k`, `v`), exception variable `e`, file handle `f` in `with`, private unconstrained type variables (`_T`, `_P`), or established mathematical notation in math-heavy internals (use descriptive names in public APIs).
- **Group related classes and functions** in the same module—do not force one class per file.

| Entity | Public | Internal |
| --- | --- | --- |
| Packages | `lower_with_under` | |
| Modules | `lower_with_under` | `_lower_with_under` |
| Classes / Exceptions | `CapWords` | `_CapWords` |
| Functions / Methods | `lower_with_under` | `_lower_with_under` |
| Global / Class Constants | `CAPS_WITH_UNDER` | `_CAPS_WITH_UNDER` |
| Variables / Parameters | `lower_with_under` | `_lower_with_under` |

*(For test naming, follow `AGENTS.md`: group by subject and name tests as behavioral sentences like `test_should_...`.)*

---

## 18. Comments & Docstrings

Per `AGENTS.md`, **write no comments or docstrings by default**—prefer clear names, types, and behavioral tests. In the rare case a comment or docstring is strictly necessary to explain non-obvious context:
- **Comments:** Explain *why*, never restate *what* the code does. Start inline comments at least 2 spaces after code (`# ` followed by a space) with proper capitalization, spelling, and punctuation.

```python
# Good
if i & (i - 1) == 0:  # True if i is 0 or a power of 2.

# Bad: restates the code
# Now go through the b array and make sure whenever i occurs the next element is i+1
```

- **Docstrings (when strictly warranted):** Use `"""` with a one-line summary (<= 80 chars) ending in a period, followed by a blank line and details if needed. Use `Args:`, `Returns:` (or `Yields:` for generators), and `Raises:` only when the signature is insufficient. Describe what a class/exception *represents*, not meta-phrasing like "Class that..." or "Raised when...". Document behavior *after* decorators are applied; use `@typing.override` on overriding methods rather than repeating base docs.

```python
# Good
class CheeseShopAddress:
    """The address of a cheese shop."""

class OutOfCheeseError(Exception):
    """No more cheese is available."""

# Bad
class CheeseShopAddress:
    """Class that describes the address of a cheese shop."""

class OutOfCheeseError(Exception):
    """Raised when no more cheese is available."""
```

---

## 19. Consistency

Be consistent with surrounding code on local conventions unspecified here, while avoiding propagating legacy patterns when modern style is clearly better.
