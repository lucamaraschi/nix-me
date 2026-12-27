#!/bin/bash
set -euo pipefail
[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_VERSION_VM:-}" == version-vm && ! -e /run/current-system &&
   ! -L /run/current-system && -L /run ]] || exit 64
export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:$PATH"
export NIX_ME_CONFIG_DIR="$HOME/version-fixture" NIX_ME_HOSTNAME=version-vm
export NIX_ME_APPLIED_MANIFEST="$HOME/version-applied.json"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1
export NIX_CONFIG="experimental-features = nix-command flakes"
backend="$HOME/Applications/Nix Me.app/Contents/Resources/management-api"
mkdir "$NIX_ME_CONFIG_DIR"
cd "$NIX_ME_CONFIG_DIR"
cat >flake.nix <<'NIX'
{
  outputs = { self }: let
    build = name: command: builtins.derivation {
      inherit name;
      system = "aarch64-darwin";
      builder = "/bin/sh";
      args = [ "-c" command ];
    };
    package = name: version: let
      fullName = name + "-" + version;
      path = build fullName "echo fixture > $out";
    in {
      inherit name version fullName;
      storeOutputs = [ (builtins.unsafeDiscardStringContext (toString path)) ];
    };
    manifest = version: let
      details = [ (package "demo" version) (package "stable" "1.0") (package "missing" "1.0") ];
    in {
      schemaVersion = 1;
      host = { hostname = "version-vm"; machineName = "Disposable Version Mac"; username = "admin"; machineType = null; };
      software = {
        nixPackages = map (p: p.fullName) details;
        nixPackageDetails = details;
        homebrew = { formulae = [ "gh" ]; casks = []; masApps = {}; };
      };
      projects = [];
      managedFiles = [];
      reconciliationVersion = 1;
    };
    installed = build "system-path" ''
      /bin/mkdir -p "$out/bin"
      /bin/ln -s ${build "demo-1.0" "echo fixture > $out"} "$out/bin/demo"
      /bin/ln -s ${build "stable-1.0" "echo fixture > $out"} "$out/bin/stable"
    '';
  in {
    darwinConfigurations.version-vm.config.nixMe.manifest = manifest "2.0";
    applied = manifest "1.0";
    packages.aarch64-darwin.default = build "fixture-system" ''
      /bin/mkdir "$out"
      /bin/ln -s ${installed} "$out/sw"
    '';
  };
}
NIX
nix eval --json .#applied >"$NIX_ME_APPLIED_MANIFEST"
system="$(nix build --no-link --print-out-paths .#default)"
sudo -n ln -s "$system" /run/current-system
before="$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")"
before_refs="$(nix-store --query --references /run/current-system/sw)"
"$backend/nix-me-drift" scan | jq -e '
  .coverage.homebrew and
  (.items | all(.name != "gh" and .kind != "nix")) and
  .nixVersions == [
    {name:"demo",expected:["2.0"],installed:["1.0"],status:"pending"},
    {name:"missing",expected:["1.0"],installed:[],status:"different"},
    {name:"stable",expected:["1.0"],installed:["1.0"],status:"matching"}
  ]'
[[ "$(readlink /run/current-system)" == "$system" && "$before" == "$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")" &&
   "$before_refs" == "$(nix-store --query --references /run/current-system/sw)" ]]
printf '%s\n' 'PASS: read-only version scan of a real Nix store profile.'
