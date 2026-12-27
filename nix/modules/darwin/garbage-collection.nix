{ config, lib, ... }:

{
  options.nixMe.garbageCollection.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Collect unreachable Nix store paths daily without deleting profile generations.";
  };

  # The installer manages Nix, so nix-darwin's nix.gc is disabled with nix.enable.
  config.launchd.daemons.nix-me-gc = lib.mkIf config.nixMe.garbageCollection.enable {
    serviceConfig = {
      Label = "org.nix-me.gc";
      ProgramArguments = [ "/nix/var/nix/profiles/default/bin/nix-store" "--gc" ];
      StartCalendarInterval = [{ Hour = 3; Minute = 15; }];
      ProcessType = "Background";
      LowPriorityIO = true;
    };
  };
}
