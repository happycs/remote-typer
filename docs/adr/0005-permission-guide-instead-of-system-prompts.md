# 0005. Guide permissions with Barlet's window, not system prompts

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

The app needs Accessibility to post key events, and Screen Recording (optional) for
0004. How should it ask for them?

The system prompts (`AXIsProcessTrustedWithOptions` with the prompt option,
`CGRequestScreenCaptureAccess`) add the app to the list switched off, cover any
explanation window, and leave stale entries after the signature changes: the switch
looks on but has no effect. Barlet ran into the same problems and solved them.

## Considered Options

1. System prompts
2. Barlet's permission guide: an explanation window, plus a bar over System Settings
   from which the app can be dragged into the permission list
3. A plain text explanation

## Decision Outcome

Chosen option: **2**, ported from Barlet's `PermissionGuide.swift`.

- The window explains both permissions and opens on launch when Accessibility is
  missing. It's also under **Permissions…** in the app menu.
- Accessibility is polled once a second and picked up without restarting.
- Screen Recording only takes effect after a restart, so after the user allows it the
  window's button becomes **Reopen RemoteTyper**.

### Consequences

- Good: dragging the app in registers its current signature.
- Bad: when a stale entry from an older signature is already in the list, dragging the
  app in does nothing. So when the user clicks **Allow** for a permission the app
  doesn't have, the guide first removes the app's own entry with
  `tccutil reset <service> dev.zjf.RemoteTyper` (no admin rights needed) and quits a
  running System Settings, which otherwise keeps showing the old list. It does this
  once per pane per run, so a Screen Recording grant that waits for a restart isn't
  removed. Added after the 0.1.2 update, see [LESSONS.md](../../LESSONS.md).
- Good: same behavior as Barlet, so one way of doing it across the user's apps.
- Bad: about 800 lines of ported code. Fixes in Barlet have to be carried over by hand.
