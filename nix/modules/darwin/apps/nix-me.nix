{ config, pkgs, lib, username, hostname, inputs, ... }:

let
  # Create nix-me CLI wrapper
  nix-me-cli = pkgs.writeScriptBin "nix-me" ''
    #!${pkgs.bash}/bin/bash
    SCRIPT_DIR="${config.users.users.${username}.home}/.config/nixpkgs"

    if [ ! -f "$SCRIPT_DIR/apps/cli/bin/nix-me" ]; then
      echo "Error: nix-me not found at $SCRIPT_DIR/apps/cli/bin/nix-me"
      echo "Please ensure your nix-me configuration is properly installed"
      exit 1
    fi

    exec "$SCRIPT_DIR/apps/cli/bin/nix-me" "$@"
  '';

  cfg = config.apps.state;
  filesIn = directory:
    if builtins.pathExists directory then
      let
        entries = builtins.readDir directory;
        names = lib.sort builtins.lessThan (builtins.attrNames entries);
      in
      map (name: directory + "/${name}") (lib.filter
        (name:
          entries.${name} == "regular" &&
          (lib.hasSuffix ".json" name || lib.hasSuffix ".yaml" name || lib.hasSuffix ".yml" name))
        names)
    else
      [ ];
  sources = scope: profile: paths: map (path: { inherit path scope profile; }) paths;
  sharedValues = sources "shared" null (filesIn (cfg.settingsRoot + "/shared"));
  profileValues = lib.concatMap
    (profile: sources "profile" profile (filesIn (cfg.settingsRoot + "/profiles/${profile}")))
    (lib.sort builtins.lessThan (lib.unique cfg.settingsProfiles));
  machineValues = sources "machine" null (filesIn (cfg.settingsRoot + "/machines/${hostname}"));
  machineEnableFile = cfg.settingsRoot + "/machines/${hostname}/enabled";
  machineEnableDefault =
    if builtins.pathExists machineEnableFile then
      let
        parsed = builtins.tryEval (builtins.fromJSON (builtins.readFile machineEnableFile));
      in
      if parsed.success && builtins.isBool parsed.value then
        parsed.value
      else
        throw "${toString machineEnableFile} must contain a JSON boolean"
    else
      false;
  resolvedValueSources = sources "base" null cfg.values ++ sharedValues ++ profileValues ++ machineValues;
in
{
  options.apps.state = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = machineEnableDefault;
      description = "Whether declarative macOS application state is enabled for this host.";
    };
    recipes = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ../../../../packages/app-state/recipes ];
      description = "Recipe files or directories passed to nix-me-apps.";
    };
    values = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ../../../../packages/app-state/values/rectangle.yaml ];
      description = "Ordered application value files; later files win by deep merge.";
    };
    settingsRoot = lib.mkOption {
      type = lib.types.path;
      default = ../../../../config/app-state;
      description = "User-owned shared, profile, and machine application settings.";
    };
    settingsProfiles = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Active profile setting scopes, merged after shared settings and before machine settings.";
    };
    resolvedValues = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      readOnly = true;
      description = "Complete ordered application values list after resolving setting scopes.";
    };
    resolvedValueSources = lib.mkOption {
      type = lib.types.listOf (lib.types.submodule {
        options = {
          path = lib.mkOption { type = lib.types.path; };
          scope = lib.mkOption { type = lib.types.enum [ "base" "shared" "profile" "machine" ]; };
          profile = lib.mkOption { type = lib.types.nullOr lib.types.str; };
        };
      });
      readOnly = true;
      description = "Ordered application values with their configured scope, for provenance reporting.";
    };
  };

  options.apps.manager.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Whether to install the locally built Nix Me macOS app in /Applications.";
  };

  options.apps.manager.signingIdentity = lib.mkOption {
    type = lib.types.str;
    default = "auto";
    description = "Signing certificate fingerprint/name, auto to reuse the local pin, or - for explicitly ad-hoc signing. Private keys stay in the user's Keychain, outside Nix.";
  };
  options.apps.manager.requireStableSigning = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Fail installation when no certificate identity is available, instead of warning and using ad-hoc signing.";
  };

  config = {
    apps.state.enable = lib.mkIf machineEnableDefault (lib.mkForce true);
    apps.state.resolvedValues = map (source: source.path) resolvedValueSources;
    apps.state.resolvedValueSources = resolvedValueSources;

    # The native app is referenced by the activation script below so nix-darwin
    # does not also expose a duplicate under /Applications/Nix Apps.
    environment.systemPackages = [
      nix-me-cli
      inputs.self.packages.${pkgs.system}.nix-me-tui
      inputs.self.packages.${pkgs.system}.nix-me-apps
    ];

    system.activationScripts.postActivation.text = lib.mkAfter ''
      ${lib.optionalString config.apps.manager.enable ''
        manager_source=${lib.escapeShellArg "${inputs.self.packages.${pkgs.system}.nix-me-macos}/Applications/Nix Me.app"}
        manager_dir="/Applications"
        manager_target="$manager_dir/Nix Me.app"
        manager_stage="$manager_dir/.Nix Me.app.nix-me-new"
        manager_state_dir="/var/db/nix-me"
        manager_receipt="$manager_state_dir/manager-app"
        legacy_target=${lib.escapeShellArg "${config.users.users.${username}.home}/Applications/Nix Me.app"}

        # sudo changes the Unix identity, not the login session that owns the Keychain.
        manager_user=${lib.escapeShellArg username}
        manager_uid=$(/usr/bin/id -u "$manager_user")
        if [ "$manager_uid" = 0 ] || [ "$(/usr/bin/stat -f %u /dev/console)" != "$manager_uid" ]; then
          echo "Nix Me signing requires $manager_user to be logged in at the Mac. Sign in and retry." >&2
          exit 1
        fi

        mkdir -p "$manager_dir" "$manager_state_dir"
        rm -rf "$manager_stage"
        echo "Installing Nix Me in $manager_target..." >&2
        /usr/bin/ditto "$manager_source" "$manager_stage"
        # Resolve first so a missing pinned certificate cannot replace the installed app.
        chown -R "$manager_user":staff "$manager_stage"
        chmod -R u+w "$manager_stage"
        if ! /bin/launchctl asuser "$manager_uid" \
          /usr/bin/sudo -H -u "$manager_user" /usr/bin/env \
            PATH=/usr/bin:/bin:/usr/sbin:/sbin \
            HOME=${lib.escapeShellArg config.users.users.${username}.home} \
            USER="$manager_user" LOGNAME="$manager_user" \
            CODE_SIGN_IDENTITY=${lib.escapeShellArg config.apps.manager.signingIdentity} \
            NIX_ME_REQUIRE_STABLE_SIGNING=${if config.apps.manager.requireStableSigning then "1" else "0"} \
            NIX_ME_SIGNING_TIMESTAMP=none \
            /bin/bash ${../../../../tools/release/sign-macos-app.sh} "$manager_stage"; then
          rm -rf "$manager_stage"
          echo "Nix Me signing failed. The installed app has not been replaced. Unlock the login Keychain and retry." >&2
          exit 1
        fi
        chown -R root:wheel "$manager_stage"

        if [ -e "$manager_target" ] || [ -L "$manager_target" ]; then
          rm -rf "$manager_target"
        fi
        mv "$manager_stage" "$manager_target"
        printf '%s\n' "$manager_source" > "$manager_receipt"
        chmod 0644 "$manager_receipt"

        if [ -L "$legacy_target" ]; then
          rm "$legacy_target"
        fi

        launch_services="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if [ -x "$launch_services" ]; then
          "$launch_services" -f "$manager_target" >/dev/null 2>&1 || true
        fi
      ''}

      ${lib.optionalString (!config.apps.manager.enable) ''
        manager_target="/Applications/Nix Me.app"
        manager_receipt="/var/db/nix-me/manager-app"
        if [ -f "$manager_receipt" ]; then
          echo "Removing Nix-managed $manager_target..." >&2
          rm -rf "$manager_target"
          rm "$manager_receipt"
        fi
      ''}

      ${lib.optionalString config.apps.state.enable ''
        echo "Converging declarative application state..." >&2
        set +e
        sudo -u ${lib.escapeShellArg username} env HOME=${lib.escapeShellArg config.users.users.${username}.home} \
          ${inputs.self.packages.${pkgs.system}.nix-me-apps}/bin/nix-me-apps apply \
          ${lib.concatMapStringsSep " " (path: "--recipe ${lib.escapeShellArg (toString path)}") config.apps.state.recipes} \
          ${lib.concatMapStringsSep " " (path: "--values ${lib.escapeShellArg (toString path)}") config.apps.state.resolvedValues} \
          --yes --skip-manual --skip-missing
        apps_status=$?
        set -e
        if [ "$apps_status" -ne 0 ] && [ "$apps_status" -ne 3 ]; then
          echo "warning: app-state convergence exited $apps_status; run 'nix-me apps diff' for details" >&2
        fi
      ''}
    '';
  };
}
