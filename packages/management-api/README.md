# Management API

This package is the versioned process boundary used by the native app, CLI,
and future clients. Commands emit JSON on stdout and diagnostics on stderr.

- `nix-me-api` provides read-only snapshots and focused views.
- `nix-me-action` validates and performs explicit mutations.
- `nix-me-details` resolves package metadata lazily.

Application settings are captured through `settings-preview` and written only
after an explicit `settings-save` action. These actions can create or update
files under `config/app-state/{shared,profiles,machines}`; they never stage,
commit, or push repository changes. Local evaluation and apply include newly
created settings files before they are committed.

Settings previews include `comparison.properties`: JSON Pointer paths, redacted
`currentValue` JSON strings, and `notSaved`, `different`, `matching`, `preserved`,
or `missingLocally` status. This compares the chosen scope's exact
`settings.json`, not its inherited or applied configuration. Arrays and empty
objects are atomic properties; an empty object cannot clear saved children and
is marked `preserved`. Saved scalar values are shown only when the engine can
verify that the recipe owns the property and the value passes redaction.

With `supportsPropertySelection: true`, submit `selectedPaths` and the
`reviewToken` from the current preview to `settings-save` or
`settings-restore`. Save takes only the selected values from this Mac.
Restore requires each selected row to have `canRestore: true` and writes only
those keys, verifies them, and attempts rollback on failure. Restore is limited
to recipe-declared booleans, numbers, and strings in an unsandboxed app's own
preference domain; no scripts, app restarts, or repository writes occur.
Forced preferences and properties requiring recipe confirmation are not
restorable. Neither action accepts caller-supplied values. Changes after
review return `review_outdated` before writing; legacy CLI save requests
without a selection remain supported.

Configuration sources optionally include `propertyPaths` for JSON values files,
without their values. Built-in defaults are not user exports. The native app
automatically compares structured, allowlisted preferences when App Settings is
opened; reviewed source files are excluded and still require individual approval.

`settings-effective` accepts `{"appId":"rectangle"}` and reads the desired
host manifest's ordered values files. It returns `enabled` and one row per
supported property, with the effective value's source and overridden
contributions. Sources carry their scope, profile when applicable, and file
path. This is read-only and independent of the selected save destination; it
does not inspect the app or claim that the values are already applied. Whole-file
text and private values are not returned.

Changes uses `settings-drift-preview` to compare live settings against those
effective values, not against the selected save destination. Each differing
property can expose its winning `effectiveSource` and whether it can be saved
to the selected destination. Submit the same destination, the preview's
`reviewToken`, and the selected paths to `settings-drift-save` or
`settings-drift-restore`. Both reject stale reviews. Save only writes the
selected values to the destination. A fresh preview still shows drift when
another source wins and identifies the value already saved to that destination.
Restore requires the harness to be enabled and writes only the selected,
restorable effective values to this Mac, without changing configuration files.

Overview uses the read-only `settings-drift-scan` with an ordered `appIds` list.
It evaluates the desired manifest once and returns a machine-scope preview or
an error for each app. Automatic callers must select only installed apps with
allowlisted settings that do not require explicit read approval. The scan never
requests reviewed source text or writes any preferences or configuration files.

Comparison results are session-local and cleared
when refreshing or changing destination. Git status is last-known upstream data,
not evidence of a network fetch or successful publishing.

An empty capture returns `no_preferences` when there is no restorable saved
property and the engine identified the empty sources as `no_declared_values`
or `file_missing` (manual steps do not count as a source).
This is an informational state, not a successful comparison or permission to
save. Unknown reasons and read failures retain `nothing_captured`. Neither path
modifies saved settings, and clients must never infer that an unchecked app
matches the repository.

`appStateSettings.applications` merges the recipe registry with user-installed
bundles found in `/Applications` and `~/Applications`. Recipe-backed entries
include their recipe path and active built-in, shared, profile, and machine
value sources. Unmanaged installed bundles are included with
`recipeAvailable: false` and cannot be captured until a recipe is added.
Each recipe-backed entry also exposes `exportableSettings`, the exact
preference keys, structured files, and command-managed lists that can be
converted into harness JSON. An empty list is an explicit non-exportable
boundary, not an invitation for clients to inspect application data directly.
Entries with `requiresConfirmation: true` are reviewed source files. Clients
must obtain explicit approval before sending `confirmReviewedText: true` to
`settings-preview` and must carry the same confirmation into the action.

`harness-enable` changes the per-machine `enabled` marker to `true` and reports
that a configuration apply is required. It does not itself apply, stage, commit,
or push the change; the native app follows it with the normal Apply confirmation.

Projects are added through `project-preview` and `project-save`. The actions
write validated declarations under `config/projects/{shared,profiles,machines}`
and never clone, sync, apply, stage, commit, or push. Repository network access
remains an explicit `sync-projects` action.

Clients must invoke these executables rather than reading generated manifests,
Nix modules, or application-state files directly.

The current snapshot contract is version 1 and is recorded in
`schema/snapshot-v1.schema.json`. Additive fields may be introduced within a
version. Removing fields, changing their meaning, or changing their type
requires a new schema version and coordinated client fixtures.

`localAI` is an optional additive snapshot member for older-client
compatibility. New API responses always provide its version 1 read-only status,
and `nix-me-api local-ai` provides the focused view. Component states distinguish
known absence (`missing`, `notBuilt`, `stopped`, or `drifted`) from
`unavailable`; refresh is bounded and never builds DS4, downloads a model,
starts or stops a server, clones a checkout, applies harness state, or launches
an app.

Model download, cancellation, checksum, and cleanup are intentionally not part
of this status contract. The separate `local-ai-model-start`,
`local-ai-model-status`, and `local-ai-model-cancel` actions expose a private,
inspectable operation record. Only start launches the downloader. Status never
writes state or cleans files; it synthesizes a failed view for a dead worker.
Explicit start or cancel performs stale cleanup. Completed artifacts replace the
configured model atomically; failures and cancellation preserve the previous
model.

Run the contract tests from the repository root:

```sh
make test-api test-actions test-details
```

## Selective machine reconciliation

`bin/nix-me-drift` is the version 1 JSON boundary for `scan`, `preview`, `prepare`, `keep`,
and `restore`. It requires Python 3.9+, `NIX_ME_CONFIG_DIR`, and
`NIX_ME_HOSTNAME`, and runs as the logged-in user, never root. Nix-built app
bundles include Python in their runtime path. `NIX_ME_APPLIED_MANIFEST` may
override `/etc/nix-me/manifest.json` for tests.

`scan` compares a freshly evaluated desired manifest, the applied manifest,
and live Nix, Homebrew, and file state. It returns `token`, `configurationToken`,
`coverage`, `items`, `warnings`, and the machine-only save `destination`.
Coverage is explicit: a failed tool, unrealized source, private path, or
unsupported directory is never equivalent to a successful comparison.

The read-only `directories` array reports linked and recursive managed
directories. Each entry includes changed managed `files`, separate `localOnly`
names, and an `unchecked` count. Local-only contents are never read. Private
paths, suspected credentials, foreign links, and unsupported or unreadable
entries are excluded. The scan is bounded to 2,000 entries, 16 MiB total
and 512 KiB per file. Only modified and missing managed files count as drift.
To fetch a single unified diff, send `{"token":"...","id":"..."}` to
`directory-diff` using the opaque file ID from the scan. It rechecks the
scan and rejects stale requests. Directory IDs cannot be kept or restored.

The read-only `nixVersions` array compares `nixPackageDetails[].storeOutputs`
with direct references of the active `/run/current-system/sw` profile.
Each package has `expected` and `installed` version arrays and a status:
`matching` for verified outputs, `pending` for a changed declaration,
`different` for an absent or incomplete unchanged pin, or `unknown` when
the evidence is insufficient. An empty installed array is not proof of
uninstallation. Older manifests may lack output metadata. These rows never
enter the selectable `items` list. Homebrew drift checks presence only;
available upgrades belong to the snapshot's `updates.homebrew`.

The separate read-only `nixUserPackages` array lists direct active entries
in the default user profile, not dependencies or Home Manager generations.
Modern profiles use `nix profile list --json`; legacy profiles use
`nix-env --query --installed --json`. Each row gives a package name,
installed version (empty if unknown), expected system version (null if
unavailable), and status. Only `different` counts as drift: a known user
version differs from a single system pin. `matching`, `unpinned` and
`unknown` are informational. No user package appears in `items`.

The read-only `macAppStore` array compares `mas list` with the desired and
applied `software.homebrew.masApps` maps by numeric Store ID. Each row has
`storeId`, nullable `configuredName`, `installedName`, `installedVersion`
and a presence status. Only `missing` and `extra` count as local differences.
`installed`, `pendingAdd`, `pendingRemove` and `unknown` do not. A missing
baseline leaves unmatched apps unclassified. Failed or malformed inventory
sets `coverage.macAppStore` to false, never a list of missing apps. No rows
are selectable. The separate Updates endpoint alone uses `mas outdated`.

The optional read-only `systemPreferences` array compares declared scalar
settings with stored macOS defaults. Each row contains `scope`, `domain`,
`key`, display strings `configured` and `actual` (null when unavailable or
unset), and `status`. Only `different` and `missing` count as drift.
`matching`, `pending`, `unknown` (no baseline), and `unavailable` are
informational. These rows are not selectable. See the [scope and test notes](../../docs/beta/DRIFT-005-System-Preferences.md).

Other commands accept JSON on stdin: `{ "token": "...", "ids": ["..."] }`.
Select 1-100 IDs from the latest scan. The backend regenerates all paths and
commands from that scan; callers cannot supply mutation paths or shell code.
`preview` returns selected files' complete current/expected text, a unified
diff, and `reviewToken`. `prepare` previews every proposed repository edit and
returns a `proposalToken`; `keep` requires that token for all selections.
Preparing a file save reads only the selected managed files and rejects obvious
credentials. A recognized older checkout may receive the reviewed support
module and import along with its reviewed JSON file. Custom modules and
ambiguous layouts are rejected. Writes recheck original bytes and evaluate Nix;
validation failures roll back our writes without overwriting concurrent edits.
Content remains plain text in
the repository and Nix store; detection is not a substitute for human review.

`restore` confirms each selected item still matches the review immediately
before acting. It backs up file entries, runs scoped Homebrew actions without
force/zap/autoremove, and verifies the resulting state. Partial failures are
reported per item; a successful process exit alone is not proof of restoration.
Actions serialize per checkout, never stage/commit/push, and never silently
promote a machine override to a shared profile. `scan.publication` describes
saved-file Git status using local metadata only; it never fetches or claims that
the remote is current. Saved results list `filesWritten` for review and publishing
in the user's Git client.

`scan.destinations` lists the evaluated layers for this host, their original
source modules, overlay paths, and exact host membership. Send
`destinationsByItem` in `prepare` and `keep`, mapping every selected item ID to
its destination ID. Missing/extra entries and inactive destinations are rejected.
For older clients, a single `destinationID` still applies to the whole batch;
omitting both fields means this machine. Do not combine the two fields. A client
cannot supply arbitrary paths or inactive profiles. The proposal token binds
the destination, edits, and per-host impact, not just the selected packages.
Mixed saves evaluate all destination states together on every affected host,
without writing files first. Review includes grouped `destinations`, the exact
`destinationsByItem` map, and per-host effects for only the items reaching that
host. All destination files are written in one rollback-protected action. More
specific exceptions on other hosts are preserved and explained; an exception
on this host blocks an ineffective save. Profile conflicts fail validation.
Dotfiles cannot be saved to shared destinations. A host/type/profile membership
change invalidates review. The app does not move existing saved overrides when
choosing a new destination.

Test without modifying the current machine:

```sh
python3 tests/integration/test_machine_drift.py
nix eval --impure --json --file tests/integration/machine-state-eval.nix
```
