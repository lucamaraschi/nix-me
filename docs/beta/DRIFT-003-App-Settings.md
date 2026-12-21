# Disposable Mac: App Settings drift

Tested the locally built native app in a dedicated Tart guest running macOS
15.7.7 (24G720), with Rectangle 2.0.5 installed through Homebrew. The app used
its bundled management API and engine, a fixture checkout with no Git remote,
and a fixture manifest. No system configuration was activated.

| Check | Result |
| --- | --- |
| Compare | The native inspector showed live and saved values for Gaps and Hide menu bar icon, plus a restore-only Top snap margin that was not set locally. |
| Save one property | Selecting Gaps saved 12 in place of 5 to the machine's `settings.json`. Other saved and live preferences were unchanged. Nothing was staged or committed. |
| Restore one property | The confirmation showed only Hide menu bar icon (Yes to No). Restore changed that key, left the saved file and unrelated live keys unchanged, and reduced the displayed drift count. |
| Reject stale or unsupported selections | The same packaged backend refused an unknown key and rejected an outdated review after the live value changed. |
| Restore a missing key | The packaged backend set Top snap margin to the saved value (7) without changing the repository or the unrelated test preference. |

To repeat the backend checks with this guest fixture, run
`NIX_ME_DISPOSABLE_SETTINGS_VM=settings-vm bash tests/vm/test-app-settings-drift.sh`
inside the VM (or pipe the script to Bash through Tart). See the script for
the fixture paths and guard checks. Do not run on an everyday Mac.
