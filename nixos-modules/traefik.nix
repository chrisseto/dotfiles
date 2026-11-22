{ config, lib, ... }:
let
  cfg = config.services.traefik.podman;
in
{
  options.services.traefik.podman = {
    enable = lib.mkEnableOption ''
      discovery of podman containers via `traefik.*` labels. Traefik's docker
      provider talks to podman's docker-compatible API socket. Containers must
      opt in with the `traefik.enable=true` label
    '';

    socket = lib.mkOption {
      type = lib.types.str;
      default = "/run/podman/podman.sock";
      description = "Path to the (rootful) podman API socket.";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.podman.enable = true;

    services.traefik = {
      enable = true;
      staticConfigOptions.providers.docker = {
        endpoint = "unix://${cfg.socket}";
        exposedByDefault = false;
      };
    };

    # Traefik runs on the host and dials the containers' bridge IPs directly,
    # so containers don't need to publish any ports. It only needs access to
    # the API socket, which is owned by the `podman` group.
    systemd.services.traefik = {
      wants = [ "podman.socket" ];
      after = [ "podman.socket" ];
      serviceConfig.SupplementaryGroups = [ "podman" ];
    };
  };
}
