{ config, pkgs, ... }:
{

  home.packages = [
    pkgs.bazelisk
  ];

  programs.fish.shellInit = ''
    set -p fish_function_path ${config.links.path ./fish/functions}
  '';
}
