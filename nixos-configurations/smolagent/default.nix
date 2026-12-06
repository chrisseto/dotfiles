# A smolvm machine for coding agents. See nixos-modules/smolvm-guest.nix for
# how it boots and shares the host's store.
#
#   nix run .#smolctl -- up <name> --flake '#smolagent'
#   nix run .#smolctl -- exec <name>          # shell as agent
#   nix run .#smolctl -- exec -u chrisseto <name>
{ ezModules, flakeRoot, inputs, pkgs, ... }:
let
  llm-agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [
    ezModules.smolvm-guest
    inputs.home-manager.nixosModules.default
  ];

  # pi's module uses packages from this repo (plannotator, jjc).
  nixpkgs.overlays = [ (import ../../overlays/local inputs) ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputs flakeRoot; };
    users.agent = ./home.nix;
  };

  system.stateVersion = "26.05";
  networking.hostName = "smolagent";
  nixpkgs.hostPlatform = "aarch64-linux";

  smolvm = {
    execUser = "agent";

    # The Claude subscription token stays on the host: smolvm sets the
    # Authorization header on requests to the API. To set or rotate it:
    #   claude setup-token
    #   mkdir -p ~/.config/smolvm
    #   install -m 600 /dev/stdin ~/.config/smolvm/anthropic-token  # paste, Ctrl-D
    #   smolctl down <name> && smolctl up <name>                    # read at start
    credentials.anthropic = {
      tokenFile = "~/.config/smolvm/anthropic-token";
      hosts = [ "api.anthropic.com" ];
    };
  };

  # pi only treats ANTHROPIC_OAUTH_TOKEN as a subscription token (Bearer auth
  # plus Claude Code's headers) when it contains `sk-ant-oat`. This one does
  # and is otherwise meaningless: the host replaces the header it's sent in.
  environment.variables.ANTHROPIC_OAUTH_TOKEN = "sk-ant-oat01-replaced-by-smolvm-on-the-host";

  users.mutableUsers = false;

  # The agent: no password, no ssh, no sudo, untrusted by nix (it can build
  # and install, but not change nix's settings or import unsigned paths).
  users.users.agent = {
    isNormalUser = true;
    uid = 1000;
    shell = pkgs.bashInteractive;
  };

  users.users.chrisseto = {
    isNormalUser = true;
    uid = 1001;
    extraGroups = [ "wheel" ];
  };

  security.sudo.wheelNeedsPassword = false;
  nix.settings.allowed-users = [ "root" "@wheel" "agent" ];

  # Allow non-nix compiled binaries to work as expected.
  programs.nix-ld.enable = true;

  environment.systemPackages = with pkgs; [
    curl
    git
    gcc
    zellij
    jujutsu
    llm-agents.claude-code
  ];
}
