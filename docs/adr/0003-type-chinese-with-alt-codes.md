# 0003. Type Chinese with Alt codes

- Status: Superseded by [0008](0008-type-chinese-as-bash-escapes.md). Test 4 typed every Chinese character as `?`
- Date: 2026-11-24

## Context and Problem Statement

Chinese characters are composed on home: its input method shows the candidate
window, and UU Remote carries only key codes (0002). So the characters have to be
produced on home. How can a stream of key codes make home produce a given character?

## Considered Options

1. Alt codes: hold Option (Alt on Windows) and type the character's code page value
   on the keypad
2. Type pinyin and pick candidates
3. Rewrite Chinese as a bash escape, such as `$'\u4f60\u597d'`
4. Paste

## Decision Outcome

Chosen option: **1, Alt codes**, using code page 936 by default. Each character is
planned on its own, so mixed text works: letters as key codes, Chinese as Alt codes.

### Consequences

- Good: doesn't depend on home's input method state.
- Good: can also be used for letters and symbols, which makes typing independent of
  the input method entirely.
- Bad: four to six keys per character, so it's slower.
- Bad: needs Num Lock on at home. With it off, keypad digits act as arrow and Home
  keys, which a web terminal may send to the server as control sequences.
- Bad: needs UU Remote to send the Mac's Option key as Alt and to forward keypad keys.
- Bad: only characters in the code page can be typed; emoji, for example, can't.

## Pros and Cons of the Options

### 2. Pinyin

- Good: works wherever typing by hand works.
- Bad: the tool can't see the candidates, so homophones, traditional characters and
  names come out wrong unless someone checks every one.

### 3. Bash escapes

- Good: pure ASCII, so it only needs method A.
- Bad: works only at a bash prompt, not in vi, other programs or inside quotes; it
  changes the command the user wrote.

### 4. Paste

- Bad: blocked, which is the reason the tool exists.

## More Information

If test 4 fails after checking Num Lock and UU Remote's Option mapping, the fallback
is option 2 with manual checking.
