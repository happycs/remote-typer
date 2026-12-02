# Repository Guidelines

RemoteTyper is a macOS AppKit app that types text into UU Remote by synthesizing
keystrokes. Read [docs/development.md](docs/development.md) before changing code, and
[docs/design.md](docs/design.md) for how it works and the test plan. Decisions and
their reasons are in [docs/adr/](docs/adr/README.md); add a new record for significant
choices. Problems already hit are in [LESSONS.md](LESSONS.md); add an entry when you find
a new one.

- Run `scripts/check.sh` before committing (lint, warnings as errors, tests, strings);
  build the app with `scripts/build-app.sh`.
- Add every UI string to both `Resources/en.lproj` and `Resources/zh-Hans.lproj`.
- Code comments are in Chinese; docs are in English; commit messages are in Chinese.
- Keep the constraints in [docs/development.md](docs/development.md#constraints): no
  Unicode typing, no Return by default, one switch key press, no system permission
  prompts, nothing written to disk.
