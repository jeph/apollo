# Git

- Commit without signing (`git commit --no-gpg-sign` / `-c commit.gpgsign=false`).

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

# Database & Schema (`app/` — Drift)

- The Dart app uses `drift` for local SQLite storage.
- Do not write or maintain Drift database migrations while the app is pre-launch (alpha).
- When the schema changes, drop and recreate the tables — no schema snapshots, step-by-step migration files, or upgrade migration tests until launch.
