{ pkgs, lib, inputs, ezModules, ... }:
let
  llm-agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # actions to PATH=/bin:/usr/bin:/usr/local/bin and `#!/usr/bin/env bash`
  # scripts (e.g. the test runner's generate-xml.sh) fail with exit 127. Give
  # Bazel a bash plus the POSIX tools its actions and rules expect.
  bazelToolset = pkgs.buildEnv {
    name = "bazel-toolset";
    paths = with pkgs; [
      bash
      bzip2
      coreutils
      diffutils
      findutils
      gawk
      gnugrep
      gnupatch
      gnused
      gnutar
      gzip
      unzip
      which
      xz
      zip
    ];
  };

  # --action_env reaches only target-config actions. Exec-config actions (the
  # tools a build runs, e.g. protobuf's upb genrules) still get
  # PATH=/bin:/usr/bin:/usr/local/bin, and actions with no env at all (e.g.
  # protobuf's ProtocAuthenticityCheck) get nixpkgs bash's default
  # PATH=/no-such-path. Every shell action runs through --shell_executable, so
  # append the toolset there. Appending keeps the PATH of each action, so it
  # changes no cache key.
  bazelShell = pkgs.writeShellScript "bazel-shell" ''
    export PATH="''${PATH:+$PATH:}${bazelToolset}/bin"
    exec ${bazelToolset}/bin/bash "$@"
  '';
in
{

  imports = [
    ezModules.claude
    ezModules.nvim
    ezModules.pi
    ezModules.redpanda
  ];

  home.packages = [
    llm-agents.claude-code
    pkgs.asciinema
    pkgs.herdr-core
    pkgs.k3d
    pkgs.kubectl
    pkgs.kubernetes-helm
    pkgs.kustomize
    pkgs.nodejs
    pkgs.plannotator
    pkgs.pnpm
    unstable.cloc # LoC counting and delta computation
  ];

  # Loaded by bazel after the workspace .bazelrc, for every workspace.
  home.file.".bazelrc".text = ''
    common --shell_executable=${bazelShell}
    common --action_env=PATH=${bazelToolset}/bin
  '';
}
