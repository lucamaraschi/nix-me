# Disposable Mac acceptance: effective app settings

A locally packaged and ad-hoc signed Nix Me build ran on a dedicated Tart
guest (macOS 15.7.7, 24G720) with Rectangle 2.0.5. Its fixture supplied
an ordered desired manifest with built-in, shared, work-profile, and
machine files. The checkout had no remote, and no system generation was
activated. A separate Nix integration test verified the production manifest
uses the same scope order and file list as apply.

| Native or backend check | Result |
| --- | --- |
| Live vs. effective | Rectangle's live Gaps value was 12. Effective Settings showed 5 from the machine's file, without applying it. |
| Overridden values | Expanding Gaps showed 3 from the work profile, 2 from shared settings, and 1 from built-in defaults. |
| Per-property attribution | Hide menu bar icon came from the work profile; Top snap margin came from shared settings. |
| Source navigation | The work-profile link selected that profile's `settings.json` in Finder. |
| Read-only and private by default | The backend excluded the synthetic private field. Live preferences and settings files remained unchanged. Finder created only its usual untracked `.DS_Store` when revealing the profile. |

To rerun the packaged backend checks in a fresh disposable guest, use a
checkout at `~/settings-provenance-fixture`, an installed Rectangle, and the
locally built Nix Me bundle at `~/Applications/Nix Me.app`, then run
`NIX_ME_DISPOSABLE_SETTINGS_VM=provenance-vm bash tests/vm/test-app-settings-provenance.sh`.
The script sets fixture values and must not run on an everyday Mac.

## Changes: Selective Save and Restore

Tested a fresh Tart guest with the same macOS release, Rectangle version, and
ordered manifest. The native Changes > App Settings view initially reported
three differences: Gaps (12 vs. 5, machine), Hide menu bar icon (Yes vs. No,
work profile), and Top snap margin (unset vs. 8, shared).

- Save Selected wrote only Gaps (12) to the machine settings file. There were
  two remaining differences, and no preferences or Git index entries changed.
- Restore Selected previewed only Hide menu bar icon (Yes to No). It restored
  that value without altering the repository. The shared Top snap margin was
  still listed as restore-only, and the unrelated fixture key stayed intact.

After running the base fixture, run `bash tests/vm/test-app-settings-changes.sh
prepare` with the same disposable-guest guard. Run it with `saved` and then
`restored` after the matching native actions to verify the file and preferences.
No system generation was applied and no non-disposable host was targeted.

## Overview: Count and Shortcut

In a fresh Tart guest with the same fixture, Overview detected three differences
in one app. Review Differences opened Changes > App Settings with Rectangle
selected and the compared values already visible. After saving Gaps, the
Overview count dropped to two; after restoring Hide menu bar icon from the
work profile, it dropped to one. The shared Top snap margin remained unset.
These checks use a fixture manifest for app settings, not an activated system.
