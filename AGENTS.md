# Git

- Base all worktrees and feature branches on `dev`. All changes must land on `dev`.
- Push finished work directly to `dev`. Do not open pull requests. Dependabot's automated pull requests are the only exception and must target `dev`.
- `main` is the default branch for Hermes plugin installs. Update it only by fast-forwarding it to `dev` for a release.
- Commit without signing (`git commit --no-gpg-sign` / `-c commit.gpgsign=false`).
- Use [Conventional Commits](https://www.conventionalcommits.org/) for all commit messages (e.g. `feat(relay): ...`, `fix(plugin): ...`, `docs: ...`, `chore: ...`, `refactor(app): ...`, `test: ...`).

# Credentials

- Before committing, check the changes and any new files for real credentials. Never commit passwords, access tokens, private keys, signing keystores, or other secrets, even if encoded. Use placeholders in examples and synthetic values in tests.
- Store credentials in a secret manager such as 1Password or GitHub Actions environment secrets. Inject them at runtime and keep them out of logs. Use ordinary GitHub Actions variables only for non-secret configuration.
- Proceed without asking about author email addresses, public identifiers, or references to secret names. If you find a real credential, exclude it from the commit and flag the location without quoting the value. Recommend revocation or rotation if it was exposed.

# Project Layout & Checks

- `plugin/` — Hermes platform plugin (Python, `uv`, `ruff`, `ty`):
  - `uv run ruff format --check`
  - `uv run ruff check`
  - `uv run ty check`
- `relay/` — Stateless WebSocket/push relay (Rust, `cargo`, `rustfmt`, `clippy`):
  - `cargo fmt --check`
  - `cargo clippy --all-targets --all-features -- -D warnings`
- `app/` — Mobile client (Flutter / Dart, `dart format`, `dart analyze`, `very_good_analysis`):
  - `dart format --output=none --set-exit-if-changed hook lib test integration_test tool`
  - `dart analyze --fatal-infos`
- `app/android/` — Native Android (Kotlin, JDK 21). From `app/`, run `flutter build apk --config-only --release --flavor prod` to prepare the Gradle wrapper and the release plugin list. Leave out `--no-pub`, or test-only plugins stay in that list and break the release build. Then from `app/android/` run
  - `./gradlew androidQuality` for stale shaders of Pip, ktlint, Detekt, Android Lint on dev debug and prod release, and all native JUnit tests. Kotlin compiler, Detekt and Android Lint warnings fail the build. It also lints `app/shared/` and runs its tests on the JVM.
  - `./gradlew ktlintFormat` to format Kotlin sources and Gradle scripts, also those of `app/shared/`.
- `app/shared/` — Kotlin that Android, Mac and Windows share. Only the source sets of a single platform, such as `jvmMain` or `macosArm64Main`, may import Java, Apple or Windows. Keep those to what Kotlin itself lacks. Besides `androidQuality`, run from `app/shared/` on a Mac, because Linux can't build the Mac's part,
  - `./gradlew allTests checkExports` for its tests on the JVM and the Mac, and to build its libraries for Mac and Windows and check that they export every function named with `@CName`. It doesn't need the Android SDK.
- `app/ios/` and `app/macos/` — Native Swift 6, complete concurrency checking and warnings as errors. From the repository root on macOS run
  - `bash dev/check-swift.sh` for strict `swift-format` and SwiftLint checks.
  - `bash dev/test-apple.sh` for both native test suites and the unsigned iOS release build.
  - `(cd app && flutter build macos --release --flavor prod)` for the Mac app.
- `dev/` — Local test stack CLI with fake-LLM and fake-voice control (`apollo-dev`, Python, `uv`, `ruff`, `ty`):
  - `uv run ruff format --check`
  - `uv run ruff check`
  - `uv run ty check`
- `dev/fake-llm/` — Scriptable fake OpenAI-compatible LLM server for local E2E testing (Python, `uv`, `ruff`, `ty`):
  - `uv run ruff format --check`
  - `uv run ruff check`
  - `uv run ty check`
- `dev/fake-voice/` — Scriptable fake of the ChatGPT realtime voice route, with recordings of real calls (Python, `uv`, `ruff`, `ty`):
  - `uv run ruff format --check`
  - `uv run ruff check`
  - `uv run ty check`

- Shell scripts and Homebrew cask (`uvx`, Ruby) — run `bash dev/check-scripts.sh` from the repository root for ShellCheck, shfmt and Ruby syntax checks.
- PowerShell scripts — run `pwsh -NoProfile -File dev/check-powershell.ps1` from the repository root for PSScriptAnalyzer and Invoke-Formatter checks.

# Language & Testing Best Practices

- When writing or modifying Python, Rust, Dart, Kotlin, or Swift code anywhere in the repository, read and follow the corresponding project skill in `.agents/skills/`:
  - Python: `python-best-practices`
  - Rust: `rust-best-practices`
  - Dart: `dart-best-practices`
  - Kotlin: `kotlin-best-practices`
  - Swift: `swift-best-practices`
- When writing unit tests or testing in general, read and follow the `testing-best-practices` skill in `.agents/skills/`.

# Linters & Safety Checks

- Keep substantive executable code in standalone files with the appropriate language extension. Include those files in the language's formatting, linting and type checks where available. Simple command invocations, short expressions and non-executable fixtures can stay inline.

- Never suppress linter, formatter, or type-checker rules (`# noqa`, `# type: ignore`, `# ty: ignore`, `#[allow(...)]`, `#[expect(...)]`, `// ignore:`, `// ignore_for_file:`) as an escape hatch.
- Always refactor or rewrite the code to satisfy the check cleanly.
- Only suppress a rule as a last resort when satisfying it would materially complicate the code. When unavoidable, scope the suppression to the single rule and narrowest line/item, and include a brief reason explaining why refactoring would make the code more complex.

# Dependencies

- Dependencies and tooling must be well-maintained, backed by an active community, and community/industry standard for their ecosystem whenever possible (e.g., `tokio` and `serde` in Rust, `uv` and `sqlalchemy` in Python, official or widely adopted packages in Dart/Flutter).
- Before adding any dependency that does not meet those criteria (not well-maintained, lacking an active community, or not a community standard), ask the user for approval first.

# Database & Schema (`app/` — Drift, `plugin/` — SQLAlchemy)

- The Dart app uses `drift` and the Python plugin uses SQLAlchemy for local storage.
- Do not write or maintain database migrations (Drift migrations/snapshots/upgrade tests, Alembic revisions, or custom upgrade scripts) while the project is pre-launch (alpha).
- When a schema changes, drop and recreate the tables until launch.

# Comments & Tests as Documentation

- Write no comments by default. Rely on clear naming, types, and structure instead.
- Add a comment only when non-obvious context is strictly necessary and the code cannot be made self-explanatory on its own (besides the brief reason required on a last-resort lint suppression).
- Treat tests as living documentation of intended behavior: structure and name tests as readable behavioral sentences ("should ...") describing what the unit does:
  - `app/` (Dart / `flutter_test`): use `group('<subject>', ...)` and sentence-style `test('should ...', ...)`.
  - `plugin/` (Python / `pytest`): group by subject and name tests as behavioral sentences (e.g. `test_should_...` or `describe`/`it` style).
  - `relay/` (Rust / `#[test]`): group with `mod <subject>` and snake_case behavioral test names (e.g. `should_...`).

# Architecture & Code Structure

- **Feature-first layout (vertical slices):** organize code by feature or capability in its own directory (e.g., `notifications/`, `chat/`, `inbox/`, `pairing/`) rather than grouping the entire codebase purely by technical layer.
- **Hexagonal Architecture (Ports & Adapters):** keep the domain core completely isolated from external boundaries:
  - **Domain core:** application logic and state operate strictly on plain domain types, with no imports or dependencies on external frameworks, storage, transport, or platform SDKs (no Drift row types, SQLAlchemy ORM models, JSON-RPC/Noise/FCM wire DTOs, Flutter widgets, or Hermes SDK types).
  - **Ports:** the domain defines interfaces/traits/protocols for external capabilities in terms of domain types only.
  - **Adapters & boundary mappers:** every I/O or platform edge (database access via Drift/SQLAlchemy, wire protocol & transport via JSON-RPC/Noise/WebSocket/FCM, Flutter UI, Hermes plugin hooks) lives in an adapter layer that owns that boundary's library types and maps `boundary DTO/row ↔ domain` at the edge.
  - **Dependency direction:** adapters depend on the domain; the domain never depends on adapters.
- **Dependency Injection & Inversion of Control:** inject dependencies (ports/adapters, clocks, RNG/ID generators, storage, transports) explicitly via constructors or parameters rather than instantiating concrete dependencies internally or reaching into globals/singletons; wire concrete implementations at the composition root so every unit is directly testable in isolation.
- **Single source of truth for configuration, defaults, and constants:** define every shared configuration value, default, limit, or protocol constant (e.g., pagination sizes, timeouts, retry counts, payload limits) in one authoritative location rather than duplicating literals or diverging defaults across call sites. This does not require a single monolithic config file — colocate each config or constant in the owning feature/subsystem module and reference it everywhere else. Parse runtime/environment configuration once at the composition root into typed config objects and inject them via DI rather than reading environment variables or re-declaring defaults inside domain logic or adapters.
- **Centralize shared cross-cutting utilities:** keep feature-specific code in its feature slice, but place utilities that are genuinely useful across multiple features in a dedicated shared module organized by capability (not a catch-all `utils`/`misc` dumping ground) instead of copy-pasting them per feature. Shared utilities imported by domain code must remain pure and free of adapter or framework dependencies.
- **DRY implementation, DAMP ("moist") tests:**
  - **Production code:** minimize duplicated logic, rules, and values; extract shared behavior when multiple places encode the same policy or knowledge. Deduplicate shared rules rather than unrelated concepts that happen to look structurally similar — do not collapse distinct hexagonal boundaries (such as wire DTOs, storage rows, and domain models) into one type just to appear DRY.
  - **Tests:** favor **DAMP** (*Descriptive and Meaningful Phrases*) over strict DRY. Explicit repetition of inputs, setup, and expected values is preferable when it keeps each test self-contained and readable at a glance; use test helpers and builders to hide irrelevant construction boilerplate rather than obscuring the scenario or assertions (see `testing-best-practices`).
- **Prefer flat control flow where it improves clarity:** some nesting is normal and inevitable; do not contort logic or over-fragment code just to eliminate every indent. When nesting starts obscuring the happy path (e.g., arrow code, redundant `else` after an early exit, or deeply nested branches/loops), flatten it with guard clauses/early exits (`return`, `continue`, `break`, `?`, Rust `let ... else`) or by extracting a meaningful helper (or sub-widget in Flutter). When adding behavior to existing code, do not wrap an existing block in a new `if` just to minimize the diff — refactor the surrounding flow to stay flat instead.

# Workflow

- Do each task in its own dedicated `git worktree`, and clean up the worktree when finished.
- **Pull often:** other agents land work on `dev` while you're working. Fetch and rebase your worktree onto `origin/dev` before you start, at each clean stopping point and before your final checks. Re-read `AGENTS.md` if it changed.
- **Verify every task end to end with proof:** don't stop at unit tests or static checks — exercise the changed behavior on the real surface and show evidence. For UI or interaction changes (e.g., pairing, chat, menus), capture and show screenshots of the affected states; for relay, plugin, or integration changes, demonstrate the full flow working (e.g., the app communicating through the relay and Hermes stack).
- **Exercise realistic edge cases during verification:** go beyond the happy path and cover as many realistic edge cases as apply to the change — such as very short or very long inputs, unusual characters/Unicode/symbols, boundary sizes, or payloads that stress serialization and layout. Skip contrived or practically impossible edge cases; don't spend verification or defensive code guarding against scenarios that are unlikely to occur in practice.
- **Use the local testing environment for task verification:** when verifying runtime, integration, or cross-component behavior (relay, Hermes + plugin, or mobile app against the backend), use the `dev/` Docker testing environment via `uv run --project dev apollo-dev` rather than ad-hoc setups, raw `curl`, or live LLM APIs. Script deterministic LLM responses, voice calls and Pilot sessions, and inspect them, via `apollo-dev llm`, `apollo-dev voice` and `apollo-dev skydive` commands (see `README.md` for usage).
- **Use `apollo-dev device` for Android emulators:** it creates, boots, pairs, taps, captures and deletes one emulator per task ID (see `README.md`). Don't write your own scripts for what it covers, and don't start emulators by hand. If you need the `emulator` command for something it can't do, never pass `-grpc` without `-grpc-use-token`, which would let anyone on the network control the emulator.
- **Isolate verification environments per task:** assume other agents are running concurrently on the same machine. Give every ephemeral resource spun up for verification — `apollo-dev stack` instances, Android emulators, iOS simulators, and local servers — a task-specific name/instance (`<task-id>`) and non-conflicting ports; never reuse or interfere with resources belonging to other tasks.
- **Never call `wait` when only an emulator, simulator, VM or server is running:** they don't exit, so `wait` can sleep for up to 30 minutes. Don't batch `wait` with another command either, because that command may finish first and leave only the emulator running. Run the command alone and call `wait` only if its result says it was moved to the background.
- **Never wait longer than 5 minutes at a time:** `wait` has no time limit of its own, so run `sleep 300 &` first. `wait` returns when any job finishes, so the timer ends it. Then check that the work is still making progress before waiting again, and investigate if it isn't.
- **Clean up after verification:** once verification finishes, stop and remove every container, network, volume, image, emulator/simulator, and background process created for the task (including `uv run --project dev apollo-dev stack down <task-id>`) — scoped strictly to this task's resources so concurrent agents are unaffected.

## Desktop testing

- **Windows from macOS.** Skip native Windows builds and runtime tests for now. Flutter on macOS cannot build the Windows runner. Run the relevant Dart checks and shared widget tests locally and say when the Windows binary was unverified. If a change needs Windows, push it to a branch named `windows-check/<name>`. GitHub then builds and opens the Windows app, tries the shared Kotlin and draws with Pip's shaders, and publishes nothing. Delete the branch afterwards.
- **macOS.** Use `apollo-dev mac` for native Mac testing (see `README.md`): it starts a VM, installs and opens the app, takes pictures and videos, presses keys, clicks, drags and lists windows, each with the task ID. Don't write your own scripts for what it covers. As a general rule, test macOS-only features in a fresh VM. Shared cross-platform changes do not require a Mac VM on every run.
- Build the `.app` on the host before `up`. If two macOS VMs are already running, `up` waits for a free one, so run it in the background. Leave other tasks’ VMs and the base image alone.
- Exercise the changed flow in the guest, with `tart exec apollo-<task-id> <command>` for what `apollo-dev mac` can't do, and collect relevant logs on failure. Keep pairing codes and credentials out of artifacts.
- Always run `apollo-dev mac down <task-id>` right after the proof, including after failures.

# Review Workflow

- Once per user request, after finishing the changes and before yielding or committing, spawn a read-only subagent to check that the changes comply with `AGENTS.md` (not `docs/DESIGN.md`).
- Skip the review subagent when the request only changes documentation (e.g., `docs/`, `AGENTS.md`, skills, or Markdown files).
- Scope the review strictly to code added or modified for the current task; ignore pre-existing, untouched code.
- Tell the subagent that finding nothing is fine, omit all nits, and report only clear, high/critical violations of `AGENTS.md` rules within the task's changes.
- Also have the subagent note concrete opportunities to reduce unnecessary or deep nesting in the task's changes (e.g., via guard clauses/early exits or helper extraction, including when an edit wraps existing code in a new `if` instead of flattening it), but only when flattening genuinely improves readability — some nesting is fine and inevitable, so skip shallow or idiomatic nesting.
- Triage and fix only genuine issues in the task's changes as the main agent (do not fix findings in pre-existing untouched code), then stop — do not run the review subagent a second time for the same request. Run it again only for a new or follow-up user request.
