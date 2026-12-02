# 0011. Update from signed GitHub releases

- Status: Accepted; release signing superseded by 0012
- Date: 2026-12-02

## Context and Problem Statement

RemoteTyper is published on GitHub for other people to use. Without an updater, users
have to notice new versions themselves and reinstall by hand. There is no paid Apple
developer membership, so releases can't be signed with Developer ID or notarized, and
the "Apple Development" certificate (0006) carries personal details and isn't meant
for distribution.

## Considered Options

1. No updater; users download new releases by hand
2. Sparkle
3. Curtain's updater: GitHub's latest-release API, an Ed25519-signed zip, atomic
   replacement and restart, no third-party code

## Decision Outcome

Chosen option: **3**, ported from Curtain.

- Checking only happens when the user chooses **Check for Updates…**. Nothing runs in
  the background and nothing installs without consent.
- The release must carry `RemoteTyper.zip` and `RemoteTyper.zip.sig`. The signature
  is checked against the public key compiled into the app
  (`Sources/RemoteTyper/UpdateTrust.swift`) before the archive is opened.
- The archive may hold only regular files and directories under `RemoteTyper.app`.
  The new app must have the same bundle ID and public key, the advertised version,
  a higher version, a supported macOS version and the Mac's architecture.
- The new app is swapped in with `renamex_np(RENAME_SWAP)`; a small shell script waits
  for the old process to exit and opens the new one.
- Updating is refused while typing, and sending is refused while updating.
- Release builds are ad-hoc signed and arm64 only.

### Consequences

- Good: no dependencies and no Apple membership; a tampered download is rejected
  even though Apple's signature doesn't vouch for it.
- Bad: each update is a new ad-hoc signature, so macOS asks for Accessibility and
  Screen Recording again. The permission guide handles that.
- Bad: the first launch of a downloaded copy needs **Open Anyway** in System
  Settings because the app isn't notarized.
- Bad: losing the private key means installed copies can't update; users would
  have to install a new version by hand once.

## Pros and Cons of the Options

- Option 1 is simplest, but users stay on old versions.
- Option 2 is the usual choice, but adds a framework and an appcast to host.

## More Information

How to publish a release is in [development.md](../development.md#releasing).
