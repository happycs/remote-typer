# Development

How to build, check and change RemoteTyper. For what the app does and why, see
[design.md](design.md).

## Build, test and run

- `make verify` runs every check below; run it before each commit. `scripts/check.sh`
  does the same.
- `swift build` is a quick compile check; `swift test` runs the `RemoteTyperCore` tests.
- `scripts/build-app.sh` builds, assembles and signs `build/RemoteTyper.app`. Always use
  it to produce the app: it signs with the "Apple Development" certificate, so macOS
  keeps the Accessibility and Screen Recording permissions across rebuilds. Ad-hoc
  signing makes the user grant them again every time.
- `Tools/make-icon/make-icon.sh` regenerates `Resources/AppIcon.icns` from
  `Tools/make-icon/make-icon.swift`.

### Checks

`make verify` stops at the first failure; `make format` formats the code. The tools
are chosen in [ADR 0007](adr/0007-official-swift-tooling-for-code-quality.md), and
the Makefile comes from the harness Swift overlay
([ADR 0013](adr/0013-run-checks-through-the-harness-makefile.md)).

| Step | Run by |
| --- | --- |
| Format and lint, rules in `.swift-format`; SW-02 | `make lint` (`swift format lint --strict` on `Package.swift Sources Tests Tools`) |
| Compile sources and tests with warnings as errors | `make lint` (`swift build --build-tests -Xswiftc -warnings-as-errors`) |
| Unit tests | `make test` (`swift test`) |
| Resource files | `make verify` (`plutil -lint Resources/Info.plist Resources/*.lproj/Localizable.strings`) |
| UI strings in every language | `make verify` (`swift Tools/check-strings/check-strings.swift`) |

The harness builds in `.build/harness`, so it doesn't invalidate the `swift build`
cache.

### Code rules

| ID | Rule | Exception |
| --- | --- | --- |
| SW-01 | No force unwraps, `try!` or implicitly unwrapped optionals (`.swift-format`) | `// swift-format-ignore: <Rule>`, with the reason on the line above |
| SW-02 | Every `swift-format-ignore` has a comment with the reason on the line above | None |
| SW-03 | No compiler warnings, in sources or tests | None |

Put the reason on its own line: swift-format ignores a `swift-format-ignore` comment
with anything after the rule names. The project has no baseline of existing
violations, so every violation fails.

### Checking the layout

A terminal without Screen Recording permission can't use `screencapture`. Instead, run
the binary with a snapshot path:

```sh
REMOTETYPER_SNAPSHOT=/tmp/shot.png build/RemoteTyper.app/Contents/MacOS/RemoteTyper
```

It writes `shot.png` (main window), `shot-settings.png`, `shot-update.png` (update
progress) and `shot-permissions.png`, then quits.

To watch the update progress window run through checking, downloading, verifying
and restarting without downloading anything:

```sh
open -n --env REMOTETYPER_DEMO_UPDATE=1 build/RemoteTyper.app
```

### Checking calibration on the remote

The terminal can't capture the remote window, but the app can. Start it with a
self-test directory; it calibrates on the target (pressing the switch key twice),
saves the result, detects five times the way sending does, writes `log.txt` and the
bottom-right and indicator images there, then quits:

```sh
open -n --env REMOTETYPER_SELFTEST=/tmp/selftest build/RemoteTyper.app
```

Add `--env REMOTETYPER_SELFTEST_TARGET=<bundle ID>` to pick the target, and
`--env REMOTETYPER_SELFTEST_DETECT_ONLY=1` to skip calibration and press no keys,
only detecting with the saved calibration.

Use `open`, not the binary directly: a process started from the terminal counts
as the terminal for Screen Recording. The target app must be the one RemoteTyper
picks on launch, with its window visible. It may fail with "couldn't activate
target" while you're using another app; run it again.

## Structure

- `Sources/RemoteTyperCore` holds pure logic with no AppKit: the key map, Alt codes,
  `TypingPlan` and indicator classification. Put anything testable here and add tests
  in `Tests/RemoteTyperCoreTests`.
- `Sources/RemoteTyper` is the app. The target defaults to `MainActor` isolation.
  `Typer`, `KeySender`, `ScreenCapture` and `WindowList` are `nonisolated` and run off
  the main thread; they reach the UI only through `TyperDelegate`.
- The settings popover (`SettingsViewController.swift`) is a SwiftUI `Form` with the
  `.grouped` style, hosted in AppKit, so it looks like System Settings. Everything
  else is AppKit.
- `AutoCalibration.swift` presses the switch key twice and finds the indicator with
  `RemoteTyperCore/IndicatorLocator.swift`; `IndicatorReader.swift` reads 中 or 英 with
  Vision; `Calibration.swift` saves the result per app, window size and screen scale.
  `IndicatorDetector.swift` does the detection before each send, falling back to
  reading "ENG". `SelfTest.swift` runs all of it from the terminal (see above).
- `Updater.swift` and `UpdatePackage.swift` check for, verify and install updates,
  ported from Curtain; the testable parts are in `RemoteTyperCore/Update.swift`.
- `PermissionGuide.swift` (the permission window and the System Settings drag bar) is
  ported from Barlet. Keep it close to Barlet's version.

## Conventions

- Record significant decisions (technology choices, approaches that were tried and
  dropped) as a new ADR in [adr/](adr/README.md).
- Swift 6.2, formatted by `swift format` with the rules in `.swift-format` (copied from
  Barlet): 4-space indentation, 120-column lines, no force unwraps or force `try`.
- Follow the macOS [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/).
  Use system controls instead of drawing your own, and test vibrancy in a running app:
  a behind-window material turned the main window's controls dark (see LESSONS.md).
  Check layout with the snapshot and colors in the running app.
- Code comments are in Chinese. README, docs and AGENTS.md are in English.
- Every UI string goes through `String(localized:)` with the English text as the key,
  and is added to both `Resources/en.lproj` and `Resources/zh-Hans.lproj`. An
  interpolated `Int` becomes `%lld` in the key; anything else becomes `%@`.
- Commit messages are in Chinese, in Barlet's style: a subject line describing the
  user-visible change, then a body explaining why.

## Constraints

These were learned by testing against the real setup. Don't undo them without
re-testing. The reasoning is in the decision records under [adr/](adr/README.md).

- **No Unicode typing.** UU Remote forwards key codes only; a Unicode key event arrives
  as the letter "a" ([ADR 0002](adr/0002-no-unicode-key-events.md)). Alt codes give
  `?` for Chinese ([ADR 0003](adr/0003-type-chinese-with-alt-codes.md)), so Chinese is
  rewritten as bash escapes and typed as ASCII
  ([ADR 0008](adr/0008-type-chinese-as-bash-escapes.md)).
- **No Return by default.** The target is often a root shell. Text with line breaks is
  sent only after the user confirms Return for that send, or turns on "Press Return at
  line breaks".
- **One switch key press.** Press the remote's 中/EN switch key at most once per send;
  a second press switches back ([ADR 0004](adr/0004-detect-remote-input-method-from-screenshots.md)).
  Calibration is the exception: it presses the key twice on purpose, so the remote
  ends up as it was.
- **No system permission prompts.** Don't call `AXIsProcessTrustedWithOptions` with
  the prompt option or `CGRequestScreenCaptureAccess`. Show `PermissionGuide` instead
  ([ADR 0005](adr/0005-permission-guide-instead-of-system-prompts.md)).
- **Nothing on disk.** Don't log or persist the typed text or whole-window
  screenshots; the text often contains passwords. Calibration keeps only the images
  cropped to the 中/英 indicator
  ([ADR 0014](adr/0014-calibrate-automatically-and-keep-the-calibration.md)). The updater writes only the
  downloaded app, in a temporary folder next to the installed one.
- **Don't write literal `\u` escapes in source or docs by hand.** Editing tools have
  turned them into the characters they encode. Build them in code (see
  `ShellEscapeTests`), and check with grep after editing.
- **Case-insensitive file system.** `tools/` and `Tools/` are the same directory. Check
  before deleting or renaming directories that differ only in case.

## Releasing

Releases are published at
[iwaller/remote-typer](https://github.com/iwaller/remote-typer/releases) and picked
up by **Check for Updates…** ([ADR 0011](adr/0011-update-from-signed-github-releases.md)).

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist`, for example to
   `0.2.0`, and commit.
2. Run `scripts/package-release.sh artifacts/release-keys/remote-typer-update.private-key`.
   It refuses to run with uncommitted changes. It builds an arm64 app signed with the
   release certificate in `build/release` (leaving `build/RemoteTyper.app` alone), and writes
   `RemoteTyper-arm64.dmg`, `RemoteTyper.zip` and `RemoteTyper.zip.sig`.
3. Create a GitHub release tagged `v0.2.0` (not a draft or prerelease) and attach the
   three files with exactly those names. Don't recompress or rename the zip after
   signing.

The private key is in `artifacts/release-keys/`, which Git ignores. Keep a copy in a
password manager. Without it, installed copies can't update. Only the public key is
committed, in `Sources/RemoteTyper/UpdateTrust.swift`; `scripts/build-app.sh` also
writes it into `Info.plist` as `RemoteTyperUpdatePublicKey`, and the signing tool
refuses a private key that doesn't match it. Don't change the public key.

### Release certificate

Releases are signed with a self-signed certificate, "iwaller Code Signing", shared by
the author's apps ([ADR 0012](adr/0012-sign-releases-with-a-self-signed-certificate.md)).
macOS keeps Accessibility and Screen Recording for an app signed by the same
certificate with the same bundle ID, so updates don't ask for them again. The app
pins the requirement in `UpdateTrust.signingRequirement`; the updater rejects a
package that doesn't meet it, and so does `scripts/package-release.sh`.

The certificate and its private key are in the login keychain. A backup
(`iwaller-code-signing.p12` and its password) belongs in the password manager. On a
new Mac, import the `.p12` into the login keychain, then trust it for code signing:

```sh
security import iwaller-code-signing.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db iwaller-code-signing.cer
```

`security find-identity -v -p codesigning` should then list it. Never sign a release
with another certificate or ad-hoc: every user would have to grant the permissions
again, and the updater would refuse the package.

## Testing against the real setup

Test in Notepad on home first, with Num Lock on, before trying the web terminal. With
Num Lock off, keypad digits act as arrow and Home keys, which the web terminal may send
to the server as control sequences. The test plan and results are in
[design.md](design.md#4-test-plan).
