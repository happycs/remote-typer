# Lessons

Problems this project actually ran into, with the evidence. Don't add incidents from
other projects that haven't happened here.

Day-to-day rules live in [docs/development.md](docs/development.md). For each problem,
record what triggered it, the root cause, the rule or check that now catches it, and
the regression test if there is one. Once a rule is stable, move it into the
development guide and link to it from here instead of repeating it.

## 2026-12-04: Citrix showed ENG instead of 中/英, and detection said "unknown"

Calibration on Citrix had saved 英 and 中 correctly. When the user sent from a
PowerShell window, the session's taskbar showed "ENG": the English keyboard was
active, so there was no 中/英 indicator at all, and both differences were large (62
and 48). Detection now reads the text around the region when neither reference
matches, and "ENG" counts as English. The self-test on Citrix read "ENG" from the
strip next to the network and volume icons; on UU Remote the references still
match (1.9 and 35.3), so the fallback never runs there.

The self-test also showed two Citrix Viewer processes, each with a window of the
same size at the same place, and only one of them in RemoteTyper's target list
(`NSWorkspace.runningApplications` didn't include the other). `selectTarget` picks
a process from the list. Whether the list can pick the wrong Citrix session hasn't
been seen in use yet.

## 2026-12-04: Automatic calibration found the indicator but detection said "unknown"

The first version of automatic calibration
([ADR 0014](docs/adr/0014-calibrate-automatically-and-keep-the-calibration.md))
found 英 and 中 correctly on UU Remote, but every send stopped with "can't tell".
Two causes, found one after the other:

- The indicator is about 16 points. Comparing at a fixed position, a 1-pixel
  diagonal shift took the saved 中 from 0 to 29.8 against 中 and 35.6 against 英,
  which is "unknown". Detection now searches 4 points around the region.
- Captures were downscaled to one pixel per point. The references were cut from a
  whole-window capture; detection captured the small region on its own. The two
  were downscaled differently, so they never matched. The check at the end of
  calibration was loose enough to pass anyway. Captures now use the screen's own
  pixels, and the check requires a difference of 12 or less.

Guessing from the user's reports took three rounds. What settled it was a self-test
mode (`REMOTETYPER_SELFTEST`, see [docs/development.md](docs/development.md)) that
runs calibration and detection in the app and writes the images and differences to
a directory. It showed differences of 0 and 35. Run it before asking the user to
try again.

## 2026-12-04: Dragging the app in did nothing after updating to 0.1.2

0.1.2 is the first release signed with the release certificate; earlier ones were
ad-hoc. After updating, the Accessibility list still had the RemoteTyper entry from the
old signature, switched on but no longer matching. The permission guide said to drag
the app in, and the drag did nothing. The guide's comment claimed that a drag
re-registers the current signature; that is only true when there's no entry yet. The
guide now removes the app's own entry with `tccutil reset` and quits System Settings
before opening the pane (see the earlier entry about System Settings keeping a stale
list). `tccutil reset` for the app's own bundle ID works without admin rights; this was
checked from a terminal on com.apple.TextEdit.

## 2026-11-24: UU Remote turns Unicode key events into "a"

Typing "你好" with Unicode key events (`CGEvent.keyboardSetUnicodeString`) produced
`a'a` and a pinyin candidate list on home. UU Remote forwards only the virtual key
code, and a Unicode event's key code is 0, which is the "a" key; home's Chinese input
method then composed the two "a"s. It fails silently, typing the wrong text into what
may be a root shell. Unicode typing was removed ([ADR 0002](docs/adr/0002-no-unicode-key-events.md));
`Keystroke` has no Unicode case, and the mixed-text test in
[TypingPlanTests](Tests/RemoteTyperCoreTests/TypingPlanTests.swift) expects Chinese to
become an Alt code.

## 2026-11-24: NSBox with Auto Layout content overlapped the whole window

The first settings layout put an `NSStackView` inside an `NSBox` as its `contentView`.
The box didn't size itself from the stack's constraints, so the user's first screenshot
showed the input method controls drawn over the text field and the typing options.
The fix dropped `NSBox` for a bold header label in a plain stack, and later moved the
options into a popover with an `NSGridView`. Check layout with the
`REMOTETYPER_SNAPSHOT` render described in [docs/development.md](docs/development.md#checking-the-layout)
before handing a UI change over; there's no automated test for layout.

## 2026-11-24: Deleting `tools/` also deleted `Tools/`

While restructuring, the icon scripts were moved into a new `Tools/make-icon/`, then the
old `tools/` directory was removed with `rm -rf tools`. The file system is
case-insensitive, so both names are the same directory and the new scripts were
deleted too. They were rewritten from the earlier content. The rule is in
[docs/development.md](docs/development.md#constraints): check before deleting or
renaming directories that differ only in case.

## 2026-11-24: The terminal can't screenshot the app

`screencapture -l <window>` failed with "could not create image from window" because
the terminal has no Screen Recording permission, so layout couldn't be checked from a
script. The app now renders its own windows to PNG when `REMOTETYPER_SNAPSHOT` is set
(`Snapshot` in `AppDelegate.swift`), which needs no permission.

## 2026-11-24: swift-format broke the strings check

After `swift format` rewrapped long calls as `String(` + newline + `localized:`, the
first version of `check-strings.swift` reported 24 keys as unused: it searched for the
literal text `String(localized:`. It now allows whitespace after the parenthesis.
`scripts/check.sh` runs the check on the formatted sources, so reverting the fix fails
the check. The check was also verified to fail when a translation is deleted.

## 2026-11-24: Rebuilding under a running app broke its Accessibility permission

After `scripts/build-app.sh` ran while RemoteTyper was open, the user dragged the app
into the Accessibility list and nothing happened. The running process had started at
17:16; the build at 17:31 deleted and recreated `build/RemoteTyper.app`. macOS checks
the running process's code signature, and once the files behind it are replaced the
check fails, so the permission granted to the new bundle didn't apply to the old
process. `scripts/build-app.sh` now quits a running instance before replacing the
bundle and reopens it afterwards.

Reopening the app wasn't enough on its own: dragging it into the list still did nothing
and it didn't appear, even after `tccutil reset Accessibility dev.zjf.RemoteTyper`.
Bundle, signature and drag code all matched Barlet's. What fixed it was quitting System
Settings with ⌘Q and opening it again; then the drag worked. System Settings seems to
keep a stale list across these changes. The exact cause is unconfirmed, because the
terminal can't read the TCC logs or database. When a drag into a permission list does
nothing, quit and reopen System Settings before debugging the app.

## 2026-11-24: Alt codes typed Chinese as `?`

Test 4 typed a grep command with 返回结果 into Notepad++ on home. The letters were
right; each Chinese character became `?`. Windows keeps only the low byte of an Alt code
above 255 (47029 → `B5`), and a lone GBK lead byte can't be decoded. The forwarding was
fine: one `?` per character means Alt and the keypad arrived. Chinese is now typed as
bash escapes ([ADR 0008](docs/adr/0008-type-chinese-as-bash-escapes.md)). The cause is
inferred from the result, not traced on home.

## 2026-11-24: Literal `\u` escapes were rewritten into Chinese while editing

Writing `\u4e2d` into Swift tests and Markdown through the editing tools produced the
character 中 in the file instead, so the escape tests compared Chinese with Chinese
and an ADR showed `echo $'中'`. Tests now spell escapes as `{4e2d}` and build the
backslash in code; docs were fixed with a script and checked with grep. The rule is in
[docs/development.md](docs/development.md#constraints).

## 2026-11-24: macOS bash 3.2 doesn't support `\u` in `$'...'`

The first round-trip test ran `/bin/bash` and got the escapes back unchanged.
`\u` needs bash 4.2 or later. The test now uses Homebrew bash if present, otherwise
zsh. An early manual check had seemed to pass only because the grep pattern matched
by accident. A case where bash and zsh differ (a backslash before Chinese inside
`$'...'`) is checked only against the expected bash output.

## 2026-11-24: A translucent window background made the controls look wrong

The main window used `NSVisualEffectView` with `.behindWindow` blending as its
background. Every control inside then took the `VibrantLight` appearance: the selected
segment of "Remote input" turned dark gray with white text, and colors shifted with
whatever was behind the window, which the user flagged as wrong. The HIG's
[Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
page allows standard materials for backgrounds but says to choose where vibrancy is
allowed and to test it. The window now uses the standard background, which gives the
standard raised selected segment. An earlier version of this entry said the HIG
restricts materials to sidebars and popovers; the current HIG doesn't say that. The layout snapshot renders an
inactive window, so it can't show this difference; check active-window colors in the
running app.

## 2026-11-24: SwiftUI rendered outside a window gave a misleading snapshot

After the settings popover became a SwiftUI grouped `Form`, the layout snapshot showed
the switch rows taller than the others, with the label above the switch. The same form
rendered alone looked right. The snapshot had rendered the hosting view without a
window. `Snapshot` now puts the settings view in a borderless window and waits before
rendering, which gives the correct layout.

## 2026-11-24: The first space after the first word is dropped (open)

Seen four times on home, in Notepad++ and PowerShell: `grep -ahE ...` arrived as
`grep-ahE ...` and `certutil -hashfile app.war MD5` as `certutil-hashfile
app.war MD5`. Every other character arrived, including the later spaces; the
status said all characters were sent. Two runs at 10 characters a second were intact.

Ruled out so far: Notepad++ autocomplete (PowerShell has none) and speed alone (it
happened at 10 a second; the user finds that slow already). Switching the Mac to ABC
before activating UU Remote (commit f0246d5) didn't fix it. Still open: the remote
Windows input method treating the first word as a composition that the space commits,
and UU Remote dropping a key soon after it becomes active. Don't lower the default
speed again to hide this.

## 2026-11-24: The settings popover took on the glass background

On macOS 26 a popover is translucent glass. The SwiftUI grouped form in it showed the
dark terminal behind through its rows, and its buttons turned dark gray (vibrant
appearance). The form now has `.scrollContentBackground(.hidden)` with the window
background color, and the popover is shown with the plain aqua or dark aqua
appearance. The snapshot can't show this; check the popover in the running app.

## 2026-12-02: Citrix Viewer dropped Shift from every shifted character

Typed into Citrix Viewer (a cloud desktop client), `grep -A 40 -E 'a|b'` arrived as
`grep -a 40 -e 'a\b'`: capitals came out lowercase and `|` became `\`, while unshifted
characters were right. UU Remote had always typed them correctly. The synthesized
events set only the generic `maskShift` flag. A real left Shift also sets the
device-dependent bit (`NX_DEVICELSHIFTKEYMASK`, `0x02`), and Citrix uses it to decide
which Shift to send to Windows; without it, Shift is ignored. `KeySender` now adds the
left-side bits for Shift, Control and Option to every event it posts. Confirmed by hand
in Citrix Viewer and UU Remote; there's no automated test, since it needs the real
client.

## 2026-12-02: Every update asked for the permissions again

0.1.0 and 0.1.1 were ad-hoc signed, copying Curtain. macOS records an ad-hoc app's
Accessibility and Screen Recording grants by its code hash, which changes with every
build, so after each update the app was a stranger to macOS. The user caught it right
after the first release. Releases are now signed with a self-signed certificate
whose requirement is pinned in `UpdateTrust.signingRequirement`
([ADR 0012](docs/adr/0012-sign-releases-with-a-self-signed-certificate.md)); the
updater and `scripts/package-release.sh` both reject packages that don't meet it.
When copying a release process from another project, check what its trade-offs cost
this app's users.
