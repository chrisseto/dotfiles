# Tests for the `links` home module. Each case evaluates a real (minimal)
# home-manager configuration and inspects the resulting home-files tree.
# Run with: nix build .#checks.<system>.links
{ pkgs, lib, home-manager, flakeRoot }:
let
  hm = modules: home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = { inherit flakeRoot; };
    modules = [
      ../.
      {
        home.username = "test";
        home.homeDirectory = "/home/test";
        home.stateVersion = "26.05";
      }
    ] ++ modules;
  };

  homeFiles = modules: (hm modules).config.home-files;

  # Checkout path of a fixture in link mode.
  live = rel: "/home/test/.nixpkgs/home-modules/links/tests/fixtures/${rel}";

  store = { links.mode = "store"; };

  cases = rec {
    single = [{ links.home."dir/file1" = ./fixtures/a/file1; }];
    storeSingle = [ store { links.home."dir/file1" = ./fixtures/a/file1; } ];
    siblings = [
      { links.home."dir/file1" = ./fixtures/a/file1; }
      { links.home."dir/file2" = ./fixtures/b/file2; }
    ];
    dirUnit = [{ links.home."d" = ./fixtures/dir; }];
    nested = [
      { links.home."d" = ./fixtures/dir; }
      { links.home."d/new" = ./fixtures/a/file1; }
      { links.home."d/sub/added" = ./fixtures/b/file2; }
    ];
    storeNested = [ store ] ++ cases.nested;
    sameSource = [
      { links.home."d" = ./fixtures/dir; }
      { links.home."d/x" = ./fixtures/dir/x; }
    ];
    overrideFile = [
      { links.home."d" = ./fixtures/dir; }
      { links.home."d/x" = { source = ./fixtures/other/x; override = true; }; }
    ];
    overrideDir = [
      { links.home."d" = ./fixtures/dir; }
      { links.home."d/sub" = { source = ./fixtures/a; override = true; }; }
    ];
    expand1 = [{ links.home."d" = { source = ./fixtures/dir; expand = 1; }; }];
    expand2 = [{ links.home."d" = { source = ./fixtures/dir; expand = 2; }; }];
    # Redeclaring a subtree with the same source asks for more depth there.
    deeperSubtree = [
      { links.home."d" = { source = ./fixtures/dir; expand = 1; }; }
      { links.home."d/sub" = { source = ./fixtures/dir/sub; expand = 1; }; }
    ];
    # ...and a shallower redeclaration doesn't reduce it.
    shallowerSubtree = [
      { links.home."d" = { source = ./fixtures/dir; expand = 2; }; }
      { links.home."d/sub" = ./fixtures/dir/sub; }
    ];
    # The same target declared twice takes the deepest expand.
    deepestWins = [
      { links.home."d" = { source = ./fixtures/dir; expand = 1; }; }
      { links.home."d" = { source = ./fixtures/dir; expand = 2; }; }
    ];
    xdg = [{
      links.xdg.config."app/conf" = ./fixtures/a/file1;
      links.xdg.data."app/data" = ./fixtures/a/file1;
      links.xdg.state."app/state" = ./fixtures/a/file1;
      links.xdg.cache."app/cache" = ./fixtures/a/file1;
    }];
    # links.home and links.xdg.* share one tree.
    xdgMerge = [
      { links.home.".config/app" = ./fixtures/dir; }
      { links.xdg.config."app/new" = ./fixtures/b/file2; }
    ];
    xdgCustomHome = [{
      xdg.configHome = "/home/test/conf";
      links.xdg.config."app" = ./fixtures/a/file1;
    }];
  };

  caseFiles = lib.mapAttrs (_: homeFiles) cases;

  # Checks on evaluated values: name -> bool.
  evalChecks =
    let
      linkPath = (hm [ ]).config.links.path ./fixtures/a;
      storePath = (hm [ store ]).config.links.path ./fixtures/a;
    in
    {
      "links.path is the checkout path in link mode" = linkPath == live "a";
      "links.path is a store path in store mode" =
        lib.hasPrefix builtins.storeDir storePath
        && builtins.readFile "${storePath}/file1" == "a-file1\n";

      "conflicts with an expanded directory without override" = fails [
        { links.home."d" = ./fixtures/dir; }
        { links.home."d/x" = ./fixtures/other/x; }
      ];
      "conflicting definitions of one target" = fails [
        { links.home."d/x" = ./fixtures/dir/x; }
        { links.home."d/x" = ./fixtures/other/x; }
      ];
      "nesting under a file source" = fails [
        { links.home."f" = ./fixtures/a/file1; }
        { links.home."f/y" = ./fixtures/b/file2; }
      ];
      "expand on a file source" = fails [
        { links.home."f" = { source = ./fixtures/a/file1; expand = 1; }; }
      ];
      "xdg home outside of $HOME" = fails [{
        xdg.configHome = "/elsewhere";
        links.xdg.config."app" = ./fixtures/a/file1;
      }];
      "target escaping its root" = fails [{ links.home."../x" = ./fixtures/a/file1; }];
      "absolute target" = fails [{ links.home."/x" = ./fixtures/a/file1; }];
      "source outside the repository" = fails [{ links.home."x" = pkgs.writeText "x" "x"; }];
      "source outside the repository in store mode" = fails [
        store
        { links.home."x" = pkgs.writeText "x" "x"; }
      ];
    };

  fails = modules: !(builtins.tryEval (homeFiles modules).drvPath).success;

  failedEvalChecks = lib.attrNames (lib.filterAttrs (_: ok: !ok) evalChecks);
in
assert lib.assertMsg (failedEvalChecks == [ ])
  "links eval checks failed:\n  ${lib.concatStringsSep "\n  " failedEvalChecks}";
pkgs.runCommandLocal "links-tests" { } ''
  set -euo pipefail
  fail() { echo "FAIL: $*" >&2; exit 1; }

  # Final target of a home-files link, following home-manager's out-of-store
  # hop (store symlink -> live path).
  target() {
    local t; t=$(readlink "$1") || fail "$1 is not a symlink"
    if [[ -L $t ]]; then t=$(readlink "$t"); fi
    echo "$t"
  }
  expect_live() { # case path rel
    local got; got=$(target "''${!1}/$2")
    [[ $got == "$3" ]] || fail "$1: $2 -> $got, expected $3"
  }
  expect_store() { # case path content
    local p="''${!1}/$2" got
    got=$(readlink -f "$p")
    [[ $got == ${builtins.storeDir}/* ]] || fail "$1: $2 -> $got, expected a store path"
    [[ $(cat "$p") == "$3" ]] || fail "$1: $2 has content '$(cat "$p")', expected '$3'"
  }
  expect_dir() { # case path: a real directory, not a link
    local p="''${!1}/$2"
    [[ -d $p && ! -L $p ]] || fail "$1: $2 is not a real directory"
  }
  expect_entries() { # case dir "sorted names"
    local got; got=$(ls -A "''${!1}/$2" | tr '\n' ' ' | sed 's/ $//')
    [[ $got == "$3" ]] || fail "$1: $2 contains '$got', expected '$3'"
  }

  ${lib.concatStringsSep "\n" (lib.mapAttrsToList (n: p: "${n}=${p}") caseFiles)}

  expect_live single dir/file1 ${live "a/file1"}
  expect_store storeSingle dir/file1 a-file1

  expect_dir siblings dir
  expect_live siblings dir/file1 ${live "a/file1"}
  expect_live siblings dir/file2 ${live "b/file2"}

  expect_live dirUnit d ${live "dir"}

  expect_dir nested d
  expect_live nested d/x ${live "dir/x"}
  expect_live nested d/new ${live "a/file1"}
  expect_dir nested d/sub
  expect_live nested d/sub/y ${live "dir/sub/y"}
  expect_live nested d/sub/deep ${live "dir/sub/deep"}
  expect_live nested d/sub/added ${live "b/file2"}
  expect_entries nested d "new sub x"
  expect_entries nested d/sub "added deep y"

  expect_dir storeNested d/sub
  expect_store storeNested d/sub/y dir-sub-y
  expect_store storeNested d/sub/added b-file2
  expect_store storeNested d/sub/deep/z dir-sub-deep-z

  expect_dir sameSource d
  expect_live sameSource d/x ${live "dir/x"}
  expect_live sameSource d/sub ${live "dir/sub"}

  expect_live overrideFile d/x ${live "other/x"}
  expect_live overrideFile d/sub ${live "dir/sub"}

  expect_live overrideDir d/sub ${live "a"}
  expect_live overrideDir d/x ${live "dir/x"}

  expect_dir expand1 d
  expect_live expand1 d/x ${live "dir/x"}
  expect_live expand1 d/sub ${live "dir/sub"}

  expect_dir expand2 d/sub
  expect_live expand2 d/sub/y ${live "dir/sub/y"}
  expect_live expand2 d/sub/deep ${live "dir/sub/deep"}

  expect_dir deeperSubtree d/sub
  expect_live deeperSubtree d/x ${live "dir/x"}
  expect_live deeperSubtree d/sub/deep ${live "dir/sub/deep"}

  expect_dir shallowerSubtree d/sub
  expect_live shallowerSubtree d/sub/deep ${live "dir/sub/deep"}

  expect_dir deepestWins d/sub
  expect_live deepestWins d/sub/deep ${live "dir/sub/deep"}

  expect_live xdg .config/app/conf ${live "a/file1"}
  expect_live xdg .local/share/app/data ${live "a/file1"}
  expect_live xdg .local/state/app/state ${live "a/file1"}
  expect_live xdg .cache/app/cache ${live "a/file1"}

  expect_dir xdgMerge .config/app
  expect_entries xdgMerge .config/app "new sub x"
  expect_live xdgMerge .config/app/new ${live "b/file2"}

  expect_live xdgCustomHome conf/app ${live "a/file1"}

  touch $out
''
