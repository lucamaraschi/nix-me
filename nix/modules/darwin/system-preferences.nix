{ lib, defaults }:

let
  # Match nix-darwin's defaults-write.nix, including separate device domains.
  user = {
    ".GlobalPreferences" = [ ".GlobalPreferences" ];
    NSGlobalDomain = [ "-g" ];
    LaunchServices = [ "com.apple.LaunchServices" ];
    menuExtraClock = [ "com.apple.menuextra.clock" ];
    dock = [ "com.apple.dock" ];
    finder = [ "com.apple.finder" ];
    hitoolbox = [ "com.apple.HIToolbox" ];
    iCal = [ "com.apple.iCal" ];
    magicmouse = [ "com.apple.AppleMultitouchMouse" "com.apple.driver.AppleMultitouchMouse.mouse" ];
    screencapture = [ "com.apple.screencapture" ];
    screensaver = [ "com.apple.screensaver" ];
    spaces = [ "com.apple.spaces" ];
    trackpad = [ "com.apple.AppleMultitouchTrackpad" "com.apple.driver.AppleBluetoothMultitouch.trackpad" ];
    universalaccess = [ "com.apple.universalaccess" ];
    ActivityMonitor = [ "com.apple.ActivityMonitor" ];
    WindowManager = [ "com.apple.WindowManager" ];
  };
  system = {
    alf = [ "/Library/Preferences/com.apple.alf" ];
    loginwindow = [ "/Library/Preferences/com.apple.loginwindow" ];
    SoftwareUpdate = [ "/Library/Preferences/com.apple.SoftwareUpdate" ];
  };
  entries = scope: domain: values: lib.mapAttrsToList (key: value: {
    inherit scope domain key value;
  }) (lib.filterAttrs (_: v: builtins.isBool v || builtins.isInt v || builtins.isFloat v || builtins.isString v) values);
  collect = scope: domains: lib.concatLists (lib.mapAttrsToList (option: targets:
    let
      values = defaults.${option} or { };
      filtered = if option == "dock" then removeAttrs values [ "expose-group-by-app" ] else values;
    in lib.concatMap (domain: entries scope domain filtered) targets) domains);
  custom = lib.concatLists (lib.mapAttrsToList (domain: values: entries "user" domain values)
    (lib.filterAttrs (domain: _: builtins.elem domain [
      "com.apple.controlcenter" "com.apple.AdLib" "com.apple.WindowManager" "com.apple.SystemProfiler"
    ]) defaults.CustomUserPreferences));
in
collect "user" user ++ collect "system" system ++ custom
