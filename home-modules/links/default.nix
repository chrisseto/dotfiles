# Links files from this repository into $HOME, like home.file / xdg.configFile
# but mergeable across modules:
#
#   links.home.".gitconfig" = ./gitconfig;
#   links.xdg.config."jj" = ./jj;                       # $XDG_CONFIG_HOME/jj
#   links.xdg.config."jj/conf.d/50-work.toml" = ./work.toml;
#
# All targets (links.home and links.xdg.*) form one tree under $HOME. A
# directory source is linked as a single unit unless something forces it to
# be a real directory: another entry nested below it, or `expand`. A forced
# directory has its children linked individually, recursively, so the
# example above yields a real ~/.config/jj and ~/.config/jj/conf.d holding
# both 00-agents.toml (from ./jj) and 50-work.toml.
#
# Two entries for the same target merge when their sources are equal (taking
# the deepest `expand`); otherwise one of them must set `override = true`.
#
# `links.mode` picks how sources are installed:
#   link  - symlinks into the live checkout at `links.checkout`, editable
#           without a rebuild (the default for workstations).
#   store - copies in the nix store, for portable/immutable targets such as
#           VMs and containers that don't have the checkout.
# Use `config.links.path ./x` where a path is needed outside of a file.
#
# Tests: nix build .#checks.<system>.links
{ config, lib, flakeRoot, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.links;

  # Path of `src` relative to the repository root.
  rel = src:
    let
      root = "${toString flakeRoot}/";
      s = toString src;
    in
    if lib.hasPrefix root s then lib.removePrefix root s
    else throw "links: ${s} is not inside this repository (${root})";

  # Path of `src` within the ~/.nixpkgs checkout.
  live = src: "${cfg.checkout}/${rel src}";

  # home.file source for `src` in the current mode.
  resolve = src:
    if cfg.mode == "store" then src
    else config.lib.file.mkOutOfStoreSymlink (live src);

  # Target split into path components; rejects targets that could escape.
  components = name: target:
    let parts = lib.filter (p: p != "" && p != ".") (lib.splitString "/" target);
    in
    if lib.hasPrefix "/" target || lib.elem ".." parts || parts == [ ]
    then throw "links: ${name} is not a relative path inside its root"
    else parts;

  entryType = types.coercedTo types.path (source: { inherit source; }) (types.submodule {
    options = {
      source = mkOption {
        type = types.path;
        description = "File or directory in this repository to link.";
      };
      expand = mkOption {
        # Several definitions (e.g. from different modules) take the deepest.
        type = types.ints.unsigned // {
          merge = _loc: defs: lib.foldl' lib.max 0 (map (d: d.value) defs);
        };
        default = 0;
        description = ''
          At least this many levels below the target become real
          directories, with their children linked individually. Lets
          programs write next to the managed files.
        '';
      };
      override = mkOption {
        type = types.bool // {
          merge = _loc: defs: lib.any (d: d.value) defs;
        };
        default = false;
        description = ''
          Replace whatever another entry's expanded directory provides at
          this target instead of failing with a conflict.
        '';
      };
    };
  });

  # Each option attrset is rooted at a directory below $HOME.
  roots = {
    home = { opt = "links.home"; prefix = [ ]; };
  } // lib.genAttrs [ "config" "data" "state" "cache" ] (kind: {
    opt = "links.xdg.${kind}";
    prefix =
      let
        home = "${config.home.homeDirectory}/";
        dir = config.xdg."${kind}Home";
      in
      if lib.hasPrefix home dir
      then components "xdg.${kind}Home" (lib.removePrefix home dir)
      else throw "links: links.xdg.${kind} needs xdg.${kind}Home (${dir}) inside home.homeDirectory";
  });

  attrsOf = root: if root == "home" then cfg.home else cfg.xdg.${root};

  # An entry claims one node of the tree:
  #   { path = [ components ]; source; expand; override; name; }
  # `name` is the option path, for error messages.
  entries = lib.concatLists (lib.mapAttrsToList
    (root: { opt, prefix }: lib.mapAttrsToList
      (target: e:
        let name = ''${opt}."${target}"''; in {
          path = prefix ++ components name target;
          # Validate every source up front, whichever mode is active.
          source = builtins.seq (rel e.source) e.source;
          inherit (e) expand override;
          inherit name;
        })
      (attrsOf root))
    roots);

  # Two entries claiming the same node. The same source is deduplicated;
  # different sources need exactly one side to override.
  merge = a: b:
    if a.source == b.source then
      a // { expand = lib.max a.expand b.expand; override = a.override || b.override; }
    else if a.override != b.override then
      (if a.override then a else b)
    else
      throw ("links: ${a.name} (${rel a.source}) conflicts with ${b.name} (${rel b.source})."
        + lib.optionalString (!a.override) " Set `override = true` on the entry that should win.");
  mergeAll = es: lib.foldl' merge (lib.head es) (lib.tail es);

  # The children `node` provides when its source directory is expanded.
  # `below` is non-empty when nested entries forced the expansion.
  implied = node: below:
    if builtins.readFileType node.source != "directory" then
      throw
        (if below == [ ]
        then "links: ${node.name} sets expand, but its source is not a directory"
        else "links: ${(lib.head below).name} is nested under ${node.name}, whose source is not a directory")
    else
      lib.mapAttrs
        (child: type: {
          source = node.source + "/${child}";
          expand = if type == "directory" then lib.max 0 (node.expand - 1) else 0;
          override = false;
          name = "${node.name} (expanded)";
        })
        (builtins.readDir node.source);

  # Resolve the tree below `prefix` into { "target" = source; } leaves.
  # `node` is the entry at `prefix` (or null), `below` the entries strictly
  # under it, with paths relative to `prefix`.
  build = prefix: node: below:
    if below == [ ] && (node == null || node.expand == 0) then
      lib.optionalAttrs (node != null) { ${lib.concatStringsSep "/" prefix} = node.source; }
    else
      let
        fromNode = if node == null then { } else implied node below;
        byHead = es: lib.groupBy (e: lib.head e.path) es;
        direct = lib.mapAttrs (_: mergeAll) (byHead (lib.filter (e: lib.length e.path == 1) below));
        deeper = lib.mapAttrs (_: map (e: e // { path = lib.tail e.path; }))
          (byHead (lib.filter (e: lib.length e.path > 1) below));
        names = lib.unique (lib.attrNames fromNode ++ lib.attrNames direct ++ lib.attrNames deeper);
        childOf = name:
          let
            candidates = lib.optional (fromNode ? ${name}) fromNode.${name}
              ++ lib.optional (direct ? ${name}) direct.${name};
          in
          if candidates == [ ] then null else mergeAll candidates;
      in
      lib.concatMapAttrs (name: _: build (prefix ++ [ name ]) (childOf name) (deeper.${name} or [ ]))
        (lib.genAttrs names (_: null));

  leaves = build [ ] null entries;
in
{
  options.links = {
    mode = mkOption {
      type = types.enum [ "link" "store" ];
      default = "link";
      description = ''
        `link`: files are symlinks into the live checkout (editable without a
        rebuild; requires the checkout at `links.checkout`).
        `store`: files are copied into the nix store (portable, immutable).
      '';
    };

    checkout = mkOption {
      type = types.str;
      default = "${config.home.homeDirectory}/.nixpkgs";
      description = "Location of this repository's checkout.";
    };

    home = mkOption {
      type = types.attrsOf entryType;
      default = { };
      description = "Files and directories to link, relative to $HOME.";
    };

    xdg = lib.genAttrs [ "config" "data" "state" "cache" ] (kind: mkOption {
      type = types.attrsOf entryType;
      default = { };
      description = "Like `links.home`, relative to `xdg.${kind}Home`.";
    });

    path = mkOption {
      type = types.functionTo types.str;
      readOnly = true;
      description = ''
        Resolves a path in this repository according to `links.mode`, for
        use outside of files (e.g. fish_function_path).
      '';
    };
  };

  config = {
    links.path = src:
      if cfg.mode == "store" then builtins.seq (rel src) "${src}" else live src;

    home.file = lib.mapAttrs (_: src: { source = resolve src; }) leaves;
  };
}
