{ config
, lib
, pkgs
, inputs
, modulesPath
, ezModules
, ...
}: {
  imports = [
    ezModules.nas
    ezModules.vcs
    # ezModules.logseq
    inputs.microvm.nixosModules.host
    inputs.quadlet-nix.nixosModules.default
    inputs.nixos-apple-silicon.nixosModules.apple-silicon-support
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # Diable firmware extract for now.
  # hardware.asahi.peripheralFirmwareDirectory = ./firmware;
  hardware.asahi.enable = true;
  hardware.asahi.extractPeripheralFirmware = false;

  # Support for vulkan drivers.
  hardware.graphics.enable = true;

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.configurationLimit = 3;
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.graceful = true;
  boot.loader.efi.canTouchEfiVariables = false;
  boot.extraModulePackages = [ ];
  boot.initrd.availableKernelModules = [ "xhci_pci" "usbhid" "usb_storage" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ ];
  boot.supportedFilesystems = [ "btrfs" ];

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/6d9eaaef-4ec3-491f-bccb-48a2d5c6e110";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/610E-1AFD";
    fsType = "vfat";
  };

  swapDevices = [ ];

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;

  networking.useNetworkd = true;

  networking.nftables.enable = true;
  # NB: stateVersion 23.05 defaults this to true, which would wipe
  # tailscale/netavark tables on reload.
  networking.nftables.flushRuleset = false;

  systemd.network.netdevs."20-microbr".netdevConfig = {
    Kind = "bridge";
    Name = "microbr";
  };
  systemd.network.networks."20-microbr" = {
    matchConfig.Name = "microbr";
    addresses = [{ Address = "10.100.0.1/24"; }];
    networkConfig.ConfigureWithoutCarrier = true;
  };
  systemd.network.networks."21-microvm-tap" = {
    matchConfig.Name = "vm-*";
    networkConfig.Bridge = "microbr";
  };

  networking.nat = {
    enable = true;
    internalInterfaces = [ "microbr" ];
    externalInterface = "end0";
  };

  # MicroVMs get internet only: no LAN, no tailnet via host routing.
  networking.nftables.tables.microvm = {
    family = "inet";
    content = ''
      chain forward {
        type filter hook forward priority filter; policy accept;
        iifname "microbr" ip daddr { 192.168.0.0/16, 100.64.0.0/10 } drop
        iifname "microbr" ip6 daddr { fd00::/8, fd7a:115c:a1e0::/48 } drop
      }
    '';
  };

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
  powerManagement.cpuFreqGovernor = lib.mkDefault "ondemand";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It’s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.05"; # Did you read the comment?

  environment.systemPackages = with pkgs; [
    bash
    btrfs-progs
    fish
    gcc
    gccStdenv
    git
    smartmontools
    vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
    wezterm
    wget
    zfs
    zsh
  ];

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  services.traefik = {
    staticConfigOptions = {
      entrypoints.tcp.address = ":29418";
    };
  };

  services.vcs = {
    enable = true;
    after = [ "external.mount" ];

    ldap = { };

    forgejo = {
      enable = true;
      dataDir = "/var/lib/forgejo";
      rootUrl = "http://git.home.seto.xyz";
      labels = {
        "traefik.enable" = "true";
        "traefik.http.services.forgejo.loadbalancer.server.port" = "3000";
        "traefik.http.routers.forgejo.rule" = "Host(`git.home.seto.xyz`)";
        "traefik.http.routers.forgejo.entrypoints" = "http";
        "traefik.http.routers.forgejo.service" = "forgejo";
      };
    };

    gerrit = {
      enable = true;
      dataDir = "/var/lib/gerrit";
      # TODO https
      canonicalWebUrl = "http://gerrit.home.seto.xyz";
      labels = {
        "traefik.enable" = "true";
        "traefik.http.services.gerrit.loadbalancer.server.port" = "8080";
        "traefik.tcp.services.gerrit-ssh.loadbalancer.server.port" = "29418";

        # SSH Access: No SNI available over SSH, HostSNI is effectively "true".
        "traefik.tcp.routers.gerrit-ssh.rule" = "HostSNI(`*`)";
        "traefik.tcp.routers.gerrit-ssh.entrypoints" = "tcp";
        "traefik.tcp.routers.gerrit-ssh.service" = "gerrit-ssh";

        # Web Access: Traefik performs basic auth.
        "traefik.http.routers.gerrit-web.rule" = "Host(`gerrit.home.seto.xyz`)";
        "traefik.http.routers.gerrit-web.entrypoints" = "http";
        "traefik.http.routers.gerrit-web.service" = "gerrit";
      };
    };

  };

  microvm.vms = {
    agent-sandbox = {
      flake = inputs.self;
      restartIfChanged = true;
      # updateFlake = "git+file:///home/chrisseto/.nixpkgs";
    };
  };

  # services.logseq-sync = {
  #   enable = true;
  #   persistencePath = "/external/logseq/";
  # };

  security.sudo.extraRules = [{
    users = [ "chrisseto" ];
    commands = [
      { command = "ALL"; options = [ "NOPASSWD" ]; }
    ];
  }];

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.chrisseto = {
    isNormalUser = true;
    home = "/home/chrisseto";
    hashedPassword = "$6$PK.EJqps/uhJSWsM$S1HGVnVQCVIlf.xYNeHjuot2YEzjv4Xy/PLlnyBUxrXo6d/lkxsujjgt7sSnnZ5v8F/eeP.CNMOgGsTL2IN8w0";
    extraGroups = [ "wheel" "nasdaemons" ]; # Enable ‘sudo’ for the user.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIClQd+Mx8j4tLqk/a2s705FlLPfEbXbXpMeUCcuwDqZ8"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKn3yk0zGVSxD+S7xjvWD+GNhP938kp21dHgUPNknTN2"
    ];
  };
}
