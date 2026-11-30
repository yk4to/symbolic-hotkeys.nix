#!/usr/bin/env python3
"""Print the current symbolic hotkeys as a symbolic-hotkeys.nix configuration.

Reads `defaults export com.apple.symbolichotkeys`, or a plist given with --file.
"""

import argparse
import json
import plistlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VARIANT_BITS = {"slow": "shift", "prefs": "opt"}


def load_current(path):
    if path:
        raw = path.read_bytes()
    else:
        raw = subprocess.run(
            ["defaults", "export", "com.apple.symbolichotkeys", "-"], capture_output=True, check=True
        ).stdout
    return plistlib.loads(raw).get("AppleSymbolicHotKeys", {})


def params_of(entry):
    value = entry.get("value") or {}
    params = value.get("parameters")
    if not params:
        return None
    try:
        return [int(p) for p in params]
    except (TypeError, ValueError):
        return list(params)


def is_valid(params):
    return len(params) == 3 and all(isinstance(p, int) for p in params)


def nix_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("${", "\\${") + '"'


class Formatter:
    def __init__(self, keys):
        self.modifiers = keys["modifiers"]
        self.order = keys["modifierOrder"]
        self.by_code = {v["code"]: (name, v["char"]) for name, v in keys["keys"].items()}

    def __call__(self, params):
        """Return (nix value, comment)."""
        char, code, modifier = params
        if code not in self.by_code:
            return f"[{char} {code} {modifier}]", "unknown key code"
        name, expected_char = self.by_code[code]
        parts, rest = [], modifier
        for mod in self.order:
            if rest & self.modifiers[mod]:
                parts.append(mod)
                rest &= ~self.modifiers[mod]
        shortcut = "+".join(parts + [name])
        if rest:
            # System Settings adds e.g. the numeric-pad flag (0x200000) to arrow keys.
            return f"[{char} {code} {modifier}]", f"{shortcut} plus flags {rest:#x}"
        if char != expected_char:
            return f"[{char} {code} {modifier}]", f"{shortcut} with char code {char}"
        return nix_string(shortcut), None


def value_for(entry, default, fmt):
    enabled = bool(entry.get("enabled", True))
    params = params_of(entry)
    if not enabled:
        return "false", None
    if params is None and default is None:
        return None, "enabled without keys"
    if params is None or (default and params == default):
        return "true", None
    if not is_valid(params):
        # The module only accepts three integers, so leave it for the user to decide.
        return None, f"unsupported parameters {params}"
    return fmt(params)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", type=Path, help="read this plist instead of the user's defaults")
    parser.add_argument("--home-manager", action="store_true", help="use the Home Manager option path")
    args = parser.parse_args()

    keys = json.loads((ROOT / "data/keys.json").read_text())
    data = json.loads((ROOT / "data/hotkeys.json").read_text())
    fmt = Formatter(keys)
    current = load_current(args.file)

    by_id = {h["id"]: h for h in data["hotkeys"]}
    variant_of = {vid: (h, kind) for h in data["hotkeys"] for kind, vid in h["variants"].items()}

    lines = []
    for raw_id in sorted((k for k in current if k.isdigit()), key=int):
        hid, entry = int(raw_id), current[raw_id]
        if not isinstance(entry, dict):
            lines.append(f'    # byId."{hid}": skipped, not a dictionary')
            continue
        if hid in variant_of:
            main, kind = variant_of[hid]
            main_entry = current.get(str(main["id"]))
            # Skip variants the module derives from their main shortcut.
            if main_entry is not None:
                main_params = params_of(main_entry) or main["default"]["parameters"]
                expected_params = None
                if main_params and is_valid(main_params):
                    bit = keys["modifiers"][VARIANT_BITS[kind]]
                    expected_params = main_params[:2] + [main_params[2] | bit]
                same_state = bool(entry.get("enabled", True)) == bool(main_entry.get("enabled", True))
                if same_state and params_of(entry) in (None, expected_params):
                    continue
        known = by_id.get(hid)
        value, comment = value_for(entry, known["default"]["parameters"] if known else None, fmt)
        target = f'{known["category"]}.{known["name"]}' if known else f'byId."{hid}"'
        if known:
            label = known["label"]
        elif hid in variant_of:
            main, kind = variant_of[hid]
            label = f'{kind} variant of {main["category"]}.{main["name"]}'
        else:
            label = "unknown ID"
        note = f"{label}; {comment}" if comment else label
        if value is None:
            lines.append(f"    # {target}: skipped; {note}")
        else:
            lines.append(f"    {target} = {value}; # {note}")

    attr = "targets.darwin.symbolicHotKeys" if args.home_manager else "symbolicHotKeys"
    print("{\n  " + attr + " = {")
    print("\n".join(lines))
    print("  };\n}")
    for key in sorted(k for k in current if not k.isdigit()):
        print(f"# skipped non-numeric key {key!r}", file=sys.stderr)
    if not current:
        print("# no hotkeys are set; macOS uses its defaults", file=sys.stderr)


if __name__ == "__main__":
    main()
