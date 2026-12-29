#!/bin/bash
set -euo pipefail
[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_MAS_VM:-}" == mas-vm ]] || exit 64
export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:$PATH"
export NIX_ME_CONFIG_DIR="$HOME/mas-fixture" NIX_ME_HOSTNAME=mas-vm
export NIX_ME_APPLIED_MANIFEST="$HOME/mas-applied.json"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1
export NIX_CONFIG="experimental-features = nix-command flakes"
backend="$HOME/Applications/Nix Me.app/Contents/Resources/management-api"
mkdir "$NIX_ME_CONFIG_DIR"
cd "$NIX_ME_CONFIG_DIR"
cat >flake.nix <<'NIX'
{
  outputs = { self }: let
    manifest = apps: {
      schemaVersion = 1;
      host = { hostname = "mas-vm"; machineName = "Disposable Store Mac"; username = "admin"; machineType = null; };
      software = {
        nixPackages = []; nixPackageDetails = [];
        homebrew = { formulae = []; casks = []; masApps = apps; };
      };
      projects = []; managedFiles = []; reconciliationVersion = 1;
    };
  in {
    darwinConfigurations.mas-vm.config.nixMe.manifest = manifest { "PDF-Expert" = 1055273043; Xcode = 497799835; New = 3; };
    applied = manifest { "PDF-Expert" = 1055273043; Xcode = 497799835; Removed = 4; };
  };
}
NIX
nix eval --json .#applied >"$NIX_ME_APPLIED_MANIFEST"
before="$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")"
if command -v mas >/dev/null; then
  real="$(mas list 2>"$HOME/mas-warnings.log")"
  "$backend/nix-me-drift" scan | jq -e --arg inventory "$real" --rawfile warnings "$HOME/mas-warnings.log" '
    if ($warnings | length) > 0 then
      (.coverage.macAppStore | not) and .macAppStore == [] and any(.warnings[]; contains("Mac App Store"))
    else .coverage.macAppStore and
    ([.macAppStore[] | select(.installedName != null) | .storeId] | sort) ==
    ($inventory | split("\n") | map(select(length > 0) | capture("^\\s*(?<id>[0-9]+)").id | tonumber) | sort)
    end'
  [[ "$real" == "$(mas list)" ]]
  printf '%s\n' 'PASS: live App Store inventory.'
fi

# Exercise the same shipped backend without an Apple ID or actual purchases.
mkdir bin
cat >bin/mas <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$HOME/mas-commands.log"
case "$*" in
  list) printf '%s\n' '1055273043  PDF Expert  (2.1)' '4  Removed (1.0)' '5  Local App (4.0)' ;;
  outdated) printf '%s\n' '1055273043  PDF Expert (2.1 -> 2.2)' ;;
  *) exit 1 ;;
esac
SH
chmod +x bin/mas
export PATH="$PWD/bin:$PATH"
python3 "$backend/machine_drift.py" scan | jq -e '
  .coverage.macAppStore and (.items | all(.kind != "mas")) and
  (.macAppStore | map({storeId, status}) | sort_by(.storeId)) == [
    {storeId:3,status:"pendingAdd"}, {storeId:4,status:"pendingRemove"},
    {storeId:5,status:"extra"}, {storeId:497799835,status:"missing"},
    {storeId:1055273043,status:"installed"}]'
[[ "$(cat "$HOME/mas-commands.log")" == list ]]
mas() { "$NIX_ME_CONFIG_DIR/bin/mas" "$@"; }
export -f mas
"$backend/nix-me-api" updates | jq -e '
  .updates.macAppStore | length == 1 and .[0].storeId == 1055273043 and .[0].availableVersion == "2.2"'
[[ "$(cat "$HOME/mas-commands.log")" == $'list\noutdated' &&
   "$before" == "$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")" ]]
printf '%s\n' 'PASS: read-only App Store presence and separate updates.'
