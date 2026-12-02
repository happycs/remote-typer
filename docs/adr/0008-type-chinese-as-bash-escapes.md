# 0008. Type Chinese as bash escapes

- Status: Accepted
- Date: 2026-11-24
- Supersedes: [0003](0003-type-chinese-with-alt-codes.md)

## Context and Problem Statement

Test 4 typed `grep ... (END,result|返回结果) ...` into Notepad++ on home with Alt codes
(0003). The 80 letters and symbols arrived intact, so UU Remote does forward Option as
Alt and forwards keypad keys. But each Chinese character came out as `?`.

Windows keeps only the low byte of an Alt code above 255. 返 is GBK `B7 B5`, sent as
47029; Windows kept `B5`, which in code page 936 is only a lead byte, so it became
`?`. Every GBK character has a lead and trail byte of 0x81 or above, so none can be
typed this way in Unicode apps such as Notepad++ and Chrome. (Inferred from the result
and the codes; a check is to type Alt + 321 in Notepad, which should give `A`.)

Most of what is typed is shell commands on the Linux servers.

## Considered Options

1. Rewrite Chinese as bash `$'\uXXXX'` escapes and type pure ASCII
2. Unicode hex Alt codes: Alt, keypad `+`, then the hex code point
3. Type pinyin, read the candidate window with OCR, press the matching number
4. Keep Alt codes

## Decision Outcome

Chosen option: **1**, as the default Chinese method. Alt codes stay as a setting.
Option 3 may be added later for vi and Windows programs.

Each run of non-ASCII characters is rewritten according to the quotes around it, so
that bash joins the pieces back into the original argument:

| Where | `返回` becomes (X = the two `\u` codes) |
| --- | --- |
| Unquoted | `$'X'` |
| In double quotes | `"$'X'"` (close, insert, reopen) |
| In single quotes | `'$'X''` |
| In `$'...'` | `X` |

The main window shows the rewritten text before sending.

### Consequences

- Good: nothing changes on home. Windows only forwards ASCII, which test 1 showed
  arrives intact; the server's shell does the conversion.
- Good: deterministic, and as fast as typing English.
- Good: covers any character, including emoji (8-digit `\U` codes).
- Bad: only works where a shell parses the line: bash 4.2 or later (CentOS 7 has
  4.2; macOS's bash 3.2 doesn't support `\u`) or zsh, with a UTF-8 locale. In vi, a
  mysql prompt or a Windows program, the escape text is typed literally. The app
  can't tell where it is typing, so the user chooses, helped by the preview.
- Bad: the typed command is harder to read than the original.
- The rewriter tracks quotes only. `$( )`, backticks and here-docs aren't parsed;
  Chinese inside them is treated by the surrounding quotes.

## Pros and Cons of the Options

### 2. Unicode hex Alt codes

- Good: works in most Windows input boxes, including vi in the web terminal.
- Bad: needs `EnableHexNumpad` set in home's registry and a sign-out.
- Bad: untested in Chrome and the web terminal.

### 3. Pinyin with OCR

- Good: no change on home, works anywhere.
- Good: safe on failure: until a number is pressed nothing is committed, and Esc
  cancels.
- Bad: about a second per word, needs Screen Recording, and depends on the
  candidate window's layout. Polyphonic characters may need retries.
- A quick check with Vision OCR on a screenshot of the candidate bar read the
  numbered candidates correctly in about 250 ms.

## More Information

Check a server once with `echo $'\u4e2d'`; it should print 中.
