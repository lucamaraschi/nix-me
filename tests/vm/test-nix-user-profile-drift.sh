#!/bin/bash
set -euo pipefail
[[ "$(sysctl -n hw.model)" == VirtualMac* && "$(id -un)" == admin &&
   "${NIX_ME_DISPOSABLE_PROFILE_VM:-}" == profile-vm && ! -e /run/current-system &&
   ! -L /run/current-system && -L /run && ! -e "$HOME/.nix-profile" ]] || exit 64
export PATH="/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:$PATH"
export NIX_ME_CONFIG_DIR="$HOME/profile-fixture" NIX_ME_HOSTNAME=profile-vm
export NIX_ME_APPLIED_MANIFEST="$HOME/profile-applied.json"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1
export NIX_CONFIG="experimental-features = nix-command flakes"
api="$HOME/Applications/Nix Me.app/Contents/Resources/management-api/nix-me-drift"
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
    tool = name: version: build (name + "-" + version) ''
      /bin/mkdir -p "$out/bin"
      echo fixture > "$out/bin/${name}"
    '';
    demo = tool "demo" "2.0";
    stable = tool "stable" "1.0";
    pin = name: version: path: {
      inherit name version;
      fullName = name + "-" + version;
      storeOutputs = [ (builtins.unsafeDiscardStringContext (toString path)) ];
    };
    details = [ (pin "demo" "2.0" demo) (pin "stable" "1.0" stable) ];
    installed = build "system-path" ''
      /bin/mkdir -p "$out/bin"
      /bin/ln -s ${demo}/bin/demo "$out/bin/demo"
      /bin/ln -s ${stable}/bin/stable "$out/bin/stable"
    '';
  in {
    darwinConfigurations.profile-vm.config.nixMe.manifest = {
      schemaVersion = 1;
      host = { hostname = "profile-vm"; machineName = "Disposable Profile Mac"; username = "admin"; machineType = null; };
      software = {
        nixPackages = map (p: p.fullName) details;
        nixPackageDetails = details;
        homebrew = { formulae = []; casks = []; masApps = {}; };
      };
      projects = [];
      managedFiles = [];
      reconciliationVersion = 1;
    };
    packages.aarch64-darwin = {
      old = tool "demo" "1.0";
      inherit stable;
      local = tool "my-tool" "9.0";
      default = build "fixture-system" ''
        /bin/mkdir "$out"
        /bin/ln -s ${installed} "$out/sw"
      '';
    };
  };
}
NIX
nix eval --json .#darwinConfigurations.profile-vm.config.nixMe.manifest >"$NIX_ME_APPLIED_MANIFEST"
system="$(nix build --no-link --print-out-paths .#default)"
sudo -n ln -s "$system" /run/current-system
nix profile install .#old .#stable .#local
before="$(nix profile list --json)"
files="$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")"
"$api" scan | jq -e '
  (.items | all(.kind != "nix")) and
  (.nixVersions | length == 2 and all(.[]; .status == "matching")) and
  .nixUserPackages == [
    {name:"demo",installed:"1.0",expected:"2.0",status:"different"},
    {name:"my-tool",installed:"9.0",expected:null,status:"unpinned"},
    {name:"stable",installed:"1.0",expected:"1.0",status:"matching"}
  ]'
[[ "$(readlink /run/current-system)" == "$system" && "$before" == "$(nix profile list --json)" &&
   "$files" == "$(shasum flake.nix "$NIX_ME_APPLIED_MANIFEST")" ]]
printf '%s\n' 'PASS: separate read-only Nix user and system profiles.'
