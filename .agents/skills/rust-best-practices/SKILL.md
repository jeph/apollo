---
name: rust-best-practices
description: Use whenever writing or modifying Rust code.
---

# Rust Best Practices

Adapted from the [Google Rust Style Guide](https://google.github.io/styleguide/rustguide.html) (CC-BY 3.0).

> **Precedence:** Repository `AGENTS.md` and crate-level `Cargo.toml` lints take precedence on any conflict:
> - **No comments by default** — rely on clear naming, types, structure, and behavioral tests (`mod <subject>` with `should_...` names) rather than mandatory doc comments.
> - **No lint suppressions as escape hatches** — refactor to satisfy `cargo fmt` and `cargo clippy --all-targets --all-features -- -D warnings` cleanly instead of adding `#[allow(...)]` or `#[expect(...)]` (narrow and justified only as a last resort).
> - **Crate-level safety lints** — honor stricter crate lints where configured (such as `unsafe_code = "forbid"` and denied `clippy::panic`, `clippy::unwrap_used`, and `clippy::expect_used`).
> - **Architecture** — follow feature-first layout, Hexagonal Architecture (Ports & Adapters), and explicit dependency injection.

## Baseline & API Context

- Follow the official [Rust Style Guide](https://doc.rust-lang.org/nightly/style-guide/) (enforced by `rustfmt`) and [Rust API Guidelines](https://rust-lang.github.io/api-guidelines/) unless overridden here.
- **Library vs. application code:**
  - *Library code* (reusable, general-purpose): treat API design rules below as binding.
  - *Application code* (specific problem): treat API rules as strong defaults, but favor simplicity and directness over premature generalization or abstraction.

## Code Organization & Imports

- **Leaf module naming:** Name source files and leaf modules after their primary user-defined item (e.g. `Foo` lives in `mod foo` / `foo.rs`).
- **Non-leaf modules:** Keep non-leaf modules to module declarations and re-exports (at most minimal glue code). Leaf modules may still contain inline `mod tests`.
- **No glob imports or preludes:** Avoid `*` imports and avoid defining crate preludes. Allowed exceptions:
  - `use super::*;` in inline modules (such as `mod tests`).
  - `use MyEnum::*;` inside methods on that enum or functions primarily matching it.
  - `pub use submodule::*;` in non-leaf modules.
  - Third-party preludes only when genuinely idiomatic and warranted.

- **Single-module `use` statements:** Do not nest `::` inside `{...}` (`imports_granularity = Module`):

  Good:
  ```rust
  use foo::Foo;
  use foo::bar::Bar;
  use foo::bar::Baz;
  ```
  ```rust
  use foo::Foo;
  use foo::bar::{Bar, Baz};
  ```

  Bad:
  ```rust
  use foo::{Foo, bar::Bar};
  ```

- **Locally-scoped trait imports:** Import traits inside function bodies unless the trait's methods are used extensively across the file:

  Good:
  ```rust
  fn foo(s: &str) -> Result<u8, std::num::ParseIntError> {
      use std::str::FromStr;

      u8::from_str(s)
  }
  ```

- **Qualify free functions:** Import the module and call `module::func()` so unqualified lowercase calls are clearly local (exceptions: unambiguous names or collision-prone module names):

  Good:
  ```rust
  use std::mem;

  let x = mem::transmute(y);
  ```

  Bad:
  ```rust
  use std::mem::transmute;

  let x = transmute(y);
  ```

- **Unqualified types and traits:** Import and use types/traits directly (`Regex`, not `regex::Regex`). Exceptions: ambiguous common names (`io::Error`, or alias `use std::io::Error as IoError`), large type groups, macros, or files with many dependencies.

## Formatting

- Always format with `cargo fmt` (`rustfmt`). Standard conventions: 100-column max width (`max_width = 100`), lowercase hex literals (`0xab123cdef`), formatted macro matchers, and Unicode escapes for invisible characters (e.g. `\u{200D}`).
- Use `#[rustfmt::skip]` only for deliberate manual alignment (e.g. tables or matrices) or generated code — never for personal style preferences.

## Ownership & Borrowing

- **Avoid `Rc` and `Arc`:** Prefer unique ownership and borrowing. Reach for shared ownership only when an ownership/borrowing design would be unreasonably complex.
- **Prefer borrows over deep copies:** Use `.clone()` when a deep copy is genuinely needed, not to work around the borrow checker (pragmatic cloning is fine when lifetimes become excessively complex and performance permits).
- Cloning `Rc`/`Arc` is a ref-count increment, not a deep copy; prefer `Arc::clone(&x)` / `Rc::clone(&x)` to make ref-count clones explicit (`clippy::clone_on_ref_ptr`).

## Function Inputs, Outputs & Errors

- **Flexible immutable references:** Borrow the underlying data rather than smart pointers or containers (`clippy::borrowed_box`, `clippy::ptr_arg`):

  | Use | Instead of |
  | --- | --- |
  | `&T` | `&Box<T>` |
  | `&[T]` | `&Vec<T>` |
  | `&str` | `&String` |
  | `Option<&T>` | `&Option<T>` |

- **Return iterators vs. `Vec<T>`:** In reusable libraries, prefer returning an iterator (concrete type or `impl Iterator`) over `Vec<T>`. Returning `Vec<T>` is fine in application code when simpler, or when callers need ownership/random indexing, the algorithm naturally builds a `Vec`, or a pre-existing `Vec` is returned.
- **Accept iterators vs. slices:** Reusable libraries should accept an iterator or `impl IntoIterator` when only iterating; in application code, `&[T]` is fine when simpler.
- **Accepting `impl Into<T>`:** Consider in library APIs only when call-site ergonomics are paramount (weigh against monomorphization bloat and type inference issues). Almost never use in application code.
- **Prefer `enum` over `bool` parameters:** Replace opaque `bool` arguments with a descriptive two-variant `enum`.

- **Error reporting:**
  - `Option<T>` — simple failures with one obvious cause (missing entry, checked arithmetic overflow):
    ```rust
    fn checked_add(a: u32, b: u32) -> Option<u32> { ... }
    ```
  - `Result<T, E>` — recoverable failures where the caller needs context to distinguish failure modes (I/O, network, protocol, or domain errors):
    ```rust
    fn open_file(path: &Path) -> Result<File, io::Error> { ... }
    ```
  - `panic!` — reserved for bugs/violated invariants (and test assertions). Note that crates forbidding panics in production code should report even broken invariants via `Result`:
    ```rust
    impl<T> MyVec<T> {
        pub fn remove(&mut self, index: usize) -> T {
            if index >= self.len() {
                panic!("index out of bounds");
            }
            // ...
        }
    }
    ```

## Types & Traits

- **Newtypes vs. type aliases:** Use a newtype struct (`struct UserId(u64);`) when the type has distinct semantics, warrants its own API, may change representation later, or prevents mixing up values of the same underlying type (e.g. `Day`, `Month`, `Year`).
- **Named fields over tuples:** Prefer structs with named fields over tuples or multi-field tuple structs (exceptions: single-field newtypes and tiny local scopes where `.0`/`.1` cannot confuse).
- **Add trait impls intentionally:** Libraries anticipate common trait needs proactively; application code adds impls as needed.
- **Standard traits over ad-hoc methods:** Implement the matching stdlib trait (`FromStr`, `Default`, `Display`, etc.) instead of a custom method with the same semantics (`clippy::should_implement_trait`). An inherent method may coexist for discoverability.
- **Prefer `#[derive(...)]`:** Avoid manual trait implementations when `#[derive(...)]` expresses the same behavior.
- **Generics over `dyn Trait`:** In library parameters, prefer `T: Trait` / `impl Trait` over `dyn Trait` for inlining, avoiding vtable indirection, and supporting non-`dyn`-compatible traits (exception: when binary size matters).
- **Trait vs. inherent `impl`:** Define a trait only for generic bounds, `impl Trait`/`dyn Trait`, or extension traits — never merely to organize code. Otherwise use inherent `impl` blocks.
- **Extension traits:** Traits solely adding methods to foreign types or foreign traits must use the `Ext` suffix and should generally be owned by the same crate/team to avoid method name collisions (distinct from input traits implemented on foreign types):

  ```rust
  use foreign_crate::ForeignType;

  trait ForeignTypeExt {
      fn additional_method(&self);
  }

  impl ForeignTypeExt for ForeignType {
      fn additional_method(&self) { ... }
  }
  ```
  ```rust
  use foreign_crate::ForeignTrait;

  trait ForeignTraitExt {
      fn additional_method(&self);
  }

  impl<T: ForeignTrait> ForeignTraitExt for T {
      fn additional_method(&self) { ... }
  }
  ```

- **Standard trait guidance:**
  - *Public-field structs:* consider implementing traits implemented by all fields.
  - *Error types:* implement `Copy` when possible (not possible if holding owned heap data like `String`).
  - *`Copy`:* implement when the type will clearly stay `Copy` long-term.
  - *`Clone`:* implement on most types unless they represent an external resource.
  - *`Default`:* implement when `new()` exists or a natural default state exists (`clippy::new_without_default`), and on all-public-field "options" structs so callers can use `Opts { a: 0, ..Default::default() }`.
  - *`PartialEq`/`Eq` and `PartialOrd`/`Ord`:* prefer `PartialEq`/`PartialOrd` unless reflexivity or total ordering genuinely holds.
  - *Map keys / cached types:* implement `Hash` + `Eq` (plus `Ord` if a total order exists).
- **Pair key `From` impls with constructors:** When a `From` impl is a primary way to build a type, also provide an inherent `new()`, `new_from_foo()`, or `from_foo()`.

## Naming

- **Methods:** Follow stdlib conventions, especially `as_` (cheap borrowed view), `to_` (expensive/allocating conversion), and `into_` (ownership-consuming conversion) with matching `self` receivers (`clippy::wrong_self_convention`).
- **Getters & setters:**
  - `foo(&self) -> &T` (or `T` if `Copy`)
  - `foo_mut(&mut self) -> &mut T`
  - `take_foo(&mut self) -> Option<T>` (clears to `None`/default and returns old value)
  - `set_foo(&mut self, value: T)`
  - `replace_foo(&mut self, value: T) -> T`
  - `with_foo(&self, f: impl FnOnce(&T) -> R) -> R` / `with_mut_foo(...)` — use for scoped access (e.g. hiding `MutexGuard`/`RefCell` borrows or running post-mutation validation) and forward `R`.

  ```rust
  impl Stuff {
      fn foo(&self) -> &Foo { ... }
      fn foo_mut(&mut self) -> &mut Foo { ... }
      fn take_baz(&mut self) -> Option<Baz> { ... }
      fn set_foo(&mut self, foo: Foo) { ... }
      fn with_bar<R>(&self, f: impl FnOnce(&Bar) -> R) -> R { ... }
      fn with_mut_bar<R>(&self, f: impl FnOnce(&mut Bar) -> R) -> R { ... }
      fn replace_foo(&mut self, foo: Foo) -> Foo { ... }
  }
  ```

- **Initialization functions:** Use `new()` (or `new_with_foo()` for multiple constructors), `try_new()` when returning `Result`, and `from_foo()` paired with `From` for value-to-value conversions.
- **Lifetimes:** Give lifetimes descriptive names, especially on types. Exceptions: ultra-generic abstractions (`Cow`), anonymous `'_`, or up to two single-letter lifetimes (`'a`, `'b`) for simple input/output ties or local HRTBs (`for<'a>`).
- **Generic parameters:** Use short names indicative of the kind or primary trait bound; `T`/`U` are fine for largely unbound generics.
- **Avoid abbreviations:** Do not use project-specific acronyms or drop letters from words. Allow only widely recognized standard abbreviations (e.g. `IpAddr`).

## Concurrency, Macros & Other Features

- **Poisoned mutexes:** Never reach inside a poisoned `Mutex` to recover potentially inconsistent state.
- **Macros:** Prefer in order: (1) regular Rust functions, types, traits, and modules → (2) `macro_rules!` → (3) code generation → (4) `proc_macro`. Weigh IDE/tooling, readability, and refactoring costs before using any macro.
- **Unsafe code:** Never write `unsafe` when safe Rust suffices (and honor `unsafe_code = "forbid"` where configured). If ever unavoidable, isolate it in a minimal safe abstraction with a `# Safety` doc section, `SAFETY:` comments on every block/impl, and a technical justification.
- **No unstable features:** Stick to stable Rust.
- **Expected API sets:** Pair `len()` with `is_empty()` (`clippy::len_without_is_empty`).
- **Respect `#[doc(hidden)]`:** Treat external `#[doc(hidden)]` items as private; never access them unless you own the crate.
- **`const fn`:** Mark a public function `const` only if you can commit to keeping it `const` (removing `const` is a breaking change).
- **Operator overloading:** Use only for mathematical or logical operations, never as arbitrary syntax sugar.
- **`#[non_exhaustive]`:** Apply to public enums and all-public-field structs exposed across API boundaries when variants/fields may grow (exceptions: fixed ontologies, two-state bool-like enums, or options structs using `..Default::default()`).
- **`#[must_use]`:** Annotate pure functions and functions whose return value carries error or critical state (skip if the return type is already `#[must_use]`, e.g. `Result`). Annotate custom error types and lazy computation types with `#[must_use]`.
- **No pre-`main` initialization:** Never run code before `main()` (e.g. via `ctor`).

## Implementation Patterns

- **Don't overuse type inference:** Add explicit types on variable bindings (preferred over turbofish; `_` in turbofish is fine when required) so readers can tell the types — especially for `.into()`, `.parse()`, and complex iterator chains.

- **Pattern match instead of check-then-unwrap:** Prove invariants to the compiler instead of checking then unwrapping:

  Good:
  ```rust
  if let Some(value) = option {
      use_value(value);
  }
  ```

  Bad:
  ```rust
  if option.is_some() {
      use_value(option.unwrap());
  }
  ```

- **Prefer `expect` over `unwrap`:** When a panic is truly necessary for an invariant that cannot be expressed in the type system, prefer `expect("reason")` over `unwrap()`. In crates that deny `unwrap_used` and `expect_used`, propagate `Result` or match exhaustively in production code and reserve `expect("reason")` for tests if needed.

- **Matching `#[non_exhaustive]` enums:** List all known variants explicitly and group ignored variants with the wildcard. Use `if let` or `let ... else` when only handling specific variants (unless `match` is cleaner):

  ```rust
  #[non_exhaustive]
  pub enum Shape {
      Circle,
      Square,
      Triangle,
  }
  ```

  Good:
  ```rust
  fn process_shape(shape: Shape) {
      match shape {
          Shape::Circle => println!("It's a circle"),
          Shape::Square => println!("It's a square"),
          Shape::Triangle | _ => {}
      }
  }
  ```
  ```rust
  fn process_shape(shape: Shape) {
      if let Shape::Circle = shape {
          println!("It's a circle");
      }
  }
  ```

  Bad:
  ```rust
  fn process_shape(shape: Shape) {
      match shape {
          Shape::Circle => println!("It's a circle"),
          _ => {}
      }
  }
  ```

- **Assertion context (tests):** Pass a format string to `assert!` when it explains *why* the invariant holds, logs offending values, or distinguishes API misuse from a bug — never merely restate the condition:

  Good:
  ```rust
  assert!(
      values.is_sorted(),
      "`values` is populated from a `PriorityQueue`, so we expect it to be sorted"
  );
  ```
  ```rust
  assert!(refund > 0, "Refund must be positive, got {refund:?}");
  ```
  ```rust
  impl Database {
      fn execute_query(&self, query: &str) {
          assert!(self.stream.is_some(), "Call connect() before executing queries");
      }
  }
  ```

  Bad:
  ```rust
  assert!(values.is_sorted(), "values should always be sorted");
  ```

- **Iterator combinators vs. `for` loops:**
  - Prefer a `for` loop over long/complex combinator chains (especially with conditionals and external mutation) and over `Iterator::for_each`:

    Bad:
    ```rust
    let mut error_count = 0;
    let _processed_items: Vec<_> = items
        .into_iter()
        .map(transformation_that_may_fail)
        .map(|result| {
            if result.is_err() {
                error_count += 1;
            }
            result
        })
        .filter_map(Result::ok)
        .collect();
    ```

    Good:
    ```rust
    let mut error_count = 0;
    let mut processed_items = Vec::with_capacity(items.len());

    for item in items {
        match transformation_that_may_fail(item) {
            Ok(val) => processed_items.push(val),
            Err(_) => error_count += 1,
        }
    }
    ```

  - Assign non-trivial combinator chains to a named variable instead of constructing them inline in a `for` loop header:

    Bad:
    ```rust
    for bug in bug_descriptions
        .iter()
        .filter_map(|description| parse_bug_description(description).ok())
        .filter(|bug| bug.priority <= Priority::P1)
    {
        assign_bug(bug);
    }
    ```

    Good:
    ```rust
    let urgent_bugs = bug_descriptions
        .iter()
        .filter_map(|description| parse_bug_description(description).ok())
        .filter(|bug| bug.priority <= Priority::P1);

    for bug in urgent_bugs {
        assign_bug(bug);
    }
    ```

  - Prefer concise combinators when they express the intent more cleanly than a manual loop:

    Good:
    ```rust
    let threshold_exceeded = values.iter().any(|&v| v > threshold);
    ```

    Bad:
    ```rust
    let mut threshold_exceeded = false;
    for v in values {
        if v > threshold {
            threshold_exceeded = true;
            break;
        }
    }
    ```

- **No `panic::catch_unwind`:** Do not rely on `catch_unwind`; code may run under `panic = "abort"`.
- **Reducing nesting (`let ... else`, `?`, and early exits):** Some nesting is normal and inevitable; do not force awkward refactors just to eliminate shallow blocks. When nesting obscures the happy path, prefer `let ... else` with `return`/`continue`, `?` for `Result`/`Option` propagation, or extracting a deeply nested branch/loop body into a helper. When modifying existing code, avoid wrapping an existing block in a new `if`/`match` just to minimize the diff—refactor the surrounding flow so it stays flat:

  Good (`let ... else` + `continue`):
  ```rust
  fn process_messages(messages: &[Message]) {
      for message in messages {
          let Some(payload) = message.payload() else {
              continue;
          };
          if payload.is_expired() {
              continue;
          }
          dispatch(payload);
      }
  }
  ```

  Bad:
  ```rust
  fn process_messages(messages: &[Message]) {
      for message in messages {
          if let Some(payload) = message.payload() {
              if !payload.is_expired() {
                  dispatch(payload);
              }
          }
      }
  }
  ```

  Good (`?` instead of nested `match`):
  ```rust
  fn load_port(path: &Path) -> Result<u16, ConfigError> {
      let raw = fs::read_to_string(path)?;
      let config: Config = toml::from_str(&raw)?;
      Ok(config.port)
  }
  ```

  Bad:
  ```rust
  fn load_port(path: &Path) -> Result<u16, ConfigError> {
      match fs::read_to_string(path) {
          Ok(raw) => match toml::from_str::<Config>(&raw) {
              Ok(config) => Ok(config.port),
              Err(err) => Err(err.into()),
          },
          Err(err) => Err(err.into()),
      }
  }
  ```

- **String formatting:** Prefer `format!` / `write!` over `+` for concatenating more than two strings (fewer allocations), and over `str::replace` for literal string substitution.

## Comments & Documentation (Reconciled)

- Default to **no comments** per `AGENTS.md`.
- Only when non-obvious context makes a comment strictly necessary:
  - Never restate the item name/signature or explain Rust basics:

    Bad:
    ```rust
    struct MockFileSystem { ... }

    /// A mock implementation of the FileSystem trait, intended to be used in unit tests.
    impl FileSystem for MockFileSystem {}
    ```
    ```rust
    /// Removes an element.
    pub fn remove_element() -> Element {}
    ```

  - Use `///` for item docs, `//!` for module docs (Markdown), and `//` for implementation notes; mixing them when both are needed is fine. Avoid generating docs via macros:

    Good:
    ```rust
    /// Finds the first `FooItem` with the given `name`, or `None` if not present.
    // TODO: `name` should be &str, not String.
    pub fn get_named(items: &[FooItem], name: String) -> Option<&FooItem> { ... }
    ```

  - Only explain lifetimes when they encode a contract not evident from descriptive names and the signature.
