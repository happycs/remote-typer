# 0002. Don't type with Unicode key events

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

macOS can post a key event that carries an arbitrary Unicode string
(`CGEvent.keyboardSetUnicodeString`). If UU Remote forwarded it, any character,
Chinese included, could be typed without touching any input method.

It was tested by sending "你好". Home received two "a" keys, which its Chinese input
method turned into `a'a` with a candidate list. UU Remote forwards only the virtual key
code, and a Unicode event's key code is 0, the "a" key.

## Considered Options

1. Keep Unicode typing (method B) as an option
2. Remove it

## Decision Outcome

Chosen option: **2, remove it**. It fails silently and types the wrong characters,
which is dangerous when the target is a root shell.

### Consequences

- Good: no setting can type a string of "a"s into a server by mistake.
- Bad: Chinese needs another route (0003).

## More Information

Revisit this if the remote tool changes to one that forwards Unicode input, such as
Microsoft Remote Desktop. The test is test 3 in [design.md](../design.md#4-test-plan).
