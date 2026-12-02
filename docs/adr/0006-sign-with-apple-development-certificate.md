# 0006. Sign with the Apple Development certificate

- Status: Accepted
- Date: 2026-11-24

## Context and Problem Statement

macOS ties Accessibility and Screen Recording permissions to the app's code
signature. An ad-hoc signature changes on every build, so every rebuild made the user
grant both permissions again.

## Considered Options

1. Ad-hoc signing (`codesign --sign -`)
2. The "Apple Development" certificate in the keychain
3. A Developer ID certificate with notarization

## Decision Outcome

Chosen option: **2**. `scripts/build-app.sh` signs with "Apple Development" by
default; `CODESIGN_IDENTITY` overrides it. This is the same as Barlet.

### Consequences

- Good: permissions survive rebuilds.
- Bad: needs that certificate in the keychain to build.
- Bad: not meant for giving the app to other people; that would need option 3.

## More Information

The bundle identifier changed once, from `local.remote-typer` to
`dev.zjf.RemoteTyper`, which needed one more grant. Keep it stable from now on.
