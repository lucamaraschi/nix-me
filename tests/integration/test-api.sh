#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nix-me-api-test.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT

export NIX_ME_CONFIG_DIR="$REPO_DIR"
export NIX_ME_SKIP_UPDATES=1
export NIX_ME_DESIRED_MANIFEST="$TEMP_DIR/desired-manifest.json"
export NIX_ME_APPLIED_MANIFEST="$TEMP_DIR/applied-manifest.json"
FIXTURES_DIR="$REPO_DIR/packages/management-api/test/fixtures"
export NIX_ME_APP_STATE_ENGINE_VERSION="0.1.0"
export NIX_ME_APP_STATE_STATUS="$FIXTURES_DIR/app-state-status-v1.json"
export NIX_ME_LOCAL_AI_STATUS="$FIXTURES_DIR/local-ai-status-healthy-v1.json"
export NIX_ME_APPLICATION_CATALOG="$TEMP_DIR/application-catalog.json"

cat >"$NIX_ME_APPLICATION_CATALOG" <<'JSON'
{
  "applications": [
    {
      "name": "Unsupported Fixture",
      "bundleId": "com.example.UnsupportedFixture",
      "appPath": "/Applications/Unsupported Fixture.app"
    }
  ]
}
JSON

grep -Fq 'nix eval --impure --json "path:$CONFIG_DIR#' \
  "$REPO_DIR/packages/management-api/bin/nix-me-api"
grep -Fq 'NIX_ME_SOURCE_REVISION="$source_revision" nix eval' \
  "$REPO_DIR/packages/management-api/bin/nix-me-api"

cat >"$NIX_ME_DESIRED_MANIFEST" <<'JSON'
{
  "schemaVersion": 1,
  "host": {
    "hostname": "contract-test",
    "machineName": "Contract Test",
    "machineType": "test",
    "username": "tester"
  },
  "software": {
    "nixPackages": [],
    "nixPackageDetails": [],
    "homebrew": {"formulae": [], "casks": [], "masApps": {}}
  },
  "projects": [],
  "source": {"contentHash": "fixture", "lockHash": "fixture"}
}
JSON

jq '
  .source.contentHash = "applied-fixture" |
  .source.lockHash = "applied-lock"
' "$NIX_ME_DESIRED_MANIFEST" >"$NIX_ME_APPLIED_MANIFEST"

"$REPO_DIR/apps/cli/bin/nix-me" api snapshot >"$TEMP_DIR/snapshot.json"

schema_version="$(jq -r '.properties.schemaVersion.const' \
  "$REPO_DIR/packages/management-api/schema/snapshot-v1.schema.json")"
jq -e --argjson version "$schema_version" '.schemaVersion == $version' \
  "$TEMP_DIR/snapshot.json" >/dev/null

jq -e '
  .schemaVersion == 1 and
  (.generatedAt | type == "string") and
  (.host.hostname | type == "string") and
  .configuration.applyState == "pending" and
  ((.configuration.desiredSource | type) == "object") and
  .configuration.changes == {
    softwareChanged: false,
    projectsChanged: false,
    appSettingsChanged: false,
    flakeInputsChanged: true,
    repositoryChanged: true,
    filesComplete: false,
    files: []
  } and
  (.inventory.desired.nixPackages | type == "array") and
  (.inventory.desired.nixPackageDetails | type == "array") and
  (.inventory.desired.homebrew.casks | type == "array") and
  (.updates.homebrew | type == "array") and
  (.updates.macAppStore | type == "array") and
  (.updates.nixFlake | type == "array") and
  (.projects | type == "array") and
  .appState.schemaVersion == 1 and
  .appState.engine == {available: true, version: "0.1.0"} and
  .appState.configuredRecipeCount == 2 and
  .appState.driftCount == 2 and
  .appState.manualResidueCount == 1 and
  .appState.lastApply == {
    status: "succeeded",
    time: "2026-10-05T17:56:00Z",
    message: "Applied 2 configured recipes"
  } and
  .appState.verification == {
    verifiedRecipeCount: 1,
    unverifiedRecipeCount: 1
  } and
  .appState.warnings == [] and
  .localAI.schemaVersion == 1 and
  .localAI.health == "healthy" and
  .localAI.ds4Checkout.state == "ready" and
  .localAI.piDs4Checkout.state == "ready" and
  .localAI.extension.state == "linked" and
  .localAI.runtime.state == "built" and
  .localAI.model.state == "present" and
  .localAI.server.state == "stopped" and
  .localAI.configuration == {state: "current", driftCount: 0} and
  .localAI.remediation == [] and
  (.warnings | type == "array")
' "$TEMP_DIR/snapshot.json" >/dev/null

for endpoint in status inventory updates projects app-state app-state-settings local-ai manifest; do
  "$REPO_DIR/apps/cli/bin/nix-me" api "$endpoint" >"$TEMP_DIR/$endpoint.json"
  jq -e '.schemaVersion == 1' "$TEMP_DIR/$endpoint.json" >/dev/null
done

jq -e '
  .appStateSettings.schemaVersion == 1 and
  .appStateSettings.root == "config/app-state" and
  (.appStateSettings.enabled | type == "boolean") and
  (.appStateSettings.activeProfiles | type == "array") and
  (.appStateSettings.applications | length > 0) and
  all(.appStateSettings.applications[];
    (.id | type == "string") and
    (.name | type == "string") and
    (.installed | type == "boolean") and
    (.capturable | type == "boolean") and
    (.captureKinds | type == "array") and
    (.managedPaths | type == "array") and
    all(.managedPaths[]; type == "string" and length > 0) and
    (.manualSteps | type == "array") and
    all(.manualSteps[]; type == "string" and length > 0) and
    (.exportableSettings | type == "array") and
    all(.exportableSettings[];
      (.kind | IN("preference", "file", "command")) and
      (.label | type == "string" and length > 0) and
      (.source | type == "string" and length > 0) and
      (.requiresConfirmation | type == "boolean")) and
    (.recipeAvailable | type == "boolean") and
    (.recipePath == null or (.recipePath | type == "string")) and
    (.appPath == null or (.appPath | type == "string")) and
    (.configured | type == "boolean") and
    (.configurationSources | type == "array") and
    all(.configurationSources[];
      (.scope | IN("builtIn", "shared", "profile", "machine", "external")) and
      (.label | type == "string") and
      (.propertyPaths == null or (.propertyPaths | type == "array")) and
      (.path | type == "string"))) and
  any(.appStateSettings.applications[];
    .bundleId == "com.example.UnsupportedFixture" and
    .installed == true and
    .recipeAvailable == false and
    .capturable == false) and
  any(.appStateSettings.applications[];
    .id == "rectangle" and
    .configured == true and
    any(.configurationSources[];
      .scope == "builtIn" and
      .path == "packages/app-state/values/rectangle.yaml")) and
  any(.appStateSettings.applications[];
    .id == "ghostty" and
    .managedPaths == ["~/.config/ghostty/config"] and
    .capturable == true and
    .exportableSettings == [{
      kind: "file",
      label: "Reviewed text settings file",
      source: "~/.config/ghostty/config",
      requiresConfirmation: true
    }]) and
  any(.appStateSettings.applications[];
    .id == "rectangle" and
    any(.exportableSettings[];
      .kind == "preference" and
      .source == "com.knollsoft.Rectangle/launchOnLogin")) and
  any(.appStateSettings.applications[];
    .id == "bambu-studio" and
    .exportableSettings == [{
      kind: "file",
      label: "Structured settings file",
      source: "~/Library/Application Support/BambuStudio/BambuStudio.conf",
      requiresConfirmation: false
    }]) and
  any(.appStateSettings.applications[];
    .id == "onepassword" and
    (.manualSteps | length) == 1 and
    (.manualSteps[0] | contains("Vaults")) and
    (.manualSteps[0] | contains("credentials")) and
    (.manualSteps[0] | contains("private databases")))
' "$TEMP_DIR/snapshot.json" >/dev/null

jq -e --slurpfile snapshot "$TEMP_DIR/snapshot.json" '
  .appState == $snapshot[0].appState and
  .warnings == ($snapshot[0].warnings + $snapshot[0].appState.warnings)
' "$TEMP_DIR/app-state.json" >/dev/null

jq -e --slurpfile snapshot "$TEMP_DIR/snapshot.json" '
  .localAI == $snapshot[0].localAI and
  .warnings == $snapshot[0].warnings
' "$TEMP_DIR/local-ai.json" >/dev/null

jq -e '
  .properties.appState."$ref" == "#/$defs/appState" and
  .properties.appStateSettings."$ref" == "#/$defs/appStateSettings" and
  (."$defs".appStateSettings.type | index("null")) != null and
  ."$defs".appStateSettings.required == [
    "schemaVersion",
    "root",
    "enabled",
    "activeProfiles",
    "applications"
  ] and
  ."$defs".appState.required == [
    "schemaVersion",
    "engine",
    "configuredRecipeCount",
    "driftCount",
    "manualResidueCount",
    "lastApply",
    "verification",
    "warnings"
  ] and
  ."$defs".appState.properties.lastApply.properties.status.enum == [
    "succeeded",
    "partial",
    "declined",
    "failed",
    null
  ] and
  ."$defs".appState.additionalProperties == true and
  .properties.localAI."$ref" == "#/$defs/localAI" and
  ."$defs".localAI.required == [
    "schemaVersion",
    "health",
    "summary",
    "ds4Checkout",
    "piDs4Checkout",
    "extension",
    "runtime",
    "model",
    "server",
    "configuration",
    "remediation"
  ] and
  ."$defs".localAI.properties.health.enum == ["healthy", "degraded", "unavailable"] and
  ."$defs".localAI.properties.server.properties.state.enum == ["running", "stopped", "unavailable"] and
  ."$defs".localAI.additionalProperties == true
' "$REPO_DIR/packages/management-api/schema/snapshot-v1.schema.json" >/dev/null

cat >"$TEMP_DIR/fake-local-ai-doctor" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_LOCAL_AI_LOG"
cat "$FAKE_LOCAL_AI_STATUS"
SH
chmod +x "$TEMP_DIR/fake-local-ai-doctor"

(
  unset NIX_ME_LOCAL_AI_STATUS
  export NIX_ME_LOCAL_AI_DOCTOR="$TEMP_DIR/fake-local-ai-doctor"
  export FAKE_LOCAL_AI_LOG="$TEMP_DIR/fake-local-ai.log"
  export FAKE_LOCAL_AI_STATUS="$FIXTURES_DIR/local-ai-status-degraded-v1.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api local-ai >"$TEMP_DIR/local-ai-live.json"
)
jq -e '
  .localAI.health == "degraded" and
  .localAI.piDs4Checkout.state == "missing" and
  .localAI.runtime.state == "notBuilt" and
  .localAI.model.state == "missing" and
  .localAI.configuration == {state: "drifted", driftCount: 2} and
  (.localAI.remediation | length) == 5
' "$TEMP_DIR/local-ai-live.json" >/dev/null
grep -qx -- '--json' "$TEMP_DIR/fake-local-ai.log"

NIX_ME_LOCAL_AI_STATUS="$FIXTURES_DIR/local-ai-status-unavailable-v1.json" \
  "$REPO_DIR/apps/cli/bin/nix-me" api local-ai >"$TEMP_DIR/local-ai-unavailable.json"
jq -e '
  .localAI.health == "unavailable" and
  .localAI.ds4Checkout.state == "unavailable" and
  .localAI.server.state == "unavailable" and
  .localAI.configuration == {state: "unavailable", driftCount: null}
' "$TEMP_DIR/local-ai-unavailable.json" >/dev/null

NIX_ME_LOCAL_AI_STATUS="$FIXTURES_DIR/local-ai-status-malformed.json" \
  "$REPO_DIR/apps/cli/bin/nix-me" api local-ai >"$TEMP_DIR/local-ai-malformed.json"
jq -e '
  .localAI.health == "unavailable" and
  .localAI.model.state == "unavailable" and
  .localAI.configuration.driftCount == null and
  (.warnings | any(. == "The local-AI status fixture is malformed or unreadable"))
' "$TEMP_DIR/local-ai-malformed.json" >/dev/null

(
  unset NIX_ME_LOCAL_AI_STATUS
  export NIX_ME_LOCAL_AI_DOCTOR=""
  "$REPO_DIR/apps/cli/bin/nix-me" api local-ai >"$TEMP_DIR/local-ai-tool-unavailable.json"
)
jq -e '
  .localAI.health == "unavailable" and
  (.warnings | any(. == "The local-AI status tool is unavailable"))
' "$TEMP_DIR/local-ai-tool-unavailable.json" >/dev/null

cat >"$TEMP_DIR/slow-local-ai-doctor" <<'SH'
#!/bin/bash
sleep 5
SH
chmod +x "$TEMP_DIR/slow-local-ai-doctor"
(
  unset NIX_ME_LOCAL_AI_STATUS
  export NIX_ME_LOCAL_AI_DOCTOR="$TEMP_DIR/slow-local-ai-doctor"
  export NIX_ME_LOCAL_AI_TIMEOUT_SECONDS=1
  "$REPO_DIR/apps/cli/bin/nix-me" api local-ai >"$TEMP_DIR/local-ai-timeout.json"
)
jq -e '
  .localAI.health == "unavailable" and
  (.warnings | any(. == "The local-AI status check timed out"))
' "$TEMP_DIR/local-ai-timeout.json" >/dev/null

mkdir -p "$TEMP_DIR/fake engine"
cat >"$TEMP_DIR/fake engine/nix-me-apps" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_APP_STATE_ENGINE_LOG"
case "${1:-}" in
  --version)
    echo "nix-me-apps 9.8.7"
    ;;
  status)
    jq --arg version "9.8.7" '.engine.version = $version' "$FAKE_APP_STATE_STATUS"
    ;;
  *)
    exit 98
    ;;
esac
SH
chmod +x "$TEMP_DIR/fake engine/nix-me-apps"

(
  unset NIX_ME_APP_STATE_ENGINE_VERSION
  unset NIX_ME_APP_STATE_STATUS
  export NIX_ME_APP_STATE_ENGINE="$TEMP_DIR/fake engine/nix-me-apps"
  export FAKE_APP_STATE_ENGINE_LOG="$TEMP_DIR/fake-engine.log"
  export FAKE_APP_STATE_STATUS="$FIXTURES_DIR/app-state-status-v1.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api app-state >"$TEMP_DIR/app-state-live.json"
)

jq -e '
  .appState.engine == {available: true, version: "9.8.7"} and
  .appState.configuredRecipeCount == 2 and
  .appState.driftCount == 2 and
  .appState.manualResidueCount == 1 and
  (.appState.warnings | all(. != "The app-state engine version could not be discovered"))
' "$TEMP_DIR/app-state-live.json" >/dev/null
available_recipe_count="$(find "$REPO_DIR/packages/app-state/recipes" -maxdepth 1 -type f \( -name '*.yaml' -o -name '*.yml' \) | wc -l | tr -d ' ')"
[[ "$available_recipe_count" -gt 2 ]]
grep -q '^status --json --recipe .* --values ' "$TEMP_DIR/fake-engine.log"
if grep -Eq '(^| )(apply|diff|registry)( |$)' "$TEMP_DIR/fake-engine.log"; then
  echo "app-state endpoint bypassed the engine status command" >&2
  exit 1
fi

# The native app invokes /bin/bash, including macOS Bash 3.2 with nounset.
jq '.appState = {enabled: false, settingsProfiles: [], valueFiles: []}' \
  "$NIX_ME_DESIRED_MANIFEST" >"$TEMP_DIR/no-app-state-values.json"
(
  unset NIX_ME_APP_STATE_VALUES NIX_ME_APP_STATE_STATUS
  export NIX_ME_DESIRED_MANIFEST="$TEMP_DIR/no-app-state-values.json"
  export NIX_ME_APP_STATE_ENGINE="$TEMP_DIR/fake engine/nix-me-apps"
  export FAKE_APP_STATE_ENGINE_LOG="$TEMP_DIR/no-values-engine.log"
  /bin/bash "$REPO_DIR/packages/management-api/bin/nix-me-api" snapshot >"$TEMP_DIR/no-values-snapshot.json"
)
jq -e '
  .configuration.exists and
  .appStateSettings.enabled == false and
  any(.appStateSettings.applications[]; .id == "rectangle" and .configurationSources == []) and
  any(.appState.warnings[]; contains("no values files are configured"))
' "$TEMP_DIR/no-values-snapshot.json" >/dev/null

cat >"$TEMP_DIR/fake-legacy-nix-me-apps" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_APP_STATE_ENGINE_LOG"
case "${1:-} ${2:-}" in
  "--version ")
    echo "nix-me-apps 0.1.0"
    ;;
  "registry validate")
    cat "$FAKE_APP_STATE_REGISTRY"
    ;;
  "registry list" | "status --json")
    echo "unsupported command" >&2
    exit 64
    ;;
  "diff --json")
    cat "$FAKE_APP_STATE_PLAN"
    ;;
  *)
    exit 98
    ;;
esac
SH
chmod +x "$TEMP_DIR/fake-legacy-nix-me-apps"
jq '.apps = [{id: "ghostty", verified: null}]' \
  "$FIXTURES_DIR/app-state-plan-v1.json" >"$TEMP_DIR/app-state-legacy-plan.json"

(
  unset NIX_ME_APP_STATE_ENGINE_VERSION
  unset NIX_ME_APP_STATE_STATUS
  unset NIX_ME_APP_STATE_REGISTRY
  unset NIX_ME_APP_STATE_PLAN
  export NIX_ME_APP_STATE_ENGINE="$TEMP_DIR/fake-legacy-nix-me-apps"
  export NIX_ME_STATE_DIR="$TEMP_DIR/legacy-engine-state"
  export FAKE_APP_STATE_ENGINE_LOG="$TEMP_DIR/fake-legacy-engine.log"
  export FAKE_APP_STATE_REGISTRY="$FIXTURES_DIR/app-state-registry-v1.json"
  export FAKE_APP_STATE_PLAN="$TEMP_DIR/app-state-legacy-plan.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api snapshot >"$TEMP_DIR/legacy-engine-snapshot.json"
)

if ! jq -e '
  .appState.engine == {available: true, version: "0.1.0"} and
  .appState.configuredRecipeCount == 1 and
  .appState.driftCount == 2 and
  .appState.manualResidueCount == 1 and
  .appState.verification == {verifiedRecipeCount: 0, unverifiedRecipeCount: 1} and
  .appState.lastApply.status == null and
  (.appState.warnings | any(. == "The app-state status command is unavailable; using compatibility status")) and
  .appStateSettings.schemaVersion == 1 and
  any(.appStateSettings.applications[];
    .id == "rectangle" and
    .bundleId == "com.knollsoft.Rectangle" and
    .capturable == true and
    .captureKinds == ["defaults"]) and
  any(.appStateSettings.applications[];
    .id == "ghostty" and
    .capturable == true and
    .captureKinds == ["file"] and
    .exportableSettings == [{
      kind: "file",
      label: "Reviewed text settings file",
      source: "~/.config/ghostty/config",
      requiresConfirmation: true
    }]) and
  any(.appStateSettings.applications[];
    .id == "vscode" and
    .capturable == true and
    .captureKinds == ["command", "file"])
' "$TEMP_DIR/legacy-engine-snapshot.json" >/dev/null; then
  echo "legacy app-state compatibility snapshot did not match the contract:" >&2
  jq '{appState, appStateSettings, warnings}' "$TEMP_DIR/legacy-engine-snapshot.json" >&2
  exit 1
fi
grep -q '^status --json ' "$TEMP_DIR/fake-legacy-engine.log"
grep -q '^registry validate ' "$TEMP_DIR/fake-legacy-engine.log"
grep -q '^registry list ' "$TEMP_DIR/fake-legacy-engine.log"
grep -q '^diff --json ' "$TEMP_DIR/fake-legacy-engine.log"

(
  unset NIX_ME_APP_STATE_ENGINE_VERSION
  unset NIX_ME_APP_STATE_STATUS
  export NIX_ME_APP_STATE_ENGINE="$TEMP_DIR/missing-nix-me-apps"
  export NIX_ME_APP_STATE_STATE="$TEMP_DIR/missing-apps.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api app-state >"$TEMP_DIR/app-state-unavailable.json"
)

jq -e '
  .appState.engine == {available: false, version: null} and
  .appState.configuredRecipeCount == null and
  .appState.driftCount == null and
  .appState.manualResidueCount == null and
  .appState.lastApply == {status: null, time: null, message: null} and
  .appState.verification == {
    verifiedRecipeCount: null,
    unverifiedRecipeCount: null
  } and
  (.appState.warnings | any(. == "The app-state engine is unavailable")) and
  (.appState.warnings | any(. == "The persisted app-state status is unavailable"))
' "$TEMP_DIR/app-state-unavailable.json" >/dev/null

(
  export NIX_ME_APP_STATE_STATUS="$FIXTURES_DIR/app-state-malformed.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api app-state >"$TEMP_DIR/app-state-malformed.json"
)

jq -e '
  .appState.configuredRecipeCount == null and
  .appState.driftCount == null and
  .appState.manualResidueCount == null and
  .appState.lastApply == {status: null, time: null, message: null} and
  (.appState.warnings | any(. == "The app-state status fixture is malformed or unreadable"))
' "$TEMP_DIR/app-state-malformed.json" >/dev/null

for apply_status in succeeded partial declined failed; do
  jq --arg status "$apply_status" \
    '.lastApply = {status: $status, time: "2026-10-05T18:00:00Z", message: null}' \
    "$FIXTURES_DIR/app-state-status-v1.json" >"$TEMP_DIR/status-$apply_status-fixture.json"
  NIX_ME_APP_STATE_STATUS="$TEMP_DIR/status-$apply_status-fixture.json" \
    "$REPO_DIR/apps/cli/bin/nix-me" api app-state >"$TEMP_DIR/status-$apply_status.json"
  jq -e --arg status "$apply_status" '.appState.lastApply.status == $status' \
    "$TEMP_DIR/status-$apply_status.json" >/dev/null
done

(
  unset NIX_ME_APP_STATE_STATUS
  export NIX_ME_APP_STATE_REGISTRY="$FIXTURES_DIR/app-state-registry-v1.json"
  export NIX_ME_APP_STATE_PLAN="$FIXTURES_DIR/app-state-plan-v1.json"
  export NIX_ME_APP_STATE_STATE="$FIXTURES_DIR/app-state-state-v1.json"
  export NIX_ME_APP_STATE_LAST_APPLY="$FIXTURES_DIR/app-state-last-apply-v1.json"
  "$REPO_DIR/apps/cli/bin/nix-me" api app-state >"$TEMP_DIR/app-state-legacy-fixtures.json"
)
jq -e '
  .appState.configuredRecipeCount == null and
  .appState.verification == {
    verifiedRecipeCount: null,
    unverifiedRecipeCount: null
  } and
  .appState.lastApply.status == "succeeded" and
  (.appState.warnings | any(. == "Configured app-state recipes are unknown without engine status"))
' "$TEMP_DIR/app-state-legacy-fixtures.json" >/dev/null

focused_command_log="$TEMP_DIR/focused-command.log"
brew() {
  printf 'brew %s\n' "$*" >>"$FOCUSED_COMMAND_LOG"
  return 99
}
mas() {
  printf 'mas %s\n' "$*" >>"$FOCUSED_COMMAND_LOG"
  return 99
}
nix() {
  printf 'nix %s\n' "$*" >>"$FOCUSED_COMMAND_LOG"
  return 99
}
export -f brew mas nix
(
  unset NIX_ME_SKIP_UPDATES
  export FOCUSED_COMMAND_LOG="$focused_command_log"
  "$REPO_DIR/packages/management-api/bin/nix-me-api" app-state \
    >"$TEMP_DIR/app-state-focused.json"
  "$REPO_DIR/packages/management-api/bin/nix-me-api" local-ai \
    >"$TEMP_DIR/local-ai-focused.json"
)
unset -f brew mas nix
if [[ -s "$focused_command_log" ]]; then
  echo "focused API endpoints executed unrelated update commands:" >&2
  cat "$focused_command_log" >&2
  exit 1
fi
jq -e '.appState.schemaVersion == 1 and has("updates") == false' \
  "$TEMP_DIR/app-state-focused.json" >/dev/null
jq -e '.localAI.schemaVersion == 1 and has("updates") == false' \
  "$TEMP_DIR/local-ai-focused.json" >/dev/null

if "$REPO_DIR/apps/cli/bin/nix-me" api not-an-endpoint >"$TEMP_DIR/unknown.json"; then
  echo "unknown API endpoint unexpectedly succeeded" >&2
  exit 1
else
  unknown_status=$?
fi
[[ "$unknown_status" == 64 ]]
jq -e '
  .schemaVersion == 1 and
  .error.code == "unknown_endpoint" and
  (.error.message | type == "string")
' "$TEMP_DIR/unknown.json" >/dev/null

echo "nix-me API contract passed"
