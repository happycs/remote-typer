# 0012. Sign releases with a self-signed certificate

- Status: Accepted
- Date: 2026-12-02

## Context and Problem Statement

0.1.0 and 0.1.1 were ad-hoc signed (0011). macOS records an ad-hoc app's permissions
by its code hash, which changes with every build, so each update made users grant
Accessibility and Screen Recording again. The "Apple Development" certificate (0006)
would keep them, but it carries personal details and isn't meant for distribution.

## Considered Options

1. Keep ad-hoc signing
2. A Developer ID certificate with notarization (paid Apple Developer Program)
3. A self-signed code signing certificate, the same for every release

## Decision Outcome

Chosen option: **3**. The certificate is "iwaller Code Signing", valid until 2056 and
shared by the author's apps. An app signed with it gets the designated requirement
`identifier "dev.zjf.RemoteTyper" and certificate leaf = H"4fb8…"`, which stays the
same across builds, so macOS keeps the permissions. Different apps have different
identifiers, so sharing the certificate doesn't share permissions.

The requirement is pinned in `UpdateTrust.signingRequirement`. The updater refuses a
package that doesn't meet it, and `scripts/package-release.sh` checks it before
packaging, so a release can't silently go back to ad-hoc or another certificate.

### Consequences

- Good: updates keep the permissions; no cost; no personal details in the signature.
- Bad: the first launch still needs **Open Anyway**, since the app isn't notarized.
- Bad: users of 0.1.0 and 0.1.1 grant the permissions once more when they update.
- Bad: the certificate's private key must be backed up. Losing it means a new
  certificate, a new pinned requirement, one more grant for every user, and a manual
  install, because installed copies would refuse packages signed with the new one.
- Bad: signing needs the certificate trusted for code signing on the Mac that
  builds releases (a password prompt once per Mac).

## Pros and Cons of the Options

- Option 1 is what 0.1.0 and 0.1.1 did; every update cost the user a trip to
  System Settings.
- Option 2 also removes the first-launch block, but costs USD 99 a year.

## More Information

Setup on a new Mac is in [development.md](../development.md#release-certificate).
