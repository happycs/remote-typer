# 0013. Run checks through the harness Makefile

- Status: Accepted
- Date: 2026-12-04

## Context and Problem Statement

The author's other projects use one entry point, `make verify`, from the harness
skill, so agents and CI run the same checks everywhere. RemoteTyper ran its checks
with `scripts/check.sh`. Should it switch, and does that change the tools chosen in
0007?

## Considered Options

1. Keep `scripts/check.sh` as the only entry point
2. Add the harness Swift overlay: a `Makefile` and `scripts/harness/swift_ratchet.py`

## Decision Outcome

Chosen option: **2**. The tools stay as in 0007: `swift format`, the compiler with
warnings as errors, `swift test`, `plutil` and `check-strings.swift`. `make verify`
runs them; `scripts/check.sh` now forwards to it, so existing habits keep working.

### Consequences

- Good: the same `make format`, `make lint`, `make test` and `make verify` as the
  author's other projects.
- Good: SW-02 checks that every `swift-format-ignore` gives a reason.
- Good: if warnings or lint violations ever have to be accepted temporarily, the
  overlay can record them in a baseline that may only shrink (`make ratchet-init`).
  The project has none today.
- Bad: one more script to keep in sync with the harness skill.
