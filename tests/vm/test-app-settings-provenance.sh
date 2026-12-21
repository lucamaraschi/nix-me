#!/bin/bash
set -euo pipefail

[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_SETTINGS_VM:-}" == provenance-vm ]] || exit 64

export NIX_ME_CONFIG_DIR="$HOME/settings-provenance-fixture" NIX_ME_HOSTNAME=provenance-vm
backend="$HOME/Applications/Nix Me.app/Contents/Resources/management-api"
export NIX_ME_APP_STATE_ENGINE="$backend/nix-me-apps"
export NIX_ME_DESIRED_MANIFEST="$HOME/provenance-vm-manifest.json"
cd "$NIX_ME_CONFIG_DIR"
[[ ! -d .git ]] || { printf '%s\n' 'A fresh fixture checkout is required.' >&2; exit 1; }
root=config/app-state
base=packages/app-state/values/test-provenance.yaml
shared="$root/shared/settings.json"
profile="$root/profiles/work/settings.json"
machine="$root/machines/provenance-vm/settings.json"
mkdir -p "$(dirname "$machine")"
printf '%s\n' 'rectangle: {gapSize: 1, snapEdgeMarginTop: 4}' >"$base"
printf '%s\n' '{"rectangle":{"gapSize":2,"snapEdgeMarginTop":8}}' >"$shared"
printf '%s\n' '{"rectangle":{"gapSize":3,"hideMenubarIcon":false,"apiToken":"test-value-do-not-display"}}' >"$profile"
printf '%s\n' '{"rectangle":{"gapSize":5}}' >"$machine"
jq -n --arg repo "$PWD" --arg base "$base" --arg shared "$shared" --arg profile "$profile" --arg machine "$machine" '
  {host:{hostname:"provenance-vm",machineName:"Disposable Provenance Mac",machineType:null,username:"admin"},
    appState:{enabled:true,settingsProfiles:["work"],valueSourceRoot:$repo,
      valueSources:[
        {path:($repo+"/"+$base),scope:"base",profile:null},
        {path:($repo+"/"+$shared),scope:"shared",profile:null},
        {path:($repo+"/"+$profile),scope:"profile",profile:"work"},
        {path:($repo+"/"+$machine),scope:"machine",profile:null}
      ]}} | .appState.valueFiles = [.appState.valueSources[].path]
' >"$NIX_ME_DESIRED_MANIFEST"
git init -q
git add .
git -c user.email=fixture@example.invalid -c user.name=Fixture commit -qm fixture

/usr/bin/defaults write com.knollsoft.Rectangle gapSize -float 12
printf '%s\n' '{"appId":"rectangle"}' | /bin/bash "$backend/nix-me-action" settings-effective >"$HOME/provenance-vm-review.json"
jq -e '
  .schemaVersion == 1 and .enabled and
  any(.properties[]; .path == "/gapSize" and .effective.value == "5" and
    .effective.source.scope == "machine" and
    [.inherited[].value] == ["3","2","1"] and .inherited[0].source.profile == "work") and
  any(.properties[]; .path == "/hideMenubarIcon" and .effective.value == "false" and
    .effective.source.path == "config/app-state/profiles/work/settings.json") and
  any(.properties[]; .path == "/snapEdgeMarginTop" and .effective.value == "8" and .effective.source.scope == "shared") and
  (tostring | contains("test-value-do-not-display") | not)
' "$HOME/provenance-vm-review.json" >/dev/null
[[ "$(defaults read com.knollsoft.Rectangle gapSize)" == 12 ]]
[[ -z "$(git status --porcelain)" ]]
printf '%s\n' 'PASS: configured winners, overridden values, file paths, private value exclusion, and no writes.'
