{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";

    ez-configs.url = "github:ehllie/ez-configs";
    ez-configs.inputs.flake-parts.follows = "flake-parts";
    ez-configs.inputs.nixpkgs.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix";
    llm-agents.inputs.flake-parts.follows = "flake-parts";
    llm-agents.inputs.nixpkgs.follows = "nixpkgs-unstable";
    llm-agents.inputs.systems.follows = "systems";

    smolvm.url = "github:smol-machines/smolvm";
    smolvm.inputs.nixpkgs.follows = "nixpkgs-unstable";

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mangowm = {
      url = "github:mangowm/mango";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia-greeter = {
      url = "github:noctalia-dev/noctalia-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.darwin.follows = "darwin";
      inputs.home-manager.follows = "home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.systems.follows = "systems";
    };

    nixos-apple-silicon = {
      url = "github:tpwrules/nixos-apple-silicon/release-2026-07-30";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    darwin = {
      url = "github:lnl7/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    quadlet-nix = {
      url = "github:mirkolenz/quadlet-nix/v1";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    pi = {
      url = "github:earendil-works/pi/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    weave = {
      url = "github:Ataraxy-Labs/weave";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.flake-utils.follows = "flake-utils";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    inspect = {
      url = "github:Ataraxy-Labs/inspect";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.flake-utils.follows = "flake-utils";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    sem = {
      url = "github:Ataraxy-Labs/sem";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.flake-utils.follows = "flake-utils";
      inputs.rust-overlay.follows = "rust-overlay";
    };
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    systems = {
      url = "github:nix-systems/default";
    };
  };

  # https://nixos.wiki/wiki/Flakes
  outputs =
    inputs @ { self
    , agenix
    , darwin
    , flake-parts
    , home-manager
    , nixos-apple-silicon
    , nixpkgs
    , nixpkgs-unstable
    , ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } ({ withSystem, ... }:
    let
      flakeRoot = builtins.path { path = ./.; name = "source"; };
    in
    {
      systems = [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ];

      imports = [
        inputs.ez-configs.flakeModule
      ];

      ezConfigs = {
        root = flakeRoot;

        globalArgs = { inherit inputs flakeRoot; };

        darwin.hosts = {
          personal-air.userHomeModules = {
            chrisseto = "personal-air";
          };

          redpanda-mbpro.userHomeModules = {
            chrisseto = "redpanda";
          };
        };

        nixos.hosts = {
          desktop.userHomeModules = {
            chrisseto = "desktop";
          };
          asahi-mini.userHomeModules = {
            chrisseto = "asahi-mini";
          };

          agent-sandbox.userHomeModules = {
            chrisseto = "asahi-mini";
          };

          smolagent = { };

          redpanda-devbox.userHomeModules = {
            chrisseto = "redpanda-devbox";
          };
        };
      };

      perSystem = { pkgs, lib, system, inputs', ... }: {
        formatter = pkgs.nixpkgs-fmt;

        checks.links = import ./home-modules/links/tests {
          inherit pkgs lib flakeRoot;
          inherit (inputs) home-manager;
        };

        packages =
          let
            local = import ./overlays/local inputs pkgs pkgs;
          in
          # Packages to be available (via nix run .#<name>) on every OS they support.
          (lib.filterAttrs (_: lib.meta.availableOn pkgs.stdenv.hostPlatform) local)
          // (lib.optionalAttrs pkgs.stdenv.isLinux {
            # Linux will either be nixOS or home-manager only.
            home-manager = inputs'.home-manager.packages.default;
          }) // (lib.optionalAttrs pkgs.stdenv.isDarwin {
            # Darwin is always nix-darwin.
            nix-darwin = inputs'.darwin.packages.default;
          });
      };

    });
}
