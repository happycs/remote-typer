# 0004. Detect the remote input method from screenshots, with a manual override

- Status: Accepted; calibration superseded by [0014](0014-calibrate-automatically-and-keep-the-calibration.md)
- Date: 2026-11-24

## Context and Problem Statement

Letters typed as key codes become pinyin when home's input method is in Chinese mode.
The tool runs on the Mac and can't query home's input method. How does it know
whether home is in 中 or EN before typing?

Home's taskbar, with its 中/英 indicator, is visible inside the UU Remote window on
the Mac.

## Considered Options

1. Compare a screenshot of the indicator with two calibrated reference images, and
   let the user override the result
2. Let the user say which mode home is in, every time
3. Probe: type a letter, look for a candidate window, then erase it
4. Read the indicator with OCR
5. Add a shortcut on home that always selects English, such as Ctrl+Shift+0
6. Type everything with Alt codes (0003), so the mode doesn't matter

## Decision Outcome

Chosen option: **1 combined with 2**. The main window has a three-way control:

- **Auto**: capture and compare. If 中, press the switch key once and check again.
  If the result is unclear, stop and ask.
- **EN**: type straight away.
- **中**: press the switch key once, type, then set the control back to EN.

The user asked for the manual setting because detection may fail. Option 6 remains
available as a setting.

### Consequences

- Good: nothing changes on home, and it works with any input method whose indicator
  looks different in the two modes.
- Good: capture uses ScreenCaptureKit on the UU Remote window alone, so the tool's own
  floating window can't spoil the comparison.
- Bad: needs Screen Recording permission (0005) and a calibration step.
- Bad: resizing the UU Remote window or hiding the taskbar means recalibrating; the
  references are kept in memory only, so quitting does too.
- Bad: video compression adds noise. Comparison uses the mean grayscale difference
  and returns "unknown" when the result is close; see `InputModeReference`.
- The switch key is pressed at most once per send, because a second press would
  switch back.

## Pros and Cons of the Options

### 3. Probe

- Bad: leaves keystrokes in the target, which may be a root shell; erasing them relies
  on the same unknown state.

### 4. OCR

- Good: no calibration.
- Bad: the indicator is small, low resolution after compression, and some input
  methods draw an icon instead of a character.

### 5. Shortcut on home

- Good: one press always gives English.
- Bad: needs settings changed and an English keyboard installed on home.
