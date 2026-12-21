{
  description = "Disposable macOS drift acceptance fixture";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-25.05-darwin";
    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-25.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-25.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs@{ darwin, home-manager, ... }:
    let
      username = "admin";
      mkSystem = hostname: machineType: darwin.lib.darwinSystem {
        system = "aarch64-darwin";
        specialArgs = { inherit inputs username hostname machineType; machineName = hostname; };
        modules = [
          home-manager.darwinModules.home-manager
          ./nix/modules/darwin/machine-state.nix
          ./nix/modules/darwin/management-api.nix
          ({ lib, ... }: {
            # Supply just the declarations used by the production manifest.
            options = {
              apps.state.enable = lib.mkEnableOption "app state";
              apps.state.settingsProfiles = lib.mkOption { default = [ ]; };
              apps.state.resolvedValues = lib.mkOption { default = [ ]; };
              apps.state.resolvedValueSources = lib.mkOption { default = [ ]; };
              apps.state.recipes = lib.mkOption { default = [ ]; };
              apps.managedMasApps = lib.mkOption { default = { }; };
              projects.finalRepos = lib.mkOption { default = { }; };
            };
            config = {
              system.stateVersion = 6;
              system.primaryUser = username;
              nix.enable = false;
              networking.hostName = hostname;
              users.users.${username}.home = "/Users/${username}";
              homebrew = {
                enable = true;
                brews = [ "figlet" ];
                onActivation = { autoUpdate = false; upgrade = false; cleanup = "none"; };
              };
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "drift-test-backup";
                users.${username} = {
                  home.stateVersion = "25.05";
                  home.file = {
                    ".nix-me-drift-keep".text = "configured keep\n";
                    ".nix-me-drift-restore".text = "configured restore\n";
                  };
                };
              };
              environment.etc."nix-me/activate-system".source =
                ./packages/management-api/bin/nix-me-activate-system;
            };
          })
        ];
      };
    in {
      darwinConfigurations = {
        drift-vm = mkSystem "drift-vm" "vm";
        drift-peer = mkSystem "drift-peer" "vm";
        drift-other = mkSystem "drift-other" "macmini";
      };
    };
}
