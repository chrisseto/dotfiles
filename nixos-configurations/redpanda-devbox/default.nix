{ config
, lib
, inputs
, pkgs
, modulesPath
, ezModules
, ...
}:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # Persistent VCS state lives on the /home volume so it survives instance
  # replacement and is covered by the restic backup below. Not under
  # /home/chrisseto: root-owned dirs under a user-owned parent trip systemd's
  # "unsafe path transition" checks.
  vcsStateDir = "/home/vcs";

  # TODO: placeholder; replace with the real hostname. MagicDNS only resolves
  # the bare machine name, so clients need a hosts entry / DNS record pointing
  # this at the devbox's tailnet IP.
  gerritHost = "redpanda-devbox";
in
{
  system.stateVersion = "26.05";

  networking.hostName = lib.mkForce "redpanda-devbox";

  # Prevent virtual networks from breaking IMDS calls.
  networking.dhcpcd.denyInterfaces = [ "veth*" "docker*" "br-*" "podman*" "tailscale*" ];

  imports = [
    "${modulesPath}/virtualisation/amazon-image.nix"
    inputs.quadlet-nix.nixosModules.default
    ezModules.traefik
    ezModules.vcs
  ];

  # Traefik runs on the host and routes to the vcs pod via podman labels.
  # No public firewall ports are opened; access is over the tailnet (below).
  services.traefik = {
    podman.enable = true;
    staticConfigOptions.entryPoints = {
      http.address = ":80";
      gerrit-ssh.address = ":29418";
    };
  };

  services.vcs = {
    enable = true;
    after = [ "home.mount" ];

    # Expects ${vcsStateDir}/glauth/config.cfg; see nixos-modules/vcs/glauth.example.toml.
    ldap.configDir = "${vcsStateDir}/glauth";

    gerrit = {
      enable = true;
      dataDir = "${vcsStateDir}/gerrit";
      canonicalWebUrl = "http://${gerritHost}/";
      labels = {
        "traefik.enable" = "true";

        "traefik.http.services.gerrit.loadbalancer.server.port" = "8080";
        "traefik.http.routers.gerrit-web.rule" = "Host(`${gerritHost}`)";
        "traefik.http.routers.gerrit-web.entrypoints" = "http";
        "traefik.http.routers.gerrit-web.service" = "gerrit";

        # SSH has no SNI, so match everything on the dedicated entrypoint.
        "traefik.tcp.services.gerrit-ssh.loadbalancer.server.port" = "29418";
        "traefik.tcp.routers.gerrit-ssh.rule" = "HostSNI(`*`)";
        "traefik.tcp.routers.gerrit-ssh.entrypoints" = "gerrit-ssh";
        "traefik.tcp.routers.gerrit-ssh.service" = "gerrit-ssh";
      };
    };
  };

  # Disables cloud init, which indicates that bootstrapping succeeded.
  virtualisation.amazon-init.enable = false;

  # Podman stands in for docker: `docker` CLI alias plus /run/docker.sock.
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    dockerSocket.enable = true;
  };

  boot.kernel.sysctl = {
    "fs.aio-max-nr" = 20971520;
  };

  fileSystems."/home" = {
    # Must match device name from the volume attachment resource.
    device = "/dev/sdf";
    fsType = "ext4";
    autoFormat = true;
    autoResize = true;
    options = [ "nofail" ];
  };

  environment.systemPackages = with pkgs; [
    tmux # Required for running daemons easily
    gcc # Required for treesitter builds.
    restic
    unstable.wezterm
  ];

  users.users.chrisseto = {
    shell = pkgs.fish;
    linger = true; # Make the user session linger to keep ledecky running even if the user session is killed.
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "podman" # Access to the (docker-compatible) podman socket.
    ];

    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKn3yk0zGVSxD+S7xjvWD+GNhP938kp21dHgUPNknTN2"
    ];
  };

  security.sudo.wheelNeedsPassword = false;

  # SSH Access without needing ingress.
  services.amazon-ssm-agent.enable = true;

  # Join the tailnet (one-time: `sudo tailscale up`). Everything arriving over
  # tailscale0 is trusted, which exposes traefik (:80, :29418) to the tailnet
  # only.
  services.tailscale.enable = true;
  networking.firewall = {
    trustedInterfaces = [ "tailscale0" ];
    allowedUDPPorts = [ config.services.tailscale.port ];
  };

  services.openssh = {
    enable = true;

    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = lib.mkForce "no";
      AcceptEnv = [ "TERM_PROGRAM" "TERM_PROGRAM_VERSION" "COLORTERM" "WEZTERM_*" ];
    };
  };

  # Populates /bin and /usr/bin from the requesting process's PATH, for tools
  # that hardcode FHS paths. Bazel's linux-sandbox startup probe runs a literal
  # /bin/true; without it bazel silently falls back to processwrapper-sandbox.
  # The fallback covers callers whose PATH doesn't include coreutils.
  services.envfs = {
    enable = true;
    extraFallbackPathCommands = ''
      ln -s ${pkgs.coreutils}/bin/true $out/true
    '';
  };

  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      # Add any missing dynamic libraries for unpackaged programs
      # here, NOT in environment.systemPackages
    ];
  };

  nix.settings = {
    trusted-users = [
      "root"
      "@wheel"
    ];
    max-jobs = "auto";
    # Prebuilt llm-agents packages (claude-code is unfree, so absent from cache.nixos.org).
    extra-substituters = [ "https://cache.numtide.com" ];
    extra-trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];
  };

  # It is a build box on a finite root volume; keep the store from filling it.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  nix.optimise.automatic = true;

  nixpkgs.hostPlatform = "aarch64-linux";

  systemd.services.seed-dotfiles =
    let user = "chrisseto"; in
    {
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      unitConfig = {
        RequiresMountsFor = "/home/chrisseto";
        ConditionPathExists = "!/home/chrisseto/.nixpkgs/.git";
      };

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        # network-online.target is not a strong guarantee; retry a few times
        # rather than waiting for a reboot.
        Restart = "on-failure";
        RestartSec = "10s";

        User = user;
        Group = "users";

        # Ensures /home/chrisseto exists.
        ExecStartPre = "+${pkgs.coreutils}/bin/install -d -m 0700 -o ${user} -g users /home/${user}";
      };

      path = with pkgs; [
        git
        openssh
      ];

      script = ''
        git clone --branch master https://github.com/chrisseto/dotfiles.git /home/${user}/.nixpkgs
        git -C /home/${user}/.nixpkgs remote set-url origin git@github.com:chrisseto/dotfiles.git
      '';

    };

  # Hourly (and pre-shutdown) restic backups of $HOME and the vcs state to a
  # rest-server on localhost:4242, which is expected to be tunneled in (e.g.
  # ssh -R). If nothing is listening, the backup is skipped rather than failed.
  # From host, run: rest-server --listen localhost:5432 --no-auth --append-only --path ./devbox-backup/
  systemd.services.restic-backup = {
    description = "restic backup of /home/chrisseto and ${vcsStateDir} to localhost:4242";
    unitConfig = {
      # restic-backup-shutdown starts this unit during shutdown. The default
      # Conflicts=shutdown.target would make that start job fail, and any
      # After= on units that are stopping (network, home.mount, ...) would
      # deadlock: a stop job always runs before an ordered start job.
      DefaultDependencies = false;
      # Stands in for RequiresMountsFor, which would add an After=.
      ConditionPathIsMountPoint = "/home";
    };
    serviceConfig = {
      Type = "oneshot";
      CacheDirectory = "restic";
      Nice = 19;
      IOSchedulingClass = "idle";
      ExecStart = lib.getExe (pkgs.writeShellApplication {
        name = "restic-backup-localhost-4242";
        runtimeInputs = [ pkgs.restic ];
        text = ''
          export RESTIC_REPOSITORY=rest:http://localhost:4242/
          export RESTIC_CACHE_DIR=/var/cache/restic

          if ! (exec 3<>/dev/tcp/localhost/4242) 2>/dev/null; then
            echo "Nothing listening on localhost:4242; skipping backup."
            exit 0
          fi

          if ! restic cat config --insecure-no-password >/dev/null 2>&1; then
            restic init --insecure-no-password
          fi

          restic backup \
            --insecure-no-password \
            --one-file-system \
            --exclude-caches \
            --exclude-file=${pkgs.writeText "restic-excludes" ''
              /home/chrisseto/.pi
              /home/chrisseto/.cache
              /home/chrisseto/.local
              /home/chrisseto/.cargo/registry
              /home/chrisseto/go/pkg/mod
              ${vcsStateDir}/gerrit/cache
              ${vcsStateDir}/gerrit/index
              node_modules
              .direnv
              .build
              bazel-*
            ''} \
            /home \
            ${vcsStateDir}
        '';
      });
    };
  };

  systemd.timers.restic-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };

  # Idles from boot; on shutdown its ExecStop starts restic-backup.service and
  # blocks until it finishes (or joins an hourly run already in progress).
  # Ordering after network/sshd/home means this is stopped before they are.
  # sshd.service only covers the listener, though: each SSH connection
  # (including the ssh -R tunnel carrying localhost:4242) lives in its own
  # logind session-N.scope, which is stopped in parallel with everything
  # else. The session-.scope drop-in below orders those scopes after this
  # unit, so open connections are only torn down once the backup finishes.
  # Ordering before gerrit/glauth means they are stopped (quiescing their
  # on-disk state under ${vcsStateDir}) before this one, so the shutdown
  # backup sees a consistent snapshot.
  systemd.services.restic-backup-shutdown = {
    description = "Run restic-backup.service before shutdown";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" "network.target" "sshd.service" ];
    before = [ "gerrit.service" "glauth.service" ];
    unitConfig.RequiresMountsFor = "/home/chrisseto";
    # Don't kick off a backup on every nixos-rebuild switch.
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/true";
      ExecStop = "${config.systemd.package}/bin/systemctl start restic-backup.service";
      TimeoutStopSec = "30min";
    };
  };

  # Prefix drop-in applied to every (transient) logind session-N.scope.
  # Ordering is reversed at shutdown, so After= here means sessions are
  # stopped only after restic-backup-shutdown.service's ExecStop returns.
  # At boot the oneshot ExecStart is just `true`, so logins aren't delayed.
  systemd.units."session-.scope" = {
    overrideStrategy = "asDropin";
    text = ''
      [Unit]
      After=restic-backup-shutdown.service
    '';
  };
}
