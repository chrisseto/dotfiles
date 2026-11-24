{ config, lib, pkgs, inputs, ezModules, ... }:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports =
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix
      ezModules.cmpunlocker
      inputs.mangowm.nixosModules.mango
      inputs.noctalia.nixosModules.default
      inputs.noctalia-greeter.nixosModules.default
    ];

  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.05";

  networking.hostName = "desktop";

  # Use the systemd-boot EFI boot loader.
  boot.loader = {
    limine = {
      enable = true;
      efiSupport = true;
      maxGenerations = 10;

      extraConfig = "remember_last_entry: yes\n";

      extraEntries = ''
        /Windows
          protocol: efi
          path: boot():/EFI/Microsoft/Boot/bootmgfw.efi
      '';
    };
    efi.canTouchEfiVariables = true;
  };

  hardware.cmpunlocker = {
    enable = true;
    passthrough.enable = false;
    iommu = "amd";

    basePackage = config.boot.kernelPackages.nvidiaPackages.mkDriver {
      version = "615.71.09";
      # Ordered by how they appear / fail a rebuild.
      openSha256 = "sha256-3gByMYIwFzRaLdDG+roCEOuKRRJDrljG9AlLnRZTirM=";
      settingsSha256 = "sha256-LK1LU8mDkM/XVRKPBtuOZh9nIP/lGFLAJnmasEX8jhg";
      sha256_64bit = "sha256-zc7tIrvrYSSNGm3qvCWWZz46ZQFpjucayNL9wo87cP4=";
      persistencedSha256 = ""; # unused?
    };
  };

  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Configure network connections interactively with nmcli or nmtui.
  networking.networkmanager.enable = true;

  # Set your time zone.
  # time.timeZone = "Europe/Amsterdam";

  # Select internationalisation properties.
  # i18n.defaultLocale = "en_US.UTF-8";
  # console = {
  #   font = "Lat2-Terminus16";
  #   keyMap = "us";
  #   useXkbConfig = true; # use xkb.options in tty.
  # };

  # Enable the X11 windowing system.
  services.xserver.enable = false;
  services.displayManager.noctalia-greeter = {
    enable = true;
    settings = {
      passwordless-sync-users = [ "alice" ];

      session = {
        default = "mango";
      };

      user = {
        default = "chrisseto";
      };

      keyboard = {
        layout = "us";
      };
    };
  };

  programs.steam.enable = true;

  programs.mango = {
    enable = true;
    # TODO where do these go???
    # repeatDelay = "10";
    # repeatRate = "10";
  };

  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    recommendedServices.enable = true;
  };

  services.hardware.bolt.enable = true;

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # Enable sound.
  # services.pulseaudio.enable = true;
  # OR
  # services.pipewire = {
  #   enable = true;
  #   pulse.enable = true;
  # };

  security.sudo.extraRules = [{
    users = [ "chrisseto" ];
    commands = [
      { command = "ALL"; options = [ "NOPASSWD" ]; }
    ];
  }];

  users.users.chrisseto = {
    isNormalUser = true;
    home = "/home/chrisseto";
    hashedPassword = "$6$PK.EJqps/uhJSWsM$S1HGVnVQCVIlf.xYNeHjuot2YEzjv4Xy/PLlnyBUxrXo6d/lkxsujjgt7sSnnZ5v8F/eeP.CNMOgGsTL2IN8w0";
    extraGroups = [ "wheel" ];
    # Keep user services (e.g. vllm) running even when no one is logged in.
    linger = true;
  };

  programs.coolercontrol.enable = true;
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    stdenv.cc.cc.lib
    zlib
    openssl
    libffi
    glibc
  ];

  # List packages installed in system profile.
  # You can use https://search.nixos.org/ to find more packages (and options).
  environment.systemPackages = with pkgs; [
    vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
    wget
    unstable.wezterm
    tailscale
    bubblewrap

    ollama-cuda
    ninja
    cudaPackages.cuda_nvcc

    grim
    slurp
    wl-clipboard
    playerctl
    # pactl
    # bright
  ];

  services.tailscale.enable = true;

  networking.nftables.enable = true;
  # NB: stateVersion 23.05 defaults this to true, which would wipe
  # tailscale/netavark tables on reload.
  networking.nftables.flushRuleset = false;

  networking.firewall = {
    # Allow tailscale to connect freely.
    trustedInterfaces = [ "tailscale0" ];
  };

  virtualisation.podman.enable = true;
  hardware.nvidia-container-toolkit.enable = true;

}
