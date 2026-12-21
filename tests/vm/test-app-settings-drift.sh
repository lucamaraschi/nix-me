#!/bin/bash
set -euo pipefail

# Only run against the dedicated Rectangle fixture in a disposable Tart guest.
if [[ "$(sysctl -n hw.model)" != VirtualMac* || "$(id -un)" != "admin" ||
      "${NIX_ME_DISPOSABLE_SETTINGS_VM:-}" != "settings-vm" ]]; then
  printf '%s\n' 'This test only runs in the disposable settings-vm guest.' >&2
  exit 64
fi

export NIX_ME_CONFIG_DIR="$HOME/settings-drift-fixture" NIX_ME_HOSTNAME=settings-vm
export NIX_ME_ACTION_DRY_RUN=0
backend="$HOME/Applications/Nix Me.app/Contents/Resources/management-api"
export NIX_ME_APP_STATE_ENGINE="$backend/nix-me-apps"
domain=com.knollsoft.Rectangle
saved="$NIX_ME_CONFIG_DIR/config/app-state/machines/settings-vm/settings.json"
[[ -x "$NIX_ME_APP_STATE_ENGINE" && -d /Applications/Rectangle.app && -f "$saved" ]]
[[ -z "$(git -C "$NIX_ME_CONFIG_DIR" remote)" ]]

temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
preview() {
  /bin/bash "$backend/nix-me-action" settings-preview <<<'{"appId":"rectangle","scope":"machine"}'
}
restore() {
  jq -c --arg path "$1" '{appId,scope,reviewToken,selectedPaths:[$path]}' "$temp/review" |
    /bin/bash "$backend/nix-me-action" settings-restore
}

cp "$saved" "$temp/before"
defaults delete "$domain" snapEdgeMarginTop 2>/dev/null || true
preview >"$temp/review"
jq -e 'any(.comparison.properties[]; .path == "/snapEdgeMarginTop" and
  .status == "missingLocally" and .canRestore and .savedValue == "7")' "$temp/review" >/dev/null
if restore /notOwned >"$temp/invalid"; then
  printf '%s\n' 'Restore accepted an unsupported property.' >&2
  exit 1
fi
jq -e '.error.code == "invalid_selection"' "$temp/invalid" >/dev/null

defaults write "$domain" snapEdgeMarginTop -int 11
if restore /snapEdgeMarginTop >"$temp/stale"; then
  printf '%s\n' 'Restore accepted a stale review.' >&2
  exit 1
fi
jq -e '.error.code == "review_outdated"' "$temp/stale" >/dev/null
[[ "$(defaults read "$domain" snapEdgeMarginTop)" == 11 ]]

defaults delete "$domain" snapEdgeMarginTop
preview >"$temp/review"
restore /snapEdgeMarginTop >"$temp/restored"
jq -e '.success and .restoredCount == 1 and (.dryRun | not)' "$temp/restored" >/dev/null
[[ "$(defaults read "$domain" snapEdgeMarginTop)" == 7 ]]
[[ "$(defaults read "$domain" NixMeUnrelatedFixture)" == preserved ]]
cmp "$temp/before" "$saved"
printf '%s\n' 'PASS: missing preference restored; stale and unsupported selections rejected; saved copy unchanged.'
