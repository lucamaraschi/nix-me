# DRIFT-005: Directory-managed dotfiles

In Changes, select Mac to repository and expand a modified or missing file.
The diff compares the configuration with this Mac. Directory files cannot be
selected, saved or restored. Local-only names are separate from the drift count;
their contents are not read. Private paths, suspected secrets and unsupported
entries are skipped. These checks are heuristic, not a guarantee of redaction.

## Disposable Mac check

Tested on macOS 15.7.7 (Apple silicon) with Nix 3.26.0 and the locally
signed native app. On a fresh disposable Tart guest with Nix, jq and the app
in ~/Applications, run `tests/vm/test-directory-drift.sh` as admin with
`NIX_ME_DISPOSABLE_DIRECTORY_VM=directory-vm`. The script creates a fixture
and leaves it available for inspection. It builds a real Nix store directory
and models Home Manager links directly; it does not activate a system.

The packaged API reported no initial differences for either link layout.
After replacing the directory link and one recursive leaf, the native Overview
shortcut opened Changes. Expanding the rows showed:

- Linked: nested/theme.conf changed from blue to green; size.conf was missing.
- Recursive: size.conf changed from 10 to 20. local.conf was listed separately
  and .env counted as unchecked. The unchanged nested link was not drift.

The script checked that review left the fixture, manifest and managed files
unchanged. The disposable guest was removed after inspection.
