# symbolic-hotkeys.nix

Declarative macOS system keyboard shortcuts ("symbolic hotkeys") for [nix-darwin](https://github.com/nix-darwin/nix-darwin) and [Home Manager](https://github.com/nix-community/home-manager), with readable names and key strings.

This configures the shortcuts listed in System Settings → Keyboard → Keyboard Shortcuts. It is not a hotkey daemon such as skhd.

```nix
symbolicHotKeys = {
  spotlight.showSpotlightSearch = false;
  windows.fill = "ctrl+opt+return";
  windows.tileLeftHalf = "ctrl+opt+left";
  screenshots.savePictureOfScreenAsAFile = true;
  missionControl.switchToDesktop1 = "ctrl+1";
};
```

instead of

```nix
system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
  "64" = { enabled = false; };
  "237" = { enabled = true; value = { parameters = [65535 36 786432]; type = "standard"; }; };
  # ...
};
```

## Installation

```nix
{
  inputs.symbolic-hotkeys.url = "github:yk4to/symbolic-hotkeys.nix";

  outputs = { nix-darwin, symbolic-hotkeys, ... }: {
    darwinConfigurations.my-mac = nix-darwin.lib.darwinSystem {
      modules = [
        symbolic-hotkeys.darwinModules.default
        { symbolicHotKeys.spotlight.showSpotlightSearch = false; }
      ];
    };
  };
}
```

With Home Manager, import `symbolic-hotkeys.homeManagerModules.default` and use `targets.darwin.symbolicHotKeys` instead.

| Output | Option |
| --- | --- |
| `darwinModules.default` | `symbolicHotKeys` (written for `system.primaryUser`) |
| `homeManagerModules.default` | `targets.darwin.symbolicHotKeys` |

## Values

Every hotkey is `null` by default, which leaves it to macOS.

| Value | Effect |
| --- | --- |
| `false` | Disable the shortcut |
| `true` | Enable it with its default keys |
| `"ctrl+opt+c"` | Assign keys |
| `[65535 123 11272192]` | Raw `[charCode keyCode modifierFlags]` parameters |

Hotkeys without a name can be set by ID: `symbolicHotKeys.byId."263" = false;`.

Some hotkeys have a hidden companion ID: Mission Control's slow-motion variant (the same keys plus Shift) and the brightness keys' "open Displays settings" variant (plus Option). These are written alongside the main hotkey, as System Settings does.

### Key strings

Modifiers and a key, joined with `+`. Case and spaces are ignored.

- Modifiers: `ctrl` (`control`), `opt` (`option`, `alt`), `shift`, `cmd` (`command`), `fn` (`globe`)
- Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `left` `right` `up` `down`, `return`, `tab`, `space`, `delete`, `forwarddelete`, `escape`, `home`, `end`, `pageup`, `pagedown`, `help`, punctuation by name or symbol (`minus` / `-`, `equal` / `=`, `leftbracket` / `[`, `rightbracket` / `]`, `semicolon` / `;`, `quote` / `'`, `comma` / `,`, `period` / `.`, `slash` / `/`, `backslash`, `grave` / `` ` ``), and `keypad0`–`keypad9` etc.

Key codes are those of the US (ANSI) layout. See [`data/keys.json`](data/keys.json) for the full list.

Strings are checked when the configuration is evaluated, and errors name the option and file:

```
error: symbolic-hotkeys: unknown key `retrun` in "ctrl+opt+retrun" for option `symbolicHotKeys.windows.fill' in /etc/nix-darwin/hotkeys.nix
```

Strings map to exactly the flags written: `ctrl+left` has no `fn` flag. System Settings itself adds the `fn` and numeric-pad flags to arrow keys when you record a shortcut, so a recorded `ctrl+opt+left` is stored as `[65535 123 11272192]`. Both forms appear in Apple's own defaults; use a raw list if you need the recorded form exactly.

## Behavior

- The whole `AppleSymbolicHotKeys` dictionary is replaced on activation, as with any `system.defaults.CustomUserPreferences` or `targets.darwin.defaults` value. Hotkeys you do not set fall back to the macOS defaults, and changes made in System Settings are lost on the next switch.
- Nothing is written until at least one hotkey is set.
- Definitions from several modules must agree. Equivalent strings such as `"ctrl+opt+c"` and `"Control + Option + C"` merge; different keys are an error. Use `lib.mkForce` to override.
- A warning is shown when two active hotkeys share keys and at least one of them is configured, including clashes with macOS defaults you left alone:

  ```
  symbolic-hotkeys: ctrl+left is assigned to windows.tileLeftHalf, missionControl.moveLeftASpace (macOS default)
  ```
- `activateSettings -u` runs after writing so that changes apply without logging out. Set `activate = false` to skip it.

## Migrating an existing setup

Print your current shortcuts as a configuration:

```sh
python3 scripts/dump.py                  # nix-darwin
python3 scripts/dump.py --home-manager   # Home Manager
```

## Available hotkeys

Names come from the English labels in System Settings, grouped as they appear there: `missionControl`, `windows`, `screenshots`, `spotlight`, `keyboard`, `inputSources`, `display`, `dock`, `accessibility`, `presenterOverlay`, `appShortcuts`. The full list with IDs and default keys is in [`data/hotkeys.json`](data/hotkeys.json), and each option's description shows its default.

## Data

[`data/hotkeys.json`](data/hotkeys.json) is generated from the shortcut tables that ship with macOS, by running [`scripts/generate.py`](scripts/generate.py) on a Mac. It records only IDs, default key codes, short English labels, and the macOS versions they were seen on; no Apple files are copied.

Once a hotkey has a name it keeps it, even if Apple renames the label. Hand-picked names go in [`data/overrides.json`](data/overrides.json). IDs that a newer macOS drops are kept, so older systems keep working.

```sh
python3 scripts/generate.py
nix flake check
```

## Related

- [jimratliff's notes on `com.apple.symbolichotkeys`](https://gist.github.com/jimratliff/227088cc936065598bedfd91c360334e)
- [nix-darwin#518](https://github.com/LnL7/nix-darwin/issues/518)
- [darwin-symbolic-hotkeys](https://github.com/not-in-stock/darwin-symbolic-hotkeys), a similar module for nix-darwin

## License

[MIT](LICENSE). macOS is a trademark of Apple Inc.; this project is not affiliated with Apple.
