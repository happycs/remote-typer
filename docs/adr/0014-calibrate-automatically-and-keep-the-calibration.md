# 0014. Calibrate automatically and keep the calibration

- Status: Accepted
- Date: 2026-12-04

## Context and Problem Statement

Calibrating for 0004 took six steps across two windows: select the indicator, switch
the remote to EN, record, switch to 中, record, then detect once to check. The
references lived in memory only, so every launch started over. The user boxed a
whole strip of the taskbar, clock included, and a ticking clock pushes the
difference up until detection says "unknown". The user asked for something far
simpler, and pointed out that Windows always puts the indicator at the right end of
the taskbar.

## Considered Options

1. Keep the manual steps, but save the result
2. Press the switch key for the user: capture, toggle, capture, toggle back,
   capture, and find the indicator from what changed
3. Read the indicator with OCR alone, without references (0004 option 4)

## Decision Outcome

Chosen option: **2**, with OCR only to tell which image is EN, and the result saved.

- **Calibrate** activates the target and captures the whole window at the screen's
  own pixels four times over 750 ms, presses the switch key, waits for the "Wait after
  switching" setting, captures four more, presses it again and captures four more.
  The remote ends up as it was.
- The indicator is the pixels that stay still within each state, change after the
  first press and return after the second (`IndicatorLocator`). That rules out a
  blinking cursor, a ticking clock and a toast that appears after each press. The
  largest group of such pixels wins, and only if it holds two thirds of them.
- The bottom-right corner of the window (the right 60% of the bottom eighth, at
  least 60 points) is searched first, then the whole window. If neither works, the
  user drags a rough box and the same search runs inside it; if the box still has
  no clear indicator, the whole box is used.
- The region is captured once more on its own and must match almost exactly, the
  way detection captures it before each send.
- Detection captures 4 points around the region as well and compares the
  references at every offset inside it. The indicator is about 16 points, and a
  1-pixel shift alone made the first version answer "unknown" on UU Remote.
- When neither reference matches, detection reads the text in a strip 40 points
  wider on each side. "ENG" means the remote uses an English keyboard with no
  Chinese input method, so the 中/英 indicator is gone and typing is English.
  Seen on Citrix, where the session was switched to ENG after calibrating.
- Captures are never scaled. A first version captured at one pixel per point: the
  whole-window capture and the small region capture were downscaled differently,
  so the same indicator differed between calibration and detection, and detection
  failed on UU Remote. Calibrations are stored per screen scale as well.
- Vision text recognition reads the two images: 中 is Chinese; 英, A or EN is
  English. One readable image is enough. Otherwise the user clicks the image that
  shows English. After an automatic match, **Swap** fixes a wrong guess.
- The result is saved in UserDefaults per target app and window size, so windowed
  and full-screen are calibrated once each. Up to 20 entries are kept.

### Consequences

- Good: one click on the common Windows setup, and nothing to redo after a restart.
- Good: the region is tight around the indicator, so the clock can't spoil it.
- Bad: calibration presses the switch key twice in the target. Shift alone types
  nothing; Ctrl+Space could reach the target if the remote doesn't treat it as the
  switch key.
- Bad: a whole-window capture at Retina resolution is about 5 MB per frame, 12
  frames per calibration. They are dropped as soon as the indicator is found.
- Bad: small indicator images are now written to disk, which relaxes "nothing on
  disk". They are cropped to the indicator plus 2 points; whole-window captures are
  never saved. A box the user draws by hand can be larger.
- Not tested on the remote yet: the thresholds come from synthetic tests and a local
  OCR check of rendered 10 to 14 point glyphs, which misread some dark-on-light
  sizes.
