# Returns the failing cases; an empty list means everything passed.
{lib}: let
  shk = import ../lib {inherit lib;};
  inherit (shk) data parse;

  throws = expr: !(builtins.tryEval (builtins.deepSeq expr expr)).success;

  # Stubs only the nix-darwin options the module writes to.
  evalDarwinAll = settingsList:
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
        ++ map (s: {symbolicHotKeys = s;}) settingsList;
    }).config;

  evalDarwin = settings: evalDarwinAll [settings];

  warningsOf = settings: (evalDarwin settings).warnings;

  written = settings:
    (evalDarwin settings).system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys or {};

  standard = parameters: {
    enabled = true;
    value = {
      inherit parameters;
      type = "standard";
    };
  };

  # Every default Apple ships must survive a string round trip.
  defaults = lib.listToAttrs (map (h:
    lib.nameValuePair "testDefault${toString h.id}" {
      expr = parse h.default.shortcut;
      expected = h.default.parameters;
    })
  (lib.filter (h: h.default.shortcut != null) data.hotkeys));

  cases = {
    # Values System Settings wrote on a real machine.
    testRecordedLetter = {
      expr = parse "ctrl+opt+c";
      expected = [99 8 786432];
    };
    testRecordedReturn = {
      expr = parse "ctrl+opt+return";
      expected = [65535 36 786432];
    };
    testAliasesAndSpacing = {
      expr = parse "Control + Option + Enter";
      expected = parse "ctrl+opt+return";
    };
    testGlobe = {
      expr = parse "globe+ctrl+f";
      expected = [102 3 8650752];
    };
    testSymbolAlias = {
      expr = parse "shift+cmd+/";
      expected = [47 44 1179648];
    };
    testUnknownKey = {
      expr = throws (parse "ctrl+nope");
      expected = true;
    };
    testUnknownModifier = {
      expr = throws (parse "hyper+a");
      expected = true;
    };
    testRepeatedModifier = {
      expr = throws (parse "ctrl+ctrl+a");
      expected = true;
    };
    testEmptyPart = {
      expr = throws (parse "ctrl++a");
      expected = true;
    };

    # Importing the module alone must not touch any hotkey.
    testNothingByDefault = {
      expr = (evalDarwin {}).system.defaults.CustomUserPreferences;
      expected = {};
    };
    testNoActivationByDefault = {
      expr = (evalDarwin {}).system.activationScripts.postActivation.text;
      expected = "";
    };
    testOnlyConfiguredIsWritten = {
      expr = written {windows.fill = "ctrl+opt+return";};
      expected = {"237" = standard [65535 36 786432];};
    };
    testDisableKeepsDefault = {
      expr = written {spotlight.showSpotlightSearch = false;};
      expected = {
        "64" = {
          enabled = false;
          value = {
            parameters = [32 49 1048576];
            type = "standard";
          };
        };
      };
    };
    testEnableUsesDefault = {
      expr = written {screenshots.savePictureOfScreenAsAFile = true;};
      expected = {"28" = standard [51 20 1179648];};
    };
    testSlowVariantAddsShift = {
      expr = written {missionControl.missionControl = "ctrl+opt+up";};
      expected = {
        "32" = standard [65535 126 786432];
        "34" = standard [65535 126 917504];
      };
    };
    testPrefsVariantAddsOption = {
      expr = written {display.decreaseDisplayBrightness = false;};
      expected = {
        "53" = {
          enabled = false;
          value = {
            parameters = [65535 107 0];
            type = "standard";
          };
        };
        "55" = {
          enabled = false;
          value = {
            parameters = [65535 107 524288];
            type = "standard";
          };
        };
      };
    };
    testById = {
      expr = written {byId."999" = [1 2 3];};
      expected = {"999" = standard [1 2 3];};
    };
    testByIdOverridesVariant = {
      expr =
        (written {
          missionControl.missionControl = "ctrl+up";
          byId."34" = false;
        })."34";
      expected = {enabled = false;};
    };
    testRawList = {
      expr = written {windows.tileLeftHalf = [65535 123 11272192];};
      expected = {"240" = standard [65535 123 11272192];};
    };
    testTrueWithoutDefaultFails = {
      expr = throws (written {missionControl.showNotificationCenter = true;});
      expected = true;
    };
    testNameAndIdClashFails = {
      expr = throws (written {
        windows.fill = "ctrl+f";
        byId."237" = false;
      });
      expected = true;
    };
    # Option type
    testInvalidStringFails = {
      expr = throws (written {windows.fill = "ctrl+opt+retrun";});
      expected = true;
    };
    testWrongTypeFails = {
      expr = throws (written {windows.fill = 42;});
      expected = true;
    };
    testShortRawListFails = {
      expr = throws (written {windows.fill = [1 2];});
      expected = true;
    };
    testInvalidByIdFails = {
      expr = throws (written {byId."999" = "hyper+a";});
      expected = true;
    };
    testEquivalentDefinitionsMerge = {
      expr =
        (evalDarwinAll [
          {windows.center = "ctrl+opt+c";}
          {windows.center = "Control + Option + C";}
        ]).system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys."238";
      expected = standard [99 8 786432];
    };
    testConflictingDefinitionsFail = {
      expr =
        throws
        (evalDarwinAll [
          {windows.center = "ctrl+opt+c";}
          {windows.center = "ctrl+opt+x";}
        ]).system.defaults.CustomUserPreferences;
      expected = true;
    };
    testMkForceWins = {
      expr =
        (evalDarwinAll [
          {windows.center = "ctrl+opt+c";}
          {windows.center = lib.mkForce false;}
        ]).system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys."238".enabled;
      expected = false;
    };

    # Duplicate assignments
    testWarnsOnMacOSDefault = {
      expr = warningsOf {windows.tileLeftHalf = "ctrl+left";};
      expected = ["symbolic-hotkeys: ctrl+left is assigned to windows.tileLeftHalf, missionControl.moveLeftASpace (macOS default)"];
    };
    testWarnsBetweenConfigured = {
      expr = warningsOf {
        windows.center = "ctrl+opt+c";
        byId."999" = "ctrl+opt+c";
      };
      expected = [''symbolic-hotkeys: ctrl+opt+c is assigned to windows.center, byId."999"''];
    };
    testNoWarningWhenDefaultDisabled = {
      expr = warningsOf {
        windows.tileLeftHalf = "ctrl+left";
        missionControl.moveLeftASpace = false;
      };
      expected = [];
    };
    testNumericPadFlagIgnored = {
      expr = lib.length (warningsOf {
        windows.tileLeftHalf = [65535 123 (262144 + 2097152)];
      });
      expected = 1;
    };
    testNoWarningForDistinctKeys = {
      expr = warningsOf {windows.fill = "ctrl+opt+return";};
      expected = [];
    };

    testFormat = {
      expr = map shk.format [[99 8 786432] [65535 123 8650752] [65535 123 11272192]];
      expected = ["ctrl+opt+c" "fn+ctrl+left" "[65535,123,11272192]"];
    };

    testActivationRunsAsPrimaryUser = {
      expr = lib.hasInfix "sudo --user=alice" (evalDarwin {windows.fill = "ctrl+f";}).system.activationScripts.postActivation.text;
      expected = true;
    };
  };
in
  lib.runTests (defaults // cases)
