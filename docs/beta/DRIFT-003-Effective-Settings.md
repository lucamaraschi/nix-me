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
