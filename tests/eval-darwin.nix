# Evaluates modules/darwin.nix with stubs of the nix-darwin options it touches.
{
  lib,
  modules,
}:
(lib.evalModules {
  modules =
    [
      ../modules/darwin.nix
      {
        options.warnings = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
        };
        options.system = {
          primaryUser = lib.mkOption {
            type = lib.types.str;
            default = "alice";
          };
          defaults.CustomUserPreferences = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = {};
          };
          activationScripts.postActivation.text = lib.mkOption {
            type = lib.types.lines;
            default = "";
          };
        };
      }
    ]
    ++ modules;
})
.config
