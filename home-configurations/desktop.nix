{ pkgs
, inputs
, ezModules
, ...
}:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{

  imports = [
    ezModules.claude
    ezModules.nvim
    ezModules.pi
    inputs.noctalia.homeModules.default
    inputs.mangowm.hmModules.mango
  ];

  home.packages = [
    pkgs._1password-gui
    pkgs.brave
    pkgs.discord
    pkgs.nvitop
    pkgs.uv
  ];

  wayland.windowManager.mango = {
    enable = true;

    systemd = {
      enable = true;
      xdgAutostart = true;
      variables = [ "--all" ];
    };

    settings = {
      animations = 1;
      exec_once = "noctalia";

      bind = [
        "SUPER,r,reload_config"
        "SUPER,space,spawn,noctalia msg panel-toggle launcher"
        "SUPER,Return,spawn,wezterm"
      ];
    };
  };

  programs.noctalia = {
    enable = true;

    settings = {
      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Catppuccin";
      };
    };
  };

}
