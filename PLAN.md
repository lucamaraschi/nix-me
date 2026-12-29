# Nix Me Plan

This document is the source of truth for repository-wide work that spans more
than one application or package. Update the status and decision notes in the
same pull request as the related change.

Last updated: 2026-10-19

## Current status

- [x] Separate `feature/configuration-harness` from the macOS application
  history. The harness branch is based directly on `main`; the app commits
  remain on their own branch.
- [x] Merge the native macOS application independently. Pull request #17
  preserved the ten application commits and merged them into `main`.
- [x] Complete and merge the configuration harness independently in pull
  request #19. Continued harness iteration lives in `docs/HARNESS_PLAN.md`.
- [x] Refactor the repository into explicit monorepo boundaries.
- [x] Move code without changing behavior, then repair imports and tooling.
- [x] Add path-aware validation and application-specific release workflows.

## Architectural boundaries

- Keep `flake.nix`, `flake.lock`, and `Makefile` at the repository root as the
  workspace entry points.
- Treat the management API as a versioned contract. Applications consume its
  JSON output instead of importing Nix files or harness internals.
- Give every independently runnable application its own README, tests, build
  command, and release lifecycle.
- Keep shared packages free of application UI and distribution concerns.
- Avoid combining directory moves with feature or behavior changes.

## Target layout

```text
apps/
  cli/
  macos/
  post-install-tui/

packages/
  app-state/
    catalog/
    engine/
    metrics/
    recipes/
    values/
  management-api/

nix/
  hosts/
  modules/
  projects/
  overlays/

tools/
  development/
  installation/
  release/

tests/
  integration/
  vm/

docs/
flake.nix
flake.lock
Makefile
PLAN.md
```

The layout is a target, not a requirement to move every file. A move should
make ownership or dependency direction clearer; otherwise the file stays at
the root.

## Milestones

### 1. Merge the configuration harness

Status: complete

- Finish the harness on `feature/configuration-harness` without app changes.
- Define its inputs, outputs, persistence format, and compatibility policy.
- Add focused unit and integration tests.
- Document how the CLI and management API invoke it.
- Merge it through an independent pull request.

Complete when the harness is on `main`, its tests run in CI, and no macOS UI or
distribution changes are included in its pull request.

### 2. Establish monorepo boundaries

Status: complete

- Create a dedicated repository-layout branch from the then-current `main`.
- Record ownership and dependency direction before moving files.
- Confirm the management API schema and versioning rules.
- Decide whether the CLI remains shell-based or becomes its own package while
  preserving its public commands.
- Add per-component development commands to the root `Makefile`.

Complete when every app and shared package has a documented purpose, public
interface, test command, and allowed dependencies.

### 3. Move files without behavior changes

Status: complete

- Move the macOS application to `apps/macos`.
- Move CLI entry points and CLI-only support code to `apps/cli`.
- Group harness components under `packages/app-state`.
- Group the API executable and schema under `packages/management-api`.
- Move reusable Nix configuration under `nix` while retaining the root flake.
- Relocate installation, release, and development scripts under `tools`.
- Update imports, paths, documentation, tests, and packaging scripts.

Complete when the pre-move and post-move commands produce equivalent results,
all existing tests pass, and the migration contains no intentional feature
changes.

### 4. Add scoped automation

Status: complete

- Run Swift tests and app packaging checks only when macOS app or shared API
  paths change.
- Run harness tests when app-state, API, or relevant Nix paths change.
- Run Nix formatting, evaluation, and VM tests for Nix configuration changes.
- Keep the macOS release workflow app-specific and tag-driven.
- Add explicit versioning and release rules for future applications.
- Add a lightweight repository-wide contract check for management API schema
  compatibility.

Complete when pull requests receive the smallest sufficient test set, shared
contract changes validate every consumer, and each distributable application
has an isolated release workflow.

### 5. Operational automation

Status: in progress

| ID | Status | Automation | Safety boundary |
|---|---|---|---|
| AUT-001 | Done | Retain an ad-hoc signed arm64 DMG from macOS pull-request CI for 14 days. | The artifact is for beta smoke testing and is not published as a release. |
| AUT-002 | Done | Run CLI and management contract checks when Local AI scripts or profile declarations change. | Tests use fixtures and never download a model. |
| AUT-003 | Done | Support signed and notarized GitHub prereleases from tags such as `v0.2.0-beta.1`. | Prereleases never update the stable Homebrew tap. |
| AUT-004 | Done | Open grouped weekly dependency pull requests for GitHub Actions, npm, Cargo, and Swift. | Dependency changes still require normal CI and review. |
| AUT-005 | Done | Open a reviewed flake-input update pull request on a fixed cadence. | Weekly automation maintains a draft PR, explicitly dispatches CI, and is gated by the cache policy and complete host manifest in `docs/NIX_UPDATES.md`. |
| AUT-006 | Ready for operator | Dispatch Rectangle and Raycast T3 runs, retain evidence, and prepare a stamp candidate. | The dispatch-only workflow and unsigned candidate path are complete. Register the documented UTM runner, perform both visible procedures, and sign only after human review; CI never owns the signing key. |
| AUT-007 | Planned | Protect stable release publication with a GitHub environment and required approval. | Beta prereleases may remain self-service; stable promotion must be deliberate. |
| AUT-008 | Planned | Run a scheduled disposable-host smoke test covering `make switch`, app launch, status refresh, and idempotence. | It must run only on an isolated runner or VM and must never target a developer workstation. |
| AUT-009 | Done | Build and install the native manager through Nix on opted-in managed Macs. | The package is source-filtered, ad-hoc signed locally, excludes Sparkle, and never substitutes for notarized external releases. |

The existing weekly application-state job remains responsible for catalog
freshness and T0-T2 regression checks. Automatic Nix lock-file updates and T3
signing are intentionally deferred because they can change an entire host or
assert visible behavior without sufficient review.

### 6. External beta readiness

Status: in progress

| ID | Status | Deliverable |
|---|---|---|
| BETA-001 | Done | Package and install the post-install TUI through Nix with a pinned Node 26 runtime and Darwin/Linux package builds in CI. |
| BETA-002 | Done | Add an opt-in beta profile that enables the application-state harness without changing existing hosts by default. |
| BETA-003 | Done | Publish a beta testing guide covering installation, rollback, diagnostics, and issue reports. |
| BETA-004 | Done | Make the native app detect and guide setup of its configuration checkout and command dependencies. |
| BETA-005 | Partial | Run the install and first-launch path on a disposable macOS host and record the result. Installation, activation, repeat apply, API refresh, app signing, and process launch passed; visual first-launch validation remains blocked by unavailable clone login credentials. See `docs/beta/BETA-005-2026-10-12.md`. |
| BETA-006 | Parked | Configure protected signing and notarization secrets for distributable macOS beta artifacts. The repository-side protection is complete; an Apple account holder must supply the Developer ID and App Store Connect credentials and run the documented release trial. See `docs/beta/BETA-006-2026-10-13.md` for the full handoff. |

### 7. Native first installation

Status: in progress

- [x] Preserve the terminal installer as a prerequisite bootstrap and move
  machine choices into the macOS app.
- [x] Add a lightweight locally built setup app that does not require
  notarization or compile the app-state engine.
- [x] Add validated, idempotent machine generation for the native flow.
- [x] Show machine discovery, profile selection, review, staged progress,
  inline diagnostics, retry, and verified completion in one window.
- [ ] Run the complete path twice in a disposable macOS VM and record timings
  and screenshots in a beta evidence note.
- [ ] Replace elapsed build messaging with structured Nix progress events after
  validating which event stream remains stable across supported Nix versions.

The detailed boundary, compatibility path, and verification commands live in
`docs/FIRST_INSTALL.md`.

## Machine reconciliation

This is independent of repository-versus-applied revision checks. The desired
configuration, last applied declaration, and live machine must be compared
separately. No automatic cleanup, Git writes, or global-profile promotion.

| ID | State | Scope |
| --- | --- | --- |
| DRIFT-001 | Implemented locally | Live Homebrew explicit additions/removals and single managed-dotfile content/mode differences; overview indication and selective review. |
| DRIFT-002 | Implemented locally | Primary Mac-to-configuration review/save with exact repository diffs, reviewed support upgrade for known older checkouts, and saved-file publication status. Discarding local changes is a separate destructive action. Stale-review checks, rollback, backups, and post-action verification protect both directions. |
| DRIFT-003 | Overview and Changes tested | Overview counts differing app settings and opens the first affected app in Changes. Changes shows the winning profile or file and lets you save or restore selected properties. App Settings retains the selected-copy and inherited-value views. Verified with Rectangle on disposable Macs. |
| DRIFT-004 | Implemented locally | Per-app/tool destination dropdowns with expandable source/path/host details. Mixed shared, type, profile, and machine destinations use one combined review and rollback-protected save. Evaluated membership and per-host effects preserve exceptions; stale assignments and conflicting peer profiles are rejected. Existing already-saved overrides are not automatically moved between scopes; dotfiles stay machine-only. |
| DRIFT-005 | Read-only tested | Comparisons cover [directory dotfiles](docs/beta/DRIFT-005-Directory-Dotfiles.md), [Nix user profiles](docs/beta/DRIFT-005-Nix-User-Profiles.md), [Mac App Store inventory](docs/beta/DRIFT-005-Mac-App-Store.md) and [declared system preferences](docs/beta/DRIFT-005-System-Preferences.md). Define ownership and restore semantics before enabling actions. |
| DRIFT-006 | Read-only tested | Changes compares pinned Nix system outputs with the active profile, separating pending applies from live differences. Homebrew upgrades stay under Updates. See `docs/beta/DRIFT-006-Nix-Versions.md`. |
| DRIFT-007 | Accepted | Disposable macOS tests passed for formula and cask restore, scoped Keep, repeat Home Manager activation, and the native Changes and Overview flows. See `docs/beta/DRIFT-007-2026-12-15.md`. |

## Decision log

- 2026-10-04: Adopt an explicit monorepo structure rather than splitting the
  macOS app and configuration harness into separate repositories.
- 2026-10-04: Keep the management API as the boundary between declarative Nix
  state and user-facing applications.
- 2026-10-04: Merge features independently before beginning directory moves.
- 2026-10-04: Keep the existing shell CLI for compatibility and isolate it in
  `apps/cli`; future rewrites must preserve its public command surface.
- 2026-10-04: Treat the post-install TUI as an independent application with
  Node 26.4+, a clean build, and its own path-scoped workflow.
- 2026-10-06: Separate beta artifact generation from stable release promotion.
  Dependency updates may be automated as reviewed pull requests, while Nix
  input updates, host switching, and T3 signing remain gated until isolated
  infrastructure and explicit trust boundaries are in place.
- 2026-10-19: Keep only unavoidable prerequisites in the terminal bootstrap;
  use a locally built native app for first-install decisions, progress, and
  recovery. Preserve the terminal-only path for automation and repair.
