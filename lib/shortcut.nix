# Convert between "ctrl+opt+c" and [charCode keyCode modifierFlags].
{
  lib,
  keyTable,
}: let
  inherit (keyTable) modifiers modifierAliases modifierOrder keys keyAliases;

  nameOfCode = lib.listToAttrs (lib.mapAttrsToList (name: k: lib.nameValuePair (toString k.code) name) keys);

  # Never throws, so the option type can report errors with their location.
  explain = str: let
    parts = lib.splitString "+" (lib.toLower (lib.replaceStrings [" "] [""] str));
    rawKey = lib.last parts;
    keyName = keyAliases.${rawKey} or rawKey;
    modNames = map (m: modifierAliases.${m} or m) (lib.init parts);
    unknown = lib.filter (m: !(modifiers ? ${m})) modNames;
    error =
      if lib.any (p: p == "") parts
      then "empty part"
      else if unknown != []
      then "unknown modifier `${lib.head unknown}`"
      else if lib.length (lib.unique modNames) != lib.length modNames
      then "repeated modifier"
      else if !(keys ? ${keyName})
      then "unknown key `${rawKey}`"
      else null;
  in {
    inherit error;
    value =
      if error != null
      then null
      else [
        keys.${keyName}.char
        keys.${keyName}.code
        (lib.foldl' (acc: m: acc + modifiers.${m}) 0 modNames)
      ];
  };

  parse = str: let
    r = explain str;
  in
    if r.error != null
    then throw "symbolic-hotkeys: ${r.error} in shortcut \"${str}\""
    else r.value;

  # Falls back to the raw list when flags or the key code have no name.
  format = params: let
    code = toString (lib.elemAt params 1);
    flags = lib.elemAt params 2;
    mods = lib.filter (m: lib.bitAnd flags modifiers.${m} != 0) modifierOrder;
    rest = lib.foldl' (acc: m: acc - modifiers.${m}) flags mods;
  in
    if nameOfCode ? ${code} && rest == 0
    then lib.concatStringsSep "+" (mods ++ [nameOfCode.${code}])
    else builtins.toJSON params;
in {
  inherit explain parse format;
}
