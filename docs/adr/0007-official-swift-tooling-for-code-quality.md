# 0007. Use Apple's own tooling for code quality

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

The project needs formatting, linting and static checks that run before every commit,
without adding much to install. Which tools?

## Considered Options

1. Apple's tooling: `swift format` (bundled with Xcode 16 and later), the Swift 6
   compiler with warnings treated as errors, `plutil`, and Swift Testing
2. SwiftLint and SwiftFormat (third-party)
3. Periphery for unused code (third-party)

## Decision Outcome

Chosen option: **1**, wrapped in `scripts/check.sh`, plus a small project script,
`Tools/check-strings/check-strings.swift`, for UI strings.

| Check | Catches |
| --- | --- |
| `swift format lint --strict` with Barlet's `.swift-format` | Formatting, force unwraps, force `try`, implicitly unwrapped optionals, doc comments |
| `swift build -Xswiftc -warnings-as-errors` | Every compiler warning, including Swift 6 strict concurrency |
| `swift test` | Regressions in `RemoteTyperCore` |
| `plutil -lint` | Broken `Info.plist` or `.strings` files |
| `check-strings.swift` | UI strings missing from a language, unused keys, mismatched `%lld`/`%@` |

### Consequences

- Good: nothing to install beyond Xcode, and the same rules as Barlet.
- Good: Swift 6 language mode already rejects data races at compile time, which
  covers most of what a separate static analyzer would add for this code.
- Bad: swift-format has fewer rules than SwiftLint (no cyclomatic complexity or
  function length limits, for example).
- Bad: no unused-code detection. Periphery can be run by hand if that becomes a
  problem.

## More Information

`xcodebuild analyze` (the Clang static analyzer) was not adopted: it targets C and
Objective-C and adds little for a pure Swift package.
