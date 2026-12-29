let
  flake = builtins.getFlake ("path:" + toString ../..);
  system = flake.darwinConfigurations.nabucodonosor.extendModules {
    modules = [
      ({ lib, ... }: {
        nixMe.machineState = {
          schemaVersion = 1;
          software = {
            formula = { git = false; "test-kept-formula" = true; };
            cask = { "direct-test-cask" = false; "test-kept-cask" = true; };
          };
          files = {
            ".config/ghostty/config" = { text = "font-size = 16\n"; executable = false; };
            ".claude/CLAUDE.md" = { enable = false; };
          };
        };
        homebrew.casks = lib.mkDefault [ "direct-test-cask" ];
      })
    ];
  };
  cfg = system.config;
  manifest = cfg.nixMe.manifest;
  files = cfg.home-manager.users.batman.home.file;
  scopeState = software: { schemaVersion = 1; inherit software; };
  scoped = host: overrides: (flake.darwinConfigurations.${host}.extendModules {
    modules = [{ nixMe.machineStateOverrides = overrides; }];
  }).config;
  choices = {
    "shared:all" = scopeState { formula.shared-tool = true; };
    "type:macbook" = scopeState { formula.shared-tool = false; formula.laptop-tool = true; };
    "profile:dev" = scopeState { formula.profile-tool = true; cask.profile-app = true; };
    "machine:nabucodonosor" = scopeState { cask.profile-app = false; };
  };
  host = scoped "nabucodonosor" choices;
  peer = scoped "zion" choices;
  unrelated = scoped "gotham" choices;
  names = c: map (item: item.name) c.homebrew.brews;
  casks = c: map (item: item.name) c.homebrew.casks;
  conflicting = scoped "nabucodonosor" {
    "profile:dev" = scopeState { formula.peer-conflict = true; };
    "profile:work" = scopeState { formula.peer-conflict = false; };
  };
  appState = manifest.appState;
  sourceScopes = map (source: source.scope) appState.valueSources;
  profiles = map (source: source.profile)
    (builtins.filter (source: source.scope == "profile") appState.valueSources);
in
assert !(builtins.elem "git" manifest.software.homebrew.formulae);
assert builtins.elem "test-kept-formula" manifest.software.homebrew.formulae;
assert !(builtins.elem "direct-test-cask" manifest.software.homebrew.casks);
assert builtins.elem "test-kept-cask" manifest.software.homebrew.casks;
assert files.".config/ghostty/config".text == null;
assert files.".config/ghostty/config".executable == false;
assert !(files ? ".claude/CLAUDE.md") || !files.".claude/CLAUDE.md".enable;
assert manifest.reconciliationVersion == 1;
assert builtins.elem { scope = "user"; domain = "com.apple.dock"; key = "tilesize"; value = 32; } manifest.systemPreferences;
assert builtins.elem { scope = "system"; domain = "/Library/Preferences/com.apple.alf"; key = "globalstate"; value = 1; } manifest.systemPreferences;
assert builtins.elem { scope = "user"; domain = "com.apple.controlcenter"; key = "BatteryShowPercentage"; value = true; } manifest.systemPreferences;
assert builtins.length (builtins.filter (p: p.key == "Clicking") manifest.systemPreferences) == 2;
assert builtins.all (p: p.storeOutputs != [ ] && builtins.all
  (path: !builtins.hasContext path && builtins.match "/nix/store/.*" path != null)
  p.storeOutputs) manifest.software.nixPackageDetails;
assert manifest.reconciliationScopesVersion == 1;
assert !(builtins.elem "shared-tool" (names host));
assert builtins.elem "shared-tool" (names peer);
assert builtins.elem "laptop-tool" (names host);
assert builtins.elem "profile-tool" (names peer);
assert !(builtins.elem "profile-tool" (names unrelated));
assert !(builtins.elem "profile-app" (casks host));
assert builtins.elem "profile-app" (casks peer);
assert builtins.any (a: !a.assertion && a.message == "Saved software choices conflict between profiles. Choose an explicit machine override.") conflicting.assertions;
assert map (source: source.path) appState.valueSources == appState.valueFiles;
assert builtins.head sourceScopes == "base";
assert builtins.elem "shared" sourceScopes;
assert builtins.elemAt sourceScopes (builtins.length sourceScopes - 1) == "machine";
assert profiles == appState.settingsProfiles;
{
  passed = true;
  scopedDestinations = builtins.length host.nixMe.driftDestinations;
  filesTracked = builtins.length manifest.managedFiles;
}
