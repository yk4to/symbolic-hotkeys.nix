{lib}: let
  keyTable = lib.importJSON ../data/keys.json;
  data = lib.importJSON ../data/hotkeys.json;
  shortcut = import ./shortcut.nix {inherit lib keyTable;};
  inherit (shortcut) parse format;

  byId = lib.listToAttrs (map (h: lib.nameValuePair (toString h.id) h) data.hotkeys);

  # Variants are the same shortcut with one more modifier.
  variantBits = {
    slow = keyTable.modifiers.shift;
    prefs = keyTable.modifiers.opt;
  };

  # Set by System Settings on arrow keys; it does not change which keys are pressed.
  numericPadFlag = 2097152;

  isRaw = v: lib.isList v && lib.length v == 3 && lib.all lib.isInt v;

  # Strings are checked in merge, where the option path and file are known.
  hotkeyType = lib.mkOptionType {
    name = "symbolicHotKey";
    description = ''boolean, shortcut string such as "ctrl+opt+c", or list of three integers'';
    descriptionClass = "conjunction";
    check = v: lib.isBool v || lib.isString v || isRaw v;
    merge = loc: defs: let
      normalize = def:
        if lib.isString def.value
        then let
          r = shortcut.explain def.value;
        in
          if r.error != null
          then throw "symbolic-hotkeys: ${r.error} in \"${def.value}\" for option `${lib.showOption loc}' in ${def.file}"
          else r.value
        else def.value;
      normalized = map normalize defs;
      first = lib.head normalized;
    in
      if lib.all (n: n == first) normalized
      then (lib.head defs).value
      else
        throw "The option `${lib.showOption loc}' has conflicting definitions: ${
          lib.concatMapStringsSep ", " (d: "${builtins.toJSON d.value} in ${d.file}") defs
        }";
  };

  valueType = lib.types.nullOr hotkeyType;

  valueDescription = ''
    `false` disables the shortcut, `true` enables it with its default keys,
    a string such as `"ctrl+opt+c"` assigns keys, and a list of three integers
    sets the raw parameters. `null` leaves it to macOS.
  '';

  describe = h: let
    default =
      if h.default.parameters != null
      then "`${format h.default.parameters}`"
      else "none";
    state = lib.optionalString (!h.default.enabled) ", off by default";
  in "${h.label} (ID ${toString h.id}). Default: ${default}${state}.";

  categoryOption = category: info:
    lib.mkOption {
      description = info.label;
      default = {};
      type = lib.types.submodule {
        options = lib.listToAttrs (map (h:
          lib.nameValuePair h.name (lib.mkOption {
            type = valueType;
            default = null;
            description = describe h;
          }))
        (lib.filter (h: h.category == category) data.hotkeys));
      };
    };

  options =
    lib.mapAttrs categoryOption data.categories
    // {
      byId = lib.mkOption {
        type = lib.types.attrsOf valueType;
        default = {};
        example = {"263" = false;};
        description = "Hotkeys by numeric ID, for IDs without a name. ${valueDescription}";
      };
      activate = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run `activateSettings -u` after writing, so changes apply without logging out.";
      };
    };

  # Configured hotkeys as { id, path, value }, by name and by ID.
  configured = cfg: let
    named = lib.concatMap (h: let
      value = cfg.${h.category}.${h.name} or null;
    in
      lib.optional (value != null) {
        id = toString h.id;
        path = "${h.category}.${h.name}";
        inherit value;
      })
    data.hotkeys;
    explicit = lib.mapAttrsToList (id: value: {
      inherit id value;
      path = ''byId."${id}"'';
    }) (lib.filterAttrs (_: v: v != null) cfg.byId);
    clash = lib.filter (n: cfg.byId.${n.id} or null != null) named;
  in
    if clash != []
    then throw "symbolic-hotkeys: hotkey ${(lib.head clash).id} is set both as ${(lib.head clash).path} and in byId"
    else named ++ explicit;

  # The parameters a configured value stands for, or null if it has none.
  paramsFor = id: value: let
    defaultParams = byId.${id}.default.parameters or null;
  in
    if lib.isString value
    then parse value
    else if lib.isList value
    then value
    else if value && defaultParams == null
    then throw "symbolic-hotkeys: hotkey ${id} has no default keys; set a shortcut string instead of true"
    else defaultParams;

  # One configured value -> AppleSymbolicHotKeys entries, including variants.
  entriesFor = {
    id,
    value,
    ...
  }: let
    params = paramsFor id value;
    mkEntry = p:
      {enabled = value != false;}
      // lib.optionalAttrs (p != null) {
        value = {
          parameters = p;
          type = "standard";
        };
      };
    withBit = bit: [
      (lib.elemAt params 0)
      (lib.elemAt params 1)
      (lib.bitOr (lib.elemAt params 2) bit)
    ];
    variants = lib.mapAttrs' (kind: vid:
      lib.nameValuePair (toString vid) (mkEntry (
        if params == null
        then null
        else withBit variantBits.${kind}
      )))
    (byId.${id}.variants or {});
  in
    variants // {${id} = mkEntry params;};

  render = cfg: let
    all = configured cfg;
    isById = c: lib.hasPrefix "byId." c.path;
  in
    # byId comes last so it can override a derived variant.
    lib.foldl' (acc: c: acc // entriesFor c) {} (lib.filter (c: !isById c) all ++ lib.filter isById all);

  # Warn when two active hotkeys share keys and at least one of them is configured.
  warnings = cfg: let
    mine = configured cfg;
    mineIds = lib.listToAttrs (map (c: lib.nameValuePair c.id true) mine);
    fromConfig = lib.concatMap (c:
      lib.optional (c.value != false) {
        inherit (c) path;
        params = paramsFor c.id c.value;
        configured = true;
      })
    mine;
    fromDefaults = map (h: {
      path = "${h.category}.${h.name}";
      params = h.default.parameters;
      configured = false;
    }) (lib.filter (h: h.default.enabled && h.default.parameters != null && !(mineIds ? ${toString h.id})) data.hotkeys);
    active = lib.filter (a: a.params != null && lib.elemAt a.params 1 != 65535) (fromConfig ++ fromDefaults);
    keyOf = a: let
      flags = lib.elemAt a.params 2;
    in "${toString (lib.elemAt a.params 1)}:${toString (flags - lib.bitAnd flags numericPadFlag)}";
    groups = lib.attrValues (lib.groupBy keyOf active);
    clashing = lib.filter (g: lib.length g > 1 && lib.any (a: a.configured) g) groups;
    describeOne = a: a.path + lib.optionalString (!a.configured) " (macOS default)";
  in
    map (g: "symbolic-hotkeys: ${format (lib.head g).params} is assigned to ${lib.concatMapStringsSep ", " describeOne g}") clashing;
in {
  inherit data keyTable parse format options render warnings;
}
