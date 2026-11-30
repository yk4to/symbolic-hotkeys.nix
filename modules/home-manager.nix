{
  config,
  lib,
  pkgs,
  ...
}: let
  shk = import ../lib {inherit lib;};
  cfg = config.targets.darwin.symbolicHotKeys;
  hotkeys = shk.render cfg;
in {
  options.targets.darwin.symbolicHotKeys = shk.options;

  config = lib.mkIf (hotkeys != {}) {
    assertions = [
      (lib.hm.assertions.assertPlatform "targets.darwin.symbolicHotKeys" pkgs lib.platforms.darwin)
    ];
    warnings = shk.warnings cfg;

    # Replaces the whole AppleSymbolicHotKeys dictionary.
    targets.darwin.defaults."com.apple.symbolichotkeys".AppleSymbolicHotKeys = hotkeys;

    home.activation.activateSymbolicHotKeys = lib.mkIf cfg.activate (
      lib.hm.dag.entryAfter ["setDarwinDefaults"] ''
        run /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u || true
      ''
    );
  };
}
