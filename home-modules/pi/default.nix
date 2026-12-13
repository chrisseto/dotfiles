{ pkgs
, inputs
, ...
}:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  # Headless machines hand Plannotator reviews to the Herdr app, which forwards
  # the port over ssh and opens them locally.
  imports = [ ./herdr-plannotator.nix ];

  home.packages = [
    # TODO: Are these worth the compile time??
    # inputs.inspect.packages.${pkgs.system}.default
    # inputs.sem.packages.${pkgs.system}.default
    # inputs.weave.packages.${pkgs.system}.default
    inputs.pi.packages.${pkgs.system}.default
    pkgs.nodejs # pi shells out to npm to install packages declared in settings.json.
    pkgs.python3 # required for plannotator.
    pkgs.gnumake # required for node-pty
    pkgs.jjc # hunk-level pick/drop/fold for jj, used by the jj-vcs skill.
    unstable.forgejo-cli # `fj` for Forgejo issue tracking

    # Binaries for the npm:@plannotator/pi-extension pi package.
    # TODO: the extension (installed by pi from agent/settings.json) and this
    # binary are versioned independently and can drift apart. Pin the
    # extension to packages/plannotator's version, ideally from its update.sh.
    pkgs.plannotator
  ];

  home.sessionVariables = {
    # Updates come from bumping packages/plannotator, not from the binary
    # replacing itself (it would try to overwrite a read-only store path).
    PLANNOTATOR_UPDATE_CHECK = "0";
  };

  # Everything (git-tracked) under ./agent gets linked into ~/.pi/agent.
  # Only configuration lives here; state and secrets (auth.json, sessions/,
  # npm/, git/, memory dirs, ...) stay local in ~/.pi/agent and never enter
  # the repository. Use `pi-adopt` to move new plugin configs into the repo.
  #
  # Top-level files are linked directly. Directories (skills/, prompts/,
  # extensions/, ...) have their children linked individually so pi and
  # plugins can still write alongside them.
  links.home.".pi/agent" = { source = ./agent; expand = 2; };
  # The plugin writes logs/ next to its config.
  links.home.".pi/agent/extensions/pi-permission-system" = {
    source = ./agent/extensions/pi-permission-system;
    expand = 1;
  };
}
