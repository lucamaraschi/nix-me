#!/bin/bash
set -euo pipefail

[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_SETTINGS_VM:-}" == provenance-vm ]] || exit 64

cd "$HOME/settings-provenance-fixture"
root=config/app-state
machine="$root/machines/provenance-vm/settings.json"
domain=com.knollsoft.Rectangle

case "${1:-}" in
  prepare)
    [[ -z "$(git status --porcelain)" ]]
    [[ "$(defaults read "$domain" gapSize)" == 12 ]]
    defaults write "$domain" hideMenubarIcon -bool true
    defaults write "$domain" NixMeUnrelatedFixture -string preserved
    ;;
  saved)
    [[ "$(defaults read "$domain" hideMenubarIcon)" == 1 ]]
    ;;
  restored)
    [[ "$(defaults read "$domain" hideMenubarIcon)" == 0 ]]
    ;;
  *) exit 64 ;;
esac

if [[ "$1" != prepare ]]; then
  jq -e '. == {"rectangle":{"gapSize":12}}' "$machine" >/dev/null
  [[ "$(git diff --name-only HEAD)" == "$machine" ]]
  git diff --cached --quiet
  [[ "$(defaults read "$domain" gapSize)" == 12 ]]
  [[ "$(defaults read "$domain" NixMeUnrelatedFixture)" == preserved ]]
  if defaults read "$domain" snapEdgeMarginTop >/dev/null 2>&1; then
    exit 1
  fi
fi
printf 'PASS: app-settings Changes fixture (%s).\n' "$1"
