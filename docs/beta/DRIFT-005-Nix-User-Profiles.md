# DRIFT-005: Nix user profiles

Changes > Mac to repository shows the default user profile separately from
the active system profile. Expand the user list to see matches and unpinned
tools. Only a known user version differing from a single system pin counts
as drift. The comparison does not establish which binary wins on PATH.

## Disposable Mac test

On a fresh Apple silicon Tart guest with Nix, Homebrew, jq, the signed app
in ~/Applications and the usual nix-darwin /run link but no active system
or user profile, run:

```bash
NIX_ME_DISPOSABLE_PROFILE_VM=profile-vm bash tests/vm/test-nix-user-profile-drift.sh
```

The fixture creates a system link and installs three packages into the
guest's default profile. Never run it on a workstation. It checks that the
scan leaves both profiles, the flake and the applied manifest unchanged.

Verified the packaged scanner and native Changes screen on macOS 15.7.7
with Determinate Nix 3.26.0. Both system packages matched. The user profile
showed demo 1.0 against pin 2.0 as the sole Nix difference, stable 1.0 as a
match and my-tool 9.0 as unpinned. Neither panel had selection controls.
The guest was removed after testing. Legacy and multi-output cases are
covered by integration fixtures.
