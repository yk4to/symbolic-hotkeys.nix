{
  config,
  lib,
  ...
}: let
  shk = import ../lib {inherit lib;};
  cfg = config.symbolicHotKeys;
  hotkeys = shk.render cfg;
  user = config.system.primaryUser or null;
in {
  options.symbolicHotKeys = shk.options;

  config = lib.mkIf (hotkeys != {}) {
    warnings = shk.warnings cfg;

    # Replaces the whole AppleSymbolicHotKeys dictionary for the primary user.
    system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys = hotkeys;

    system.activationScripts.postActivation.text = lib.mkIf (cfg.activate && user != null) ''
      echo >&2 "applying symbolic hotkeys..."
      launchctl asuser "$(id -u -- ${lib.escapeShellArg user})" \
        sudo --user=${lib.escapeShellArg user} -- \
        /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u || true
    '';
  };
}
