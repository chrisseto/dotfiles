{ config, lib, ... }:
let
  cfg = config.services.vcs;

  # Site directories persisted on the host. plugins/ and lib/ are deliberately
  # left in the image so they track the image version on upgrade.
  # See https://github.com/GerritCodeReview/docker-gerrit
  stateDirs = [ "etc" "git" "index" "cache" "db" "data" "logs" ];

  listenScheme = if lib.hasPrefix "https://" cfg.gerrit.canonicalWebUrl then "proxy-https" else "proxy-http";

  unitDeps = [ "systemd-tmpfiles-setup.service" ] ++ cfg.after;
in
{
  options.services.vcs = {
    enable = lib.mkEnableOption ''
      a version control stack (Gerrit + Forgejo + glauth LDAP) in a podman
      quadlet pod.
      Containers carry traefik labels and publish no ports; it requires
      `services.traefik.podman` (see ./traefik.nix)
    '';

    after = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "external.mount" ];
      description = "Extra units (e.g. mounts backing the data dirs) the containers require and start after.";
    };

    gerrit = {
      enable = lib.mkEnableOption "the Gerrit container";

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

      canonicalWebUrl = lib.mkOption {
        type = lib.types.str;
        example = "https://gerrit.example.com/";
        description = "Value written to gerrit.canonicalWebUrl on every start.";
      };

      environment = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = { JAVA_OPTS = "-Xmx2g"; };
        description = "Extra environment variables passed to the Gerrit container.";
      };

      labels = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = { "traefik.enable" = "true"; };
        description = "Extra labels applied to the Gerrit container.";
      };
    };

    ldap = {
      image = lib.mkOption {
        type = lib.types.str;
        default = "docker.io/glauth/glauth:latest";
        description = "Fully qualified glauth container image reference.";
      };

      configDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/glauth";
        description = "Host directory bind-mounted to /app/config/; expected to contain config.cfg.";
      };

      labels = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = { "traefik.enable" = "true"; };
        description = "Extra labels applied to the glauth container.";
      };
    };

    forgejo = {
      enable = lib.mkEnableOption "the Forgejo container";

      image = lib.mkOption {
        type = lib.types.str;
        default = "codeberg.org/forgejo/forgejo:17.0.2-rootless";
        description = "Fully qualified Forgejo container image reference.";
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/forgejo";
        description = "Host directory holding Forgejo's persistent state (bind-mounted to /data).";
      };

      rootUrl = lib.mkOption {
        type = lib.types.str;
        example = "https://forgejo.example.com/";
        description = "Public URL of the web UI (server.ROOT_URL).";
      };

      environment = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = { FORGEJO__service__DISABLE_REGISTRATION = "true"; };
        description = ''
          Extra environment variables passed to the Forgejo container.
          `FORGEJO__<section>__<KEY>` variables are written into app.ini.
        '';
      };

      labels = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example = { "traefik.enable" = "true"; };
        description = "Extra labels applied to the Forgejo container.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      assertions = [{
        assertion = config.services.traefik.podman.enable or false;
        message = "services.vcs requires services.traefik.podman.enable (nixos-modules/traefik.nix).";
      }];

      # Podman refuses to start a container whose bind-mount sources don't
      # exist, so create them here. Owner is left unset so tmpfiles doesn't
      # fight podman's `:U` chown or the image's own entrypoint.
      systemd.tmpfiles.rules = [ "d ${cfg.ldap.configDir} 0750 - - - -" ];

      # UserNS=auto allocates host UID ranges from the `containers` entry in
      # /etc/sub{u,g}id. Give it the upper half of the 32-bit UID space so it
      # can never overlap real users.
      users.groups.containers = { };
      users.users.containers = {
        isSystemUser = true;
        group = "containers";
        subUidRanges = [{ startUid = 2147483647; count = 2147483648; }];
        subGidRanges = [{ startGid = 2147483647; count = 2147483648; }];
      };

      virtualisation.quadlet = {
        enable = true;

        # Shared network namespace for gerrit + forgejo + glauth. Containers
        # must not collide on ports: gerrit 8080/29418, forgejo 3000/22,
        # glauth 3893/5555.
        # Containers join the pod's user namespace, so it's set here rather
        # than per container. Container UIDs map to an unused host range, so
        # `:U` chowns to that range instead of real host UIDs.
        pods.vcs.podConfig = {
          PodName = "vcs";
          UserNS = "auto:size=65536";
        };

        images.glauth.imageConfig = {
          Image = cfg.ldap.image;
          ImageTag = cfg.ldap.image;
        };

        # LDAP server; reachable at localhost:3893 from within the pod.
        containers.glauth = {
          autoStart = true;

          containerConfig = {
            Pod = "vcs.pod";
            Image = "glauth.image";
            ContainerName = "glauth";
            Label = cfg.ldap.labels;
            Volume = [ "${cfg.ldap.configDir}:/app/config/:U" ];
          };

          unitConfig = {
            After = unitDeps;
            Requires = unitDeps;
          };

          serviceConfig.Restart = "on-failure";
        };
      };
    }

    (lib.mkIf cfg.gerrit.enable {
      systemd.tmpfiles.rules =
        [ "d ${cfg.gerrit.dataDir} 0750 - - - -" ]
        ++ map (d: "d ${cfg.gerrit.dataDir}/${d} 0750 - - - -") stateDirs;

      virtualisation.quadlet = {
        images.gerrit.imageConfig = {
          Image = cfg.gerrit.image;
          ImageTag = cfg.gerrit.image;
        };

        containers.gerrit = {
          autoStart = true;

          containerConfig = {
            Pod = "vcs.pod";
            Image = "gerrit.image";
            ContainerName = "gerrit";
            # The upstream entrypoint runs `gerrit init` when All-Projects.git
            # is missing, then sets canonicalWebUrl / httpd.listenUrl from env.
            Environment = {
              CANONICAL_WEB_URL = cfg.gerrit.canonicalWebUrl;
              # Trust X-Forwarded-* from traefik.
              HTTPD_LISTEN_URL = "${listenScheme}://*:8080/";
            } // cfg.gerrit.environment;
            Label = cfg.gerrit.labels;
            # :U chowns to the image's `gerrit` user, whatever UID it has.
            Volume = map (d: "${cfg.gerrit.dataDir}/${d}:/var/gerrit/${d}:U") stateDirs;
          };

          unitConfig = {
            After = unitDeps;
            Requires = unitDeps;
          };

          serviceConfig = {
            Restart = "on-failure";
            # First boot runs `gerrit init` + reindex, which can be slow.
            TimeoutStartSec = 900;
          };
        };
      };
    })

    (lib.mkIf cfg.forgejo.enable {
      systemd.tmpfiles.rules = [ "d ${cfg.forgejo.dataDir} 0750 - - - -" ];

      virtualisation.quadlet = {
        images.forgejo.imageConfig = {
          Image = cfg.forgejo.image;
          ImageTag = cfg.forgejo.image;
        };

        containers.forgejo = {
          autoStart = true;

          containerConfig = {
            Pod = "vcs.pod";
            Image = "forgejo.image";
            ContainerName = "forgejo";
            Environment = {
              USER_UID = 1000;
              USER_GID = 1000;
              FORGEJO__server__ROOT_URL = cfg.forgejo.rootUrl;
              FORGEJO__server__HTTP_PORT = "3000";
              FORGEJO__server__SSH_PORT = "22";
              FORGEJO__repository__ENABLE_PUSH_CREATE_ORG = "true";
              FORGEJO__repository__DISABLED_REPO_UNITS = "repo.pulls,repo.packages,repo.actions";
            } // cfg.forgejo.environment;
            Label = cfg.forgejo.labels;
            Volume = [ "${cfg.forgejo.dataDir}:/var/lib/gitea:U" ];
          };

          unitConfig = {
            After = unitDeps;
            Requires = unitDeps;
          };

          serviceConfig.Restart = "on-failure";
        };
      };
    })
  ]);
}
