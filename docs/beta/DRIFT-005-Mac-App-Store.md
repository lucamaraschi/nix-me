# DRIFT-005: Mac App Store inventory

Changes > Mac to repository compares installed and configured apps by
App Store ID. Expand matches to see installed versions. Missing and
installed-only apps count as drift, but pending additions and removals do
not. The panel is read-only. Available versions belong to Updates.

## Disposable Mac test

On a fresh Apple silicon guest with Nix, Homebrew, jq, mas and the signed
app in ~/Applications, run:

```bash
NIX_ME_DISPOSABLE_MAS_VM=mas-vm bash tests/vm/test-mac-app-store-drift.sh
```

Tested on macOS 15.7.7 with Determinate Nix 3.26.0 and mas 7.0.0. The
guest had no App Store apps. Its real inventory command warned that
Spotlight indexing might be incomplete. The final backend correctly
reported unverified inventory rather than marking configured apps missing.

The native UI used a fixture with one missing app, one installed-only app,
one pending addition, one pending removal and one match (PDF-Expert and
PDF Expert, same ID). Only the first two counted as App Store drift.
The fixture logged only `list` during the scan and only `outdated` during
the Updates check. The simulated 2.1 to 2.2 update did not cause drift.
The flake and applied manifest were unchanged. No Apple ID, purchases or
app installations were needed. The guest was removed after testing.
