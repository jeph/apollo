# Git

- Commit without signing (`git commit --no-gpg-sign` / `-c commit.gpgsign=false`).
- Use [Conventional Commits](https://www.conventionalcommits.org/) for all commit messages (e.g. `feat(relay): ...`, `fix(plugin): ...`, `docs: ...`, `chore: ...`, `refactor(app): ...`, `test: ...`).

# Project Layout & Checks

- `plugin/` — Hermes platform plugin (Python, `uv`, `ruff`, `ty`):
  - `uv run ruff format --check`
  - `uv run ruff check`
  - `uv run ty check`
- `relay/` — Stateless WebSocket/push relay (Rust, `cargo`, `rustfmt`, `clippy`):
  - `cargo fmt --check`
  - `cargo clippy --all-targets --all-features -- -D warnings`
- `app/` — Mobile client (Flutter / Dart, `dart format`, `dart analyze`, `very_good_analysis`):
  - `dart format --output=none --set-exit-if-changed .`
  - `dart analyze --fatal-infos`

# Linters & Safety Checks

- Never suppress linter, formatter, or type-checker rules (`# noqa`, `# type: ignore`, `# ty: ignore`, `#[allow(...)]`, `#[expect(...)]`, `// ignore:`, `// ignore_for_file:`) as an escape hatch.
- Always refactor or rewrite the code to satisfy the check cleanly.
- Only suppress a rule as a last resort when satisfying it would materially complicate the code. When unavoidable, scope the suppression to the single rule and narrowest line/item, and include a brief reason explaining why refactoring would make the code more complex.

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

# Code Structure

- Organize code by feature (vertical slices): group everything belonging to a feature or capability in its own directory (e.g., `notifications/`, `chat/`, `inbox/`, `pairing/`) rather than organizing the entire codebase purely by technical layer.
