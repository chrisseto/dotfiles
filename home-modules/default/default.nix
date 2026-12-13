{ config
, lib
, pkgs
, inputs
, ...
}:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [ ../links ];

  # This value determines the Home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new Home Manager release introduces backwards
  # incompatible changes.
  #
  # You can update Home Manager without changing this value. See
  # the Home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "22.11";

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  nixpkgs.config.allowUnfree = true;
  nixpkgs.overlays = [
    (import ../../overlays/janet)
    (import ../../overlays/local inputs)
  ];

  home.packages = [
    pkgs.age # age is a simple, modern and secure file encryption tool, format, and Go library.
    pkgs.bash # Install bash to ensure that shell scripts use nix binaries, not system binaries.
    pkgs.bat # Better `cat` with syntax highlighting
    pkgs.delta # Better git diff viewer
    pkgs.difftastic # Syntax aware differ
    pkgs.fastmod
    pkgs.fd # Better `find`. Broken on asahi due to jemalloc.
    pkgs.fzf # Pluggable fuzzy finder
    pkgs.gdu # Ncurses interactive du client (Much faster than ncdu)
    pkgs.gh # GitHub CLI
    pkgs.git
    pkgs.git-absorb
    pkgs.git-dive
    pkgs.git-revise
    pkgs.htop
    pkgs.ijq # Interactive version of jq for when you don't know what you're looking for
    pkgs.jip # Stacked pull requests for jj
    pkgs.jq
    pkgs.k9s # Kubernetes ncurses interface
    pkgs.less # Ensure the latest version of less is available
    pkgs.ncurses # Install a recent version of ncurses to get an updated terminfo db
    pkgs.rclone
    pkgs.ripgrep # `rg`, better grep/ag/ack
    pkgs.tree # Prints a "tree" of a directory.
    pkgs.unixtools.watch
    pkgs.xz # LZMA compression successor, used by container tooling.
    unstable.delve # golang debugger
    unstable.go
    unstable.gotools # Provides A LOT of packages. Added because I want godoc.
    unstable.helix # A post-modern modal text editor
    unstable.jujutsu # git branchless like DVCS
    # unstable.yazi # Yet another file manager.
    # (pkgs.janet.withPackages (ps:
    #   with ps; [
    #     sh
    #     spork
    #   ])) # A pretty neat lisp implementation
  ];

  # Only used by `apropos`; rebuilt on every change to home.packages.
  programs.man.generateCaches = false;

  # Zoxide provides the "z" command for faster cd'ing around.
  programs.zoxide = {
    enable = true;
    enableFishIntegration = true;
  };

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    stdlib = ''
      layout_poetry() {
        if [[ ! -f pyproject.toml ]]; then
          log_error 'No pyproject.toml found.  Use `poetry new` or `poetry init` to create one first.'
          exit 2
        fi

        local VENV=$(dirname $(poetry run which python))
        export VIRTUAL_ENV=$(echo "$VENV" | rev | cut -d'/' -f2- | rev)
        export POETRY_ACTIVE=1
        PATH_add "$VENV"
      }
    '';
  };

  # Bottom, `btm`, a different [h]top - https://github.com/ClementTsang/bottom
  programs.bottom = {
    enable = true;

    # Converted to TOML. Defaults: https://github.com/ClementTsang/bottom/blob/master/sample_configs/default_config.toml
    settings = {
      process_command = true;
    };
  };

  # Starip terminal prompt - https://starship.rs/config/
  programs.starship = {
    enable = true;
    settings = {
      add_newline = false;
      command_timeout = 750;

      format = "$username$hostname$localip$directory$git_branch$git_commit$git_state$git_metrics$git_status$package$nix_shell$sudo$cmd_duration$line_break$jobs$battery$time$status$os$shell$character";

      cmd_duration = {
        format = "[$duration]($style) ";
      };

      directory = {
        read_only = " ";
      };

      line_break = {
        disabled = true;
      };

      git_branch = {
        symbol = " ";
        format = "[$symbol$branch(:$remote_branch)]($style) ";
      };

      git_status = {
        format = "(\[$conflicted$modified$ahead_behind\]($style) )";
      };

      nix_shell = {
        symbol = " ";
      };
    };
  };


  # Fish configuration. See also https://nixos.wiki/wiki/Fish.
  programs.fish = {
    enable = true;

    shellInit = lib.mkBefore ''
      set -p fish_function_path ${config.links.path ./fish/functions}
      set -p fish_complete_path ${config.links.path ./fish/completions}
    '';

    interactiveShellInit = ''
      # No Greeting when opening fish.
      set fish_greeting

      # Use the new version of GCP's k8s auth.
      # https://cloud.google.com/blog/products/containers-kubernetes/kubectl-auth-changes-in-gke
      set -gx USE_GKE_GCLOUD_AUTH_PLUGIN True

      # Set default XDG_*_HOME values as not everything knows how to provide the
      # defaults.
      set -gx XDG_CACHE_HOME $HOME/.cache
      set -gx XDG_CONFIG_HOME $HOME/.config

      # Configure a user local installation path for jpm.
      set -gx JANET_TREE $HOME/.local/jpm_tree

      # Configure `bat` as the pager for `man` https://github.com/sharkdp/bat?tab=readme-ov-file#man
      set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
      set -gx MANROFFOPT "-c"

      # Add ~/.bin to $PATH for access to custom scripts and the like.
      fish_add_path $HOME/.bin

      # For `cargo install`'d deps.
      fish_add_path $HOME/.cargo/bin

      # For `go install`'d deps.
      fish_add_path $(go env GOPATH)/bin

      # Homebrew's shell hook
      if type -q "/opt/homebrew/bin/brew"
        eval "$(/opt/homebrew/bin/brew shellenv)"
      end
    '';

    shellAliases = {
      g = "git";
      less = "bat";
      tf = "terraform";
    };

    plugins = [
      {
        name = "fzf-fish";
        src = pkgs.fishPlugins.fzf-fish.src;
      }
      {
        name = "kubectl";
        src = pkgs.fetchFromGitHub {
          owner = "evanlucas";
          repo = "fish-kubectl-completions";
          rev = "ced676392575d618d8b80b3895cdc3159be3f628";
          sha256 = "sha256-OYiYTW+g71vD9NWOcX1i2/TaQfAg+c2dJZ5ohwWSDCc=";
        };
      }
    ];
  };

  # Configuration lives in this repository and is linked into place by the
  # `links` module (see ../links): live symlinks into ~/.nixpkgs by default,
  # so programs can edit their config in place and the changes are tracked
  # here, or store copies when links.mode = "store".
  links.home.".bin" = ../../assets/bin;
  links.home.".gitconfig" = ../../assets/git/.gitconfig;
  links.home.".gitignore_global" = ../../assets/git/.gitignore_global;
  links.xdg.config."helix" = ../../assets/helix;
  links.xdg.config."tmux" = ../../assets/tmux;
  links.xdg.config."wezterm" = ../../assets/wezterm;
  # jj writes per-repo state to ~/.config/jj/repos/, so ~/.config/jj must be
  # a real directory: not a link into the checkout or a read-only store copy.
  links.xdg.config."jj" = { source = ../../assets/jj; expand = 1; };
}
