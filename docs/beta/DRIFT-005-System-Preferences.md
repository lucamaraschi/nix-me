# DRIFT-005: Declared system preferences

Changes > Mac to repository compares configured values with stored macOS
defaults, not the effective behavior of an app or a managed policy. Each
row identifies the user or system domain and key. Expand matching settings
to review them. There are no Save or Restore actions.

The manifest includes non-null booleans, integers, floats and strings from
the [mapped nix-darwin domains](../../nix/modules/darwin/system-preferences.nix).
Trackpad and mouse targets are checked separately. Arbitrary custom domains,
ByHost settings, SMB and structured declarations are outside this comparison.
The scanner uses only per-key `defaults read-type` and `defaults read` without
elevation. An unset key is not proof that macOS behaves differently.

An unchanged declaration with a different or unset stored value counts as
drift. New declarations and changes still matching the applied value are
pending. Without an applied preference baseline, mismatches are unverified.
Older generations need a configuration apply to establish that baseline.

## Disposable Mac test

On a fresh Apple silicon Tart guest with Nix, Homebrew, jq and the signed
app in ~/Applications, run:

```bash
NIX_ME_DISPOSABLE_PREFS_VM=prefs-vm bash tests/vm/test-system-preference-drift.sh
```

Verified the packaged scanner and native Changes view on macOS 15.7.7 with
Determinate Nix 3.26.0. The fixture used live defaults and synthetic desired
and applied manifests. The locale change (en_US to fr_FR) was pending,
GuestEnabled matched, and the array-valued Dock key was unreadable.
Only the unset Dock size and fixture Finder key counted as preference drift.
The compared values and manifests were unchanged. The guest was removed.
Integration tests also cover changed scalar values and type mismatches.
