#!/bin/bash
set -euo pipefail
[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_PREFS_VM:-}" == prefs-vm ]] || exit 64
export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:$PATH"
export NIX_ME_CONFIG_DIR="$HOME/prefs-fixture" NIX_ME_HOSTNAME=prefs-vm
export NIX_ME_APPLIED_MANIFEST="$HOME/prefs-applied.json"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1
export NIX_CONFIG="experimental-features = nix-command flakes"
api="$HOME/Applications/Nix Me.app/Contents/Resources/management-api/nix-me-drift"
mkdir "$NIX_ME_CONFIG_DIR"
cd "$NIX_ME_CONFIG_DIR"
snapshot() {
  /usr/bin/defaults read -g AppleLocale
  /usr/bin/defaults read /Library/Preferences/com.apple.loginwindow GuestEnabled
}
before="$(snapshot)"
locale="$(defaults read -g AppleLocale)"
[[ "$locale" =~ ^[a-zA-Z0-9_-]+$ ]]
guest="$(defaults read /Library/Preferences/com.apple.loginwindow GuestEnabled)"
cat >flake.nix <<NIX
{
  outputs = { self }: let
    pref = scope: domain: key: value: { inherit scope domain key value; };
    manifest = language: {
      schemaVersion = 1;
      host = { hostname = "prefs-vm"; machineName = "Disposable Preferences Mac"; username = "admin"; machineType = null; };
      software = {
        nixPackages = []; nixPackageDetails = [];
        homebrew = { formulae = []; casks = []; masApps = {}; };
      };
      projects = []; managedFiles = []; reconciliationVersion = 1;
      systemPreferences = [
        (pref "user" "-g" "AppleLocale" language)
        (pref "user" "com.apple.dock" "tilesize" 32)
        (pref "system" "/Library/Preferences/com.apple.loginwindow" "GuestEnabled" ($guest == 1))
        (pref "user" "com.apple.dock" "persistent-apps" "unsupported")
        (pref "user" "com.apple.finder" "NixMeFixtureMissing" true)
      ];
    };
  in {
    darwinConfigurations.prefs-vm.config.nixMe.manifest = manifest "fr_FR";
    applied = manifest "$locale";
  };
}
NIX
nix eval --json .#applied >"$NIX_ME_APPLIED_MANIFEST"
files="$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")"
"$api" scan | jq -e '
  (.items | all(.kind != "preference")) and
  (.systemPreferences | map({key, status}) | sort_by(.key)) == [
    {key:"AppleLocale", status:"pending"},
    {key:"GuestEnabled", status:"matching"},
    {key:"NixMeFixtureMissing", status:"missing"},
    {key:"persistent-apps", status:"unavailable"},
    {key:"tilesize", status:"missing"}]'
[[ "$before" == "$(snapshot)" && "$files" == "$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")" ]]
printf '%s\n' 'PASS: read-only system preference comparison.'
