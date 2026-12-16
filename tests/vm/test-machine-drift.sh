#!/bin/bash
set -euo pipefail

die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

# Require both a virtual machine and an explicit, root-owned opt-in.
[[ "$(/usr/bin/uname -s)" == Darwin && "$(/usr/sbin/sysctl -n hw.model)" == VirtualMac* ]] ||
  die "This test must run inside an Apple Silicon macOS VM."
[[ "$(/usr/bin/id -un)" == admin && "$HOME" == /Users/admin ]] ||
  die "Use a fresh guest with the admin account."
marker=/private/var/db/nix-me-disposable-drift
[[ -f "$marker" && ! -L "$marker" && "$(/usr/bin/stat -f '%Su:%Lp' "$marker")" == root:644 &&
   "$(<"$marker")" == nix-me-drift-vm ]] || die "Missing the disposable guest marker."

export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:/run/current-system/sw/bin:/etc/profiles/per-user/admin/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_INSTALL_CLEANUP=1
for cmd in nix brew jq python3 git; do command -v "$cmd" >/dev/null || die "$cmd is required"; done
/usr/bin/sudo -n /usr/bin/true || die "The guest must support unattended sudo."
[[ ! -e /run/current-system && ! -e /etc/nix-me/manifest.json ]] || die "Use an unconfigured guest snapshot."

source_root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d "$HOME/nix-me-drift-acceptance.XXXXXXXX")"
printf 'Evidence and fixture: %s\n' "$work"
export NIX_ME_CONFIG_DIR="$work/config" NIX_ME_HOSTNAME=drift-vm
unset NIX_ME_APPLIED_MANIFEST
mkdir -p "$NIX_ME_CONFIG_DIR"/{packages/management-api/bin,nix/modules/darwin} "$work/evidence"
cd "$NIX_ME_CONFIG_DIR"
cp "$source_root/tests/vm/drift-fixture.nix" flake.nix
cp "$source_root/flake.lock" flake.lock
cp "$source_root"/nix/modules/darwin/{management-api,machine-state}.nix nix/modules/darwin/
cp "$source_root"/packages/management-api/bin/{nix-me-drift,machine_drift.py,nix-me-activate-system} packages/management-api/bin/
api="$PWD/packages/management-api/bin/nix-me-drift"
chmod u+x "$api"
evidence="$work/evidence"
keep_file="$HOME/.nix-me-drift-keep"
restore_file="$HOME/.nix-me-drift-restore"
export NIX_CONFIG="experimental-features = nix-command flakes"
apply() {
  local phase="$1" system
  system="$(nix build --no-link --print-out-paths --impure "path:$PWD#darwinConfigurations.drift-vm.system")"
  /usr/bin/sudo -n "$system/etc/nix-me/activate-system" "$system" admin 2>&1 | tee "$evidence/$phase.log"
  [[ "$(readlink /run/current-system)" == "$system" ]] || die "Active system did not match the build"
  jq -e '.host.hostname == "drift-vm"' /etc/nix-me/manifest.json >/dev/null
}
scan() { "$api" scan | tee "$evidence/$1.json" | jq -e '.coverage.homebrew' >/dev/null; }
check_items() {
  jq -e --arg phase "$1" --argjson ids "$2" --slurpfile baseline "$evidence/baseline.json" '
    ([.items[].id] | sort) == (([$baseline[0].items[].id] + $ids) | sort)
    and (.coverage.files | ($phase == "pending-restore" or index(".nix-me-drift-keep") != null)
      and index(".nix-me-drift-restore") != null)
    and all(.warnings[]; startswith("Directory-managed content is not compared: ")
      or ($phase == "pending-restore" and . == "Build and apply the configuration to compare: .nix-me-drift-keep"))
  ' "$evidence/$1.json" >/dev/null ||
    die "Unexpected drift in $evidence/$1.json"
}
brew_list() { brew list --formula -1; }
for formula in figlet sl grepcidr; do
  if brew_list | grep -Fx "$formula"; then die "$formula must not be installed before testing"; fi
done
[[ ! -e "$keep_file" && ! -L "$keep_file" && ! -e "$restore_file" && ! -L "$restore_file" ]] ||
  die "Reserved test files already exist."

step "Build and apply the baseline"
nix flake lock
git init -q
git add .
git -c user.name='Drift Acceptance' -c user.email='drift@example.invalid' -c commit.gpgsign=false commit -qm baseline
baseline_commit="$(git rev-parse HEAD)"
for file in /etc/shells /etc/zshenv /etc/zshrc /etc/bashrc; do
  if [[ -f "$file" && ! -L "$file" ]] && ! grep -q nix-darwin "$file"; then
    [[ ! -e "$file.before-nix-darwin" ]] || die "A prior /etc backup exists: $file"
    /usr/bin/sudo -n mv "$file" "$file.before-nix-darwin"
  fi
done
apply baseline
[[ -L "$keep_file" && -L "$restore_file" && "$(<"$restore_file")" == "configured restore" ]]
scan baseline
jq -e 'all(.items[]; .change == "extra" and .kind != "file")' "$evidence/baseline.json" >/dev/null
check_items baseline '[]'
brew_list >"$evidence/brew-baseline.txt"

step "Create real Homebrew and managed-file drift"
brew install sl grepcidr
brew uninstall --formula figlet
rm "$keep_file" "$restore_file"
printf 'local keep\n' >"$keep_file"
printf 'local restore\n' >"$restore_file"
scan drift
check_items drift '["formula:sl","formula:grepcidr","formula:figlet","file:.nix-me-drift-keep","file:.nix-me-drift-restore"]'

step "Preview and keep only two selected items at different scopes"
jq '{token, ids:["formula:sl","file:.nix-me-drift-keep"],
  destinationsByItem:{"formula:sl":"type:vm","file:.nix-me-drift-keep":"machine:drift-vm"}}' \
  "$evidence/drift.json" >"$evidence/keep-request.json"
"$api" preview <"$evidence/keep-request.json" >"$evidence/preview.json"
jq -e '.files | length == 1 and .[0].current == "local keep\n" and .[0].expected == "configured keep\n"' "$evidence/preview.json" >/dev/null
"$api" prepare <"$evidence/keep-request.json" >"$evidence/proposal.json"
jq -e '
  (.affectedHosts | sort) == ["drift-peer","drift-vm"] and
  ([.files[].path] | sort) == ["config/machine-state/machines/drift-vm.json","config/machine-state/types/vm.json"] and
  ([.impact[].effects[]] == ["Install: sl","Install: sl"])
' "$evidence/proposal.json" >/dev/null
[[ -z "$(git status --porcelain)" ]] || die "Preview wrote configuration changes"
jq --slurpfile p "$evidence/proposal.json" '. + {proposalToken:$p[0].proposalToken}' \
  "$evidence/keep-request.json" >"$evidence/approved.json"
printf 'new unreviewed content\n' >"$keep_file"
if "$api" keep <"$evidence/approved.json" >"$evidence/stale-keep.json"; then die "A stale review was accepted"; fi
jq -e '.error.message | contains("changed")' "$evidence/stale-keep.json" >/dev/null
[[ -z "$(git status --porcelain)" ]] || die "Stale review wrote configuration changes"
printf 'local keep\n' >"$keep_file"
brew_list >"$evidence/brew-before-keep.txt"
cp /etc/nix-me/manifest.json "$evidence/applied-before-keep.json"
"$api" keep <"$evidence/approved.json" >"$evidence/kept.json"
jq -e '.success == true and (.results | length == 2) and all(.results[]; .success)' "$evidence/kept.json" >/dev/null
[[ "$(git rev-parse HEAD)" == "$baseline_commit" && -z "$(git diff --cached --name-only)" ]] ||
  die "Keep staged or committed files"
jq -e '.software == {formula:{sl:true}} and .files == {}' config/machine-state/types/vm.json >/dev/null
jq -e '.files[".nix-me-drift-keep"].text == "local keep\n" and .software == {}' config/machine-state/machines/drift-vm.json >/dev/null
brew_list | diff - "$evidence/brew-before-keep.txt"
cmp /etc/nix-me/manifest.json "$evidence/applied-before-keep.json"
[[ ! -L "$keep_file" && "$(<"$keep_file")" == "local keep" && "$(<"$restore_file")" == "local restore" ]]

step "Restore only the selected Homebrew and file changes"
scan pending-restore
check_items pending-restore '["formula:figlet","formula:grepcidr","file:.nix-me-drift-restore"]'
jq '{token, ids:["formula:figlet","formula:grepcidr","file:.nix-me-drift-restore"]}' \
  "$evidence/pending-restore.json" >"$evidence/restore-request.json"
git status --porcelain --untracked-files=all >"$evidence/before-restore.git"
shasum -a 256 config/machine-state/{types/vm,machines/drift-vm}.json >"$evidence/kept-config.sha256"
"$api" restore <"$evidence/restore-request.json" >"$evidence/restored.json"
jq -e '.success == true and (.results | length == 3) and all(.results[]; .success)' "$evidence/restored.json" >/dev/null
git status --porcelain --untracked-files=all | diff - "$evidence/before-restore.git"
shasum -a 256 -c "$evidence/kept-config.sha256"
[[ ! -L "$keep_file" && "$(<"$keep_file")" == "local keep" ]]
[[ -L "$restore_file" && "$(<"$restore_file")" == "configured restore" ]]
backups=("$restore_file".nix-me-backup-*)
[[ "${#backups[@]}" == 1 && "$(<"${backups[0]}")" == "local restore" ]]
brew_list | grep -Fx sl
brew_list | grep -Fx figlet
if brew_list | grep -Fx grepcidr; then die "Extra package was not removed"; fi
brew_list | grep -Fxv sl | diff - "$evidence/brew-baseline.txt"

step "Apply the kept configuration twice"
apply keep-first
[[ -L "$keep_file" && "$(<"$keep_file")" == "local keep" ]]
scan keep-first
check_items keep-first '[]'
system_before="$(readlink /run/current-system)"
apply keep-repeat
[[ "$(readlink /run/current-system)" == "$system_before" && -L "$keep_file" && "$(<"$keep_file")" == "local keep" ]]
scan keep-repeat
check_items keep-repeat '[]'
printf '\nPASS: real Homebrew and Home Manager drift converged. Evidence: %s\n' "$evidence"
