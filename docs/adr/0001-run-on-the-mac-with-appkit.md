# 0001. Run on the Mac, built with AppKit

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

Text has to reach a JumpServer web terminal that blocks pasting. The chain is
Mac → UU Remote → a Windows PC ("home") → Chrome → JumpServer → Linux. Nothing can be
installed on the customer's side. Where should the typing tool run, and what should it
be built with?

## Considered Options

1. On the Mac, as a native AppKit app
2. On the Mac, as a SwiftUI app
3. On home, as a C# WinForms app (run through PowerShell `Add-Type`, or as an exe)
4. On the customer's machines

## Decision Outcome

Chosen option: **1, on the Mac with AppKit**. The user works on the Mac, the text
starts there, and the user asked for the tool to live there.

### Consequences

- Good: no software on home, and no need to get the text onto home first (it's
  unknown whether UU Remote's clipboard sync works).
- Good: AppKit gives direct control of a small floating window, a popover, overlay
  windows for region selection, and the permission guide ported from Barlet (0005).
- Bad: keystrokes pass through UU Remote and then Chrome, so the tool is limited by
  what UU Remote forwards (0002).
- Bad: the tool can't query home's input method and has to infer it (0004).

## Pros and Cons of the Options

### 2. SwiftUI

- Good: less layout code.
- Bad: floating panels, popovers anchored to buttons, borderless overlay windows and
  the System Settings drag bar all need AppKit anyway.

### 3. On home, C# WinForms

- Good: one forwarding layer fewer; Windows APIs can read and set home's input method.
- Bad: the text would first have to get from the Mac to home.
- Bad: not what the user wanted. A first version was written and then dropped.

### 4. On the customer's machines

- Bad: installing software there isn't allowed.
