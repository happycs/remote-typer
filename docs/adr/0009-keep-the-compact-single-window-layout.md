# 0009. Keep the compact single-window layout

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

A review against the macOS Human Interface Guidelines found three differences in the
main window: settings open from a button in a popover instead of a Settings window
(⌘,), an image button sits in the window frame, and the Send button and status are at
the bottom of the window. Should the layout follow the HIG pattern instead?

## Considered Options

1. Keep the current layout: target app at the top, text in the middle, remote input
   mode and Send at the bottom, settings in a popover
2. HIG pattern: toolbar with the target app, mode and Send; a separate Settings window
   with toolbar panes; no controls at the bottom

## Decision Outcome

Chosen option: **1**. The user compared both and found the current layout more
reasonable: it reads top to bottom in the order of use (choose the target, write the
text, check the mode, send), and the settings popover stays next to the window while
calibrating against UU Remote.

### Consequences

- Good: one compact window that floats over UU Remote; nothing else to open.
- Bad: differs from the HIG in the three points above. Don't "fix" them without asking.
- Still follow the HIG within this layout: standard window background, system
  controls, matching control sizes in a row (see LESSONS.md).

## More Information

Later the same day the user chose, from three sketches, to move the remote input mode
and the Chinese method (bash or PowerShell) into the top row next to the target app,
leaving only the status and Send at the bottom. Settings stay in the popover. Without
labels the two switches were unclear, so each has a label ("Remote input", "Chinese
to"). The Chinese options are named Bash and PowerShell, after the window the text is
typed into. "Linux" and "Windows" were tried and rejected: "Windows" suggests typing
straight into Notepad, which doesn't work.
