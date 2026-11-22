{ config, lib, ... }:
let
  cfg = config.services.gerrit;

  # Site directories persisted on the host. plugins/ and lib/ are deliberately
  # left in the image so they track the image version on upgrade.
  # See https://github.com/GerritCodeReview/docker-gerrit
  stateDirs = [ "etc" "git" "index" "cache" "db" "data" "logs" ];

  listenScheme = if lib.hasPrefix "https://" cfg.canonicalWebUrl then "proxy-https" else "proxy-http";
in
{
  # nixpkgs ships its own (non-container) services.gerrit; replace it.
  disabledModules = [ "services/web-apps/gerrit.nix" ];

  options.services.gerrit = {
    enable = lib.mkEnableOption ''
      Gerrit Code Review in a podman quadlet. The container carries traefik
      labels and publishes no ports; it requires `services.traefik.podman`
      (see ./traefik.nix)
    '';

    image = lib.mkOption {
      type = lib.types.str;
      default = "docker.io/gerritcodereview/gerrit:3.15.0-2";
      description = "Fully qualified Gerrit container image reference.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/gerrit";
      description = "Host directory holding Gerrit's persistent state (bind-mounted into /var/gerrit/*).";
    };

    hostName = lib.mkOption {
      type = lib.types.str;
      example = "gerrit.home.seto.xyz";
      description = "Host name traefik routes to Gerrit.";
    };

    canonicalWebUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://${cfg.hostName}/";
      defaultText = lib.literalExpression ''"http://''${config.services.gerrit.hostName}/"'';
      description = "Value written to gerrit.canonicalWebUrl on every start.";
    };

    entryPoint = lib.mkOption {
      type = lib.types.str;
      default = "http";
      description = "Traefik entrypoint serving Gerrit's web UI.";
    };

    sshEntryPoint = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "gerrit-ssh";
      description = ''
        Traefik entrypoint whose TCP traffic is forwarded to Gerrit's SSH
        daemon. It must be dedicated to Gerrit, as plain TCP can't be routed
        by host name. The entrypoint itself must be defined in
        `services.traefik.staticConfigOptions.entryPoints`. null leaves SSH
        unexposed.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = { JAVA_OPTS = "-Xmx2g"; };
      description = "Extra environment variables passed to the container.";
    };

    after = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "external.mount" ];
      description = "Extra units (e.g. mounts backing dataDir) the container requires and starts after.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.services.traefik.podman.enable or false;
      message = "services.gerrit requires services.traefik.podman.enable (nixos-modules/traefik.nix).";
    }];

    # Podman refuses to start a container whose bind-mount sources don't
    # exist, so create them here. Ownership is handled by podman via the `:U`
    # volume flag (no need to know the UID the deb package gave `gerrit` in
    # the image), so owner is left unset to stop tmpfiles from resetting it.
    systemd.tmpfiles.rules =
      [ "d ${cfg.dataDir} 0750 - - - -" ]
      ++ map (d: "d ${cfg.dataDir}/${d} 0750 - - - -") stateDirs;

    virtualisation.quadlet = {
      enable = true;

      images.gerrit.imageConfig = {
        Image = cfg.image;
        ImageTag = cfg.image;
      };

      containers.gerrit = {
        autoStart = true;

        containerConfig = {
          Image = "gerrit.image";
          ContainerName = "gerrit";
          # The upstream entrypoint runs `gerrit init` when All-Projects.git
          # is missing, then sets canonicalWebUrl / httpd.listenUrl from env.
          Environment = {
            CANONICAL_WEB_URL = cfg.canonicalWebUrl;
            # Trust X-Forwarded-* from traefik.
            HTTPD_LISTEN_URL = "${listenScheme}://*:8080/";
          } // cfg.environment;
          Label = {
            "traefik.enable" = "true";
            "traefik.http.routers.gerrit.rule" = "Host(`${cfg.hostName}`)";
            "traefik.http.routers.gerrit.entrypoints" = cfg.entryPoint;
            "traefik.http.routers.gerrit.service" = "gerrit";
            "traefik.http.services.gerrit.loadbalancer.server.port" = "8080";
          } // lib.optionalAttrs (cfg.sshEntryPoint != null) {
            # Plain TCP (not TLS) can only be matched with HostSNI(`*`), hence
            # the dedicated entrypoint.
            "traefik.tcp.routers.gerrit-ssh.rule" = "HostSNI(`*`)";
            "traefik.tcp.routers.gerrit-ssh.entrypoints" = cfg.sshEntryPoint;
            "traefik.tcp.routers.gerrit-ssh.service" = "gerrit-ssh";
            "traefik.tcp.services.gerrit-ssh.loadbalancer.server.port" = "29418";
          };
          Volume = map (d: "${cfg.dataDir}/${d}:/var/gerrit/${d}:U") stateDirs;
        };

        unitConfig = {
          After = [ "systemd-tmpfiles-setup.service" ] ++ cfg.after;
          Requires = [ "systemd-tmpfiles-setup.service" ] ++ cfg.after;
        };

        serviceConfig = {
          Restart = "on-failure";
          # First boot runs `gerrit init` + reindex, which can be slow.
          TimeoutStartSec = 900;
        };
      };
    };
  };
}
