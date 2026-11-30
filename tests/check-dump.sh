#!/usr/bin/env bash
# Dump a plist (or the current user's defaults) and check the module accepts the result.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)/dumped.nix
trap 'rm -rf "$(dirname "$out")"' EXIT

python3 "$root/scripts/dump.py" ${1:+--file "$1"} > "$out"
cat "$out"

nix eval --impure --json --expr "
  let
    lib = (builtins.getFlake \"path:$root\").inputs.nixpkgs.lib;
    config = import $root/tests/eval-darwin.nix { inherit lib; modules = [ $out ]; };
  in builtins.deepSeq config.system.defaults.CustomUserPreferences {
    hotkeys = builtins.length (builtins.attrNames (config.system.defaults.CustomUserPreferences.\"com.apple.symbolichotkeys\".AppleSymbolicHotKeys or {}));
    inherit (config) warnings;
  }
"
