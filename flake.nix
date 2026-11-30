{
  description = "Declarative macOS symbolic hotkeys (system keyboard shortcuts) for nix-darwin and Home Manager";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = {nixpkgs, ...}: let
    inherit (nixpkgs) lib;
    systems = ["aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux"];
    forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
  in {
    darwinModules.default = ./modules/darwin.nix;
    homeManagerModules.default = ./modules/home-manager.nix;

    lib = import ./lib {inherit lib;};

    checks = forAllSystems (pkgs: {
      tests = let
        failures = import ./tests {inherit lib;};
      in
        pkgs.runCommand "symbolic-hotkeys-tests" {} (
          if failures == []
          then "touch $out"
          else ''
            echo ${lib.escapeShellArg (builtins.toJSON failures)} >&2
            exit 1
          ''
        );
    });

    formatter = forAllSystems (pkgs: pkgs.alejandra);
  };
}
