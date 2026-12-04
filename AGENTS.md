# Repository Guidelines

RemoteTyper is a macOS AppKit app that types text into UU Remote by synthesizing
keystrokes. Read [docs/development.md](docs/development.md) before changing code, and
[docs/design.md](docs/design.md) for how it works and the test plan. Decisions and
their reasons are in [docs/adr/](docs/adr/README.md); add a new record for significant
choices. Problems already hit are in [LESSONS.md](LESSONS.md); add an entry when you find
a new one.

- Run `make verify` before committing (lint, warnings as errors, tests, strings);
  `make format` fixes formatting. Build the app with `scripts/build-app.sh`.
- No force unwraps, `try!` or implicitly unwrapped optionals, and no compiler warnings.
  For a real exception, use `// swift-format-ignore: <Rule>` with the reason in a
  comment on the line above. See SW-01 to SW-03 in
  [docs/development.md](docs/development.md#code-rules).
- Add every UI string to both `Resources/en.lproj` and `Resources/zh-Hans.lproj`.
- Code comments are in Chinese; docs are in English; commit messages are in Chinese.
- Keep the constraints in [docs/development.md](docs/development.md#constraints): no
  Unicode typing, no Return by default, one switch key press, no system permission
  prompts, no typed text or whole-window screenshots on disk.
