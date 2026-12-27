# Read-only Nix version comparison

Tested the signed native build on a disposable Tart Mac (macOS 15.7.7,
Determinate Nix 3.26.0). The fixture built real store outputs and linked
its system profile at `/run/current-system` without activating nix-darwin.

| Package | Expected | Installed | Changes > Machine Drift |
| --- | --- | --- | --- |
| demo | 2.0 | 1.0 | Pending apply, not counted as live drift |
| missing | 1.0 | Unverified | Output differs, counted once |
| stable | 1.0 | 1.0 | Matches, shown on expansion |

The scan preserved the checkout, applied manifest and system profile.
The native panel had no selection controls. Homebrew reported an upgrade
for the declared `gh` formula (2.106.1 to 2.108.0) in the Updates inventory,
not in drift. Older manifests without store paths may show unverified values.

To repeat in a fresh disposable Apple Silicon guest, install Nix and Homebrew,
provide the signed bundle at `~/Applications/Nix Me.app`, and prepare the
usual nix-darwin `/run` symlink without an active system. Run
`NIX_ME_DISPOSABLE_VERSION_VM=version-vm bash tests/vm/test-nix-version-drift.sh`.
The fixture creates a temporary system link, so never run it on a workstation.
