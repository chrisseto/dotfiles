{ pkgs
, inputs
, ...
}:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

  # TODO does this work in fish?
  home.shellAliases = {
    nv = "nvim";
  };

  home.packages = [
    unstable.neovim # Gotta use the bleeding edge.
    unstable.rustup # Many LSPs install via rust
    unstable.tree-sitter # required by nvim-treesitter.
    pkgs.gcc # Required by nvim-treesitters to build parsers.
    pkgs.ncurses # Install a recent version of ncurses to get an updated terminfo db

    # Utilities used by plugins.
    pkgs.bat # Better `cat` with syntax highlighting
    pkgs.git
    pkgs.ripgrep # `rg`, better grep/ag/ack
    pkgs.unzip # For mason
  ];

  links.xdg.config."nvim" = ../assets/nvim;
}
