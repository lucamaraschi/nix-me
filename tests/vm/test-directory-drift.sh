#!/bin/bash
set -euo pipefail
[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_DIRECTORY_VM:-}" == directory-vm ]] || exit 64
export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:$PATH"
export NIX_ME_CONFIG_DIR="$HOME/directory-fixture" NIX_ME_HOSTNAME=directory-vm
export NIX_ME_APPLIED_MANIFEST="$HOME/directory-applied.json"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1
export NIX_CONFIG="experimental-features = nix-command flakes"
backend="$HOME/Applications/Nix Me.app/Contents/Resources/management-api"
mkdir "$NIX_ME_CONFIG_DIR" "$HOME/.drift-recursive"
cd "$NIX_ME_CONFIG_DIR"
cat >flake.nix <<'NIX'
{
  outputs = { self }: let
    source = builtins.derivation {
      name = "directory-fixture";
      system = "aarch64-darwin";
      builder = "/bin/sh";
      args = [ "-c" ''
        /bin/mkdir -p "$out/nested"
        echo "theme = blue" > "$out/nested/theme.conf"
        echo "size = 10" > "$out/size.conf"
      '' ];
    };
    directory = target: recursive: {
      inherit target recursive;
      name = target;
      source = toString source;
    };
  in {
    packages.aarch64-darwin.default = source;
    darwinConfigurations.directory-vm.config.nixMe.manifest = {
      schemaVersion = 1;
      host = { hostname = "directory-vm"; machineName = "Disposable Directory Mac"; username = "admin"; machineType = null; };
      software = { nixPackages = []; nixPackageDetails = []; homebrew = { formulae = []; casks = []; masApps = {}; }; };
      projects = [];
      managedFiles = [ (directory ".drift-linked" false) (directory ".drift-recursive" true) ];
      reconciliationVersion = 1;
    };
  };
}
NIX
source="$(nix build --no-link --print-out-paths .#default)"
nix eval --json .#darwinConfigurations.directory-vm.config.nixMe.manifest >"$NIX_ME_APPLIED_MANIFEST"
ln -s "$source" "$HOME/.drift-linked"
mkdir "$HOME/.drift-recursive/nested"
ln -s "$source/nested/theme.conf" "$HOME/.drift-recursive/nested/theme.conf"
ln -s "$source/size.conf" "$HOME/.drift-recursive/size.conf"
api="$backend/nix-me-drift"
"$api" scan | jq -e '(.directories | length == 2) and all(.directories[]; .files == [] and .unchecked == 0)' >/dev/null
unlink "$HOME/.drift-linked"
mkdir -p "$HOME/.drift-linked/nested"
echo 'theme = green' >"$HOME/.drift-linked/nested/theme.conf"
unlink "$HOME/.drift-recursive/size.conf"
echo 'size = 20' >"$HOME/.drift-recursive/size.conf"
echo 'local' >"$HOME/.drift-recursive/local.conf"
echo 'private' >"$HOME/.drift-recursive/.env"
before="$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST" "$HOME/.drift-linked/nested/theme.conf" "$HOME/.drift-recursive/size.conf")"
plan="$("$api" scan)"
jq -e '
  (.items | all(.kind != "file")) and
  (.directories[0].files | map(.change) == ["modified","missing"]) and
  (.directories[1] | .recursive and .localOnly == ["local.conf"] and .unchecked == 1 and .files[0].change == "modified")
' <<<"$plan" >/dev/null
for path in nested/theme.conf size.conf; do
  jq -c --arg path "$path" '{token, id: (.directories[].files[] | select(.path == $path and .change == "modified") | .id)}' <<<"$plan" |
    "$api" directory-diff | jq -e '.difference | contains("-") and contains("+")'
done
[[ "$before" == "$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST" "$HOME/.drift-linked/nested/theme.conf" "$HOME/.drift-recursive/size.conf")" ]]
[[ -L "$HOME/.drift-recursive/nested/theme.conf" && ! -e "$HOME/.drift-linked/size.conf" ]]
printf '%s\n' 'PASS: linked and recursive directory scans and read-only diffs.'
