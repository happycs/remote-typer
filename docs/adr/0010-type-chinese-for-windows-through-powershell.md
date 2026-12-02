# 0010. Type Chinese for Windows programs through PowerShell

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

bash escapes (0008) only work where a Linux shell parses the line. Chinese is also
needed in Windows programs on home, such as Notepad++. Alt codes give `?` (0003). Paste
from the Mac is blocked, but copy and paste between programs on home works.

## Considered Options

1. Type an ASCII-only PowerShell command that rebuilds the text, shows it and puts it
   on the Windows clipboard; the user pastes it, or selects and copies the output
2. Unicode hex Alt codes, after setting `EnableHexNumpad` in home's registry
3. Pinyin with OCR of the candidate window

## Decision Outcome

Chosen option: **1**, as the Chinese method "PowerShell (show and copy)". The typed
command is:

```text
$t = [regex]::Unescape('...'); Set-Clipboard $t; $t
```

Inside the single-quoted string, `'` is doubled, a backslash is doubled, line breaks
and tabs become `\n` and `\t`, and non-ASCII characters become `\uXXXX` UTF-16 units
(an emoji takes two). Pure ASCII text without line breaks or tabs is typed as is.

The user checked on home that `Set-Clipboard -Value ([regex]::Unescape(...))` with
two `\u` codes put 中文 on the clipboard. The full command from the app is untested.

### Consequences

- Good: nothing changes on home; Windows PowerShell 5.1 (in Windows 10) has
  `Set-Clipboard`.
- Good: works for any Windows program that accepts paste, and multi-line text needs
  no Return presses.
- Bad: two extra steps: focus a PowerShell window first, then paste in the target.
- Bad: no use for the JumpServer web terminal, where paste is blocked; use 0008 there.
- Return is still pressed by the user, as with every other method.
