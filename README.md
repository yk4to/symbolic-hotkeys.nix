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

> [!WARNING]
> Once any hotkey is set, the whole `AppleSymbolicHotKeys` dictionary is replaced on every activation. Shortcuts you changed in System Settings and did not put in your configuration go back to the macOS defaults, including on the first switch. Run [`scripts/dump.py`](#migrating-an-existing-setup) first to carry your current shortcuts over.

## Installation

### nix-darwin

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

The hotkeys are written for `system.primaryUser`.

### Home Manager

As a nix-darwin module:

```nix
{
  inputs.symbolic-hotkeys.url = "github:yk4to/symbolic-hotkeys.nix";

  outputs = { nix-darwin, home-manager, symbolic-hotkeys, ... }: {
    darwinConfigurations.my-mac = nix-darwin.lib.darwinSystem {
      modules = [
        home-manager.darwinModules.home-manager
        {
          home-manager.sharedModules = [ symbolic-hotkeys.homeManagerModules.default ];
          home-manager.users.alice = {
            targets.darwin.symbolicHotKeys.spotlight.showSpotlightSearch = false;
          };
        }
      ];
    };
  };
}
```

Standalone:

```nix
{
  inputs.symbolic-hotkeys.url = "github:yk4to/symbolic-hotkeys.nix";

  outputs = { nixpkgs, home-manager, symbolic-hotkeys, ... }: {
    homeConfigurations.alice = home-manager.lib.homeManagerConfiguration {
      pkgs = nixpkgs.legacyPackages.aarch64-darwin;
      modules = [
        symbolic-hotkeys.homeManagerModules.default
        {
          home.username = "alice";
          home.homeDirectory = "/Users/alice";
          home.stateVersion = "25.05";
          targets.darwin.symbolicHotKeys.spotlight.showSpotlightSearch = false;
        }
      ];
    };
  };
}
```

Use either the nix-darwin module or the Home Manager module for a user, not both: each replaces the whole dictionary, so the one that runs last wins.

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
- Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `left` `right` `up` `down`, `return`, `tab`, `space`, `delete`, `forwarddelete`, `escape`, `home`, `end`, `pageup`, `pagedown`, `help`, punctuation by name or symbol (`minus` / `-`, `equal` / `=`, `leftbracket` / `[`, `rightbracket` / `]`, `semicolon` / `;`, `quote` / `'`, `comma` / `,`, `period` / `.`, `slash` / `/`, `backslash`, `grave` / `` ` ``), `keypad0`–`keypad9` etc., and the layout-specific keys below.

See [`data/keys.json`](data/keys.json) for the full list.

Strings are checked when the configuration is evaluated, and errors name the option and file:

```
error: symbolic-hotkeys: unknown key `retrun` in "ctrl+opt+retrun" for option `symbolicHotKeys.windows.fill' in /etc/nix-darwin/hotkeys.nix
```

Strings map to exactly the flags written: `ctrl+left` has no `fn` flag. System Settings itself adds the `fn` and numeric-pad flags to arrow keys when you record a shortcut, so a recorded `ctrl+opt+left` is stored as `[65535 123 11272192]`. Both forms appear in Apple's own defaults; use a raw list if you need the recorded form exactly.

### Keyboard layouts

Key names stand for physical keys, named after what they print on a US (ANSI) keyboard. macOS stores the key's position, not the character it types, so the same name presses the same physical key whatever input source is active.

- Letters, digits, arrows and function keys sit in the same place on ANSI, ISO and JIS keyboards, so they work as expected with a QWERTY layout.
- With other layouts, names follow the US position: on AZERTY, `cmd+a` is the key labelled Q.
- Punctuation names follow the US keyboard too: on a JIS keyboard, `leftbracket` is the key labelled `@`.
- Keys that exist only on some keyboards: `section` (`§`, ISO), `jisyen`, `jisunderscore`, `jiskeypadcomma`, `jiseisu`, `jiskana` (JIS).

The character code written for a key is the one US English produces. System Settings may record a different one under other input sources; macOS appears to match shortcuts by key code, but this has not been verified.

## Behavior

- Hotkeys you do not set fall back to the macOS defaults. Changes made in System Settings are lost on the next switch (see the warning above).
- Nothing is written until at least one hotkey is set.
- Definitions from several modules must agree. Equivalent strings such as `"ctrl+opt+c"` and `"Control + Option + C"` merge; different keys are an error. Use `lib.mkForce` to override.
- A warning is shown when two active hotkeys share keys and at least one of them is configured, including clashes with macOS defaults you left alone:

  ```
  symbolic-hotkeys: ctrl+left is assigned to windows.tileLeftHalf, missionControl.moveLeftASpace (macOS default)
  ```
- `activateSettings -u` runs after writing so that changes apply without logging out. Set `activate = false` to skip it.

### Alongside `CustomUserPreferences`

Entries you still write directly to `system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys` are merged with this module's, so you can migrate one hotkey at a time. Setting the same ID in both places is an evaluation error. Direct entries are not checked for duplicate keys.

## Compatibility

[`data/hotkeys.json`](data/hotkeys.json) was generated on macOS 27.2.1, and that is the only version it has been checked against. Its `firstSeen` field is the first version the generator saw an ID on, not the version Apple added it in.

The window tiling hotkeys (`windows.*`) exist since macOS 15. Whether older versions ignore IDs they do not know has not been tested.

## Migrating an existing setup

Print your current shortcuts as a configuration:

```sh
python3 scripts/dump.py                  # nix-darwin
python3 scripts/dump.py --home-manager   # Home Manager
```

Entries this module cannot express are left as comments.

## Available hotkeys

Names come from the English labels in System Settings, grouped as they appear there: `missionControl`, `windows`, `screenshots`, `spotlight`, `keyboard`, `inputSources`, `display`, `dock`, `accessibility`, `presenterOverlay`, `appShortcuts`. The full list with IDs and default keys is in [`data/hotkeys.json`](data/hotkeys.json), and each option's description shows its default.

## Data

[`data/hotkeys.json`](data/hotkeys.json) is generated from the shortcut tables that ship with macOS, by running [`scripts/generate.py`](scripts/generate.py) on a Mac. It records only IDs, default key codes, short English labels, and the macOS versions they were seen on; no Apple files are copied.

Once a hotkey has a name it keeps it, even if Apple renames the label. Hand-picked names go in [`data/overrides.json`](data/overrides.json). IDs that a newer macOS drops are kept, so older systems keep working.

```sh
python3 scripts/generate.py
nix flake check
```

## License

[MIT](LICENSE). macOS is a trademark of Apple Inc.; this project is not affiliated with Apple.
