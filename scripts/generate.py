#!/usr/bin/env python3
"""Regenerate data/hotkeys.json from the shortcut tables shipped with macOS.

Only facts are written out: IDs, default key codes, and identifiers derived
from the English labels. Apple's files themselves are never copied.

Names of IDs already in hotkeys.json are kept, so a label Apple renames
does not break existing configurations.
"""

import argparse
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = Path("/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex/Contents/Resources")
PREFIX = "DO_NOT_LOCALIZE: "
# Apple spells the key this way in its own tables.
ID_KEYS = {"sybmolichotkey": None, "slow_sybmolichotkey": "slow", "prefs_sybmolichotkey": "prefs"}
UNASSIGNED = 65535


def load_json(path, default):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return default


def camel(text):
    words = re.findall(r"[A-Za-z0-9]+", text)
    if not words:
        raise ValueError(f"cannot derive an identifier from {text!r}")
    return words[0][:1].lower() + words[0][1:] + "".join(w[:1].upper() + w[1:] for w in words[1:])


class Keys:
    def __init__(self, table):
        self.modifiers = table["modifiers"]
        self.order = table["modifierOrder"]
        self.by_code = {v["code"]: (name, v["char"]) for name, v in table["keys"].items()}
        self.by_char = {v["char"]: v["code"] for v in table["keys"].values() if v["char"] != UNASSIGNED}

    def format(self, code, modifier):
        """Render parameters as a shortcut string, or None if they don't round-trip."""
        if code not in self.by_code:
            return None
        rest = modifier
        parts = []
        for name in self.order:
            bit = self.modifiers[name]
            if rest & bit:
                parts.append(name)
                rest &= ~bit
        if rest:
            return None
        return "+".join(parts + [self.by_code[code][0]])


def macos_version():
    try:
        out = subprocess.run(["sw_vers", "-productVersion"], capture_output=True, text=True, check=True)
        return out.stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


def walk(node, inherited_enabled, emit):
    for element in node.get("elements", []):
        enabled = element.get("enabled", inherited_enabled)
        if "elements" in element:
            walk(element, enabled, emit)
        elif any(k in element for k in ID_KEYS):
            emit(element, enabled)


def collect(resources, labels):
    """Yield (category label, element label, element, default enabled) for every hotkey."""
    groups = plistlib.loads((resources / "en.lproj/DefaultShortcutsTable.xml").read_bytes())
    out = []
    label = lambda raw: labels.get(raw.removeprefix(PREFIX), raw.removeprefix(PREFIX))
    mission_control = None
    for group in groups:
        category = label(group["name"])
        if group.get("identifier") == "expose":
            mission_control = category
        walk(group, group.get("enabled", True), lambda e, en, c=category: out.append((c, label(e["name"]), e, en)))
    # Spaces live in their own table but show up under Mission Control in System Settings.
    spaces = plistlib.loads((resources / "DefaultSpacesShortcuts.xml").read_bytes())
    for element in spaces:
        out.append((mission_control or "Mission Control", label(element["name"]), element, element.get("enabled", True)))
    return out


def default_of(element, keys):
    code = element.get("key")
    char = element.get("charKey")
    if code is None and char is not None:
        code = keys.by_char.get(char)
    modifier = element.get("modifier", 0)
    if code is None or code == UNASSIGNED:
        return {"shortcut": None, "parameters": None}
    if char is None:
        char = keys.by_code.get(code, (None, UNASSIGNED))[1]
    return {"shortcut": keys.format(code, modifier), "parameters": [char, code, modifier]}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--resources", type=Path, default=RESOURCES)
    parser.add_argument("--out", type=Path, default=ROOT / "data/hotkeys.json")
    parser.add_argument("--previous", type=Path, default=ROOT / "data/hotkeys.json",
                        help="data whose names are kept")
    args = parser.parse_args()

    keys = Keys(json.loads((ROOT / "data/keys.json").read_text()))
    overrides = load_json(ROOT / "data/overrides.json", {})
    previous = load_json(args.previous, {"hotkeys": []})
    pinned = {h["id"]: h for h in previous["hotkeys"]}
    loctable = plistlib.loads((args.resources / "DefaultShortcutsTable.loctable").read_bytes())
    version = macos_version()

    category_names = overrides.get("categories", {})
    name_overrides = {int(k): v for k, v in overrides.get("names", {}).items()}

    hotkeys = {}
    categories = {}
    for category_label, item_label, element, enabled in collect(args.resources, loctable.get("en", {})):
        main_id = element.get("sybmolichotkey")
        if main_id is None:
            continue
        old = pinned.get(main_id)
        category = old["category"] if old else category_names.get(category_label, camel(category_label))
        name = name_overrides.get(main_id) or (old["name"] if old else camel(item_label))
        categories.setdefault(category, {"label": category_label})
        hotkeys[main_id] = {
            "id": main_id,
            "category": category,
            "name": name,
            "label": item_label,
            "default": {**default_of(element, keys), "enabled": enabled},
            "variants": {v: element[k] for k, v in ID_KEYS.items() if v and k in element},
            "firstSeen": old["firstSeen"] if old else version,
            "lastSeen": version,
        }

    # Keep IDs this macOS no longer lists, so configurations for older systems still evaluate.
    for hid, old in pinned.items():
        if hid not in hotkeys:
            hotkeys[hid] = old
            categories.setdefault(old["category"], previous.get("categories", {}).get(old["category"], {"label": old["category"]}))

    seen = {}
    for h in hotkeys.values():
        path = f"{h['category']}.{h['name']}"
        if path in seen:
            sys.exit(f"name collision: {path} is used by IDs {seen[path]} and {h['id']}; add an override in data/overrides.json")
        seen[path] = h["id"]

    data = {
        "generatedFrom": {"macos": version},
        "categories": dict(sorted(categories.items())),
        "hotkeys": sorted(hotkeys.values(), key=lambda h: h["id"]),
    }
    args.out.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    missing = [h["id"] for h in hotkeys.values() if h["default"]["parameters"] and not h["default"]["shortcut"]]
    print(f"{len(hotkeys)} hotkeys in {len(categories)} categories (macOS {version})")
    if missing:
        print(f"defaults that could not be rendered as a string: {missing}", file=sys.stderr)


if __name__ == "__main__":
    main()
