{ config, lib, ... }:
{
  options.services.logseq-sync = {
    enable = lib.mkEnableOption "logseq sync worker";

    persistencePath = lib.mkOption {
      type = lib.types.str;
    };
  };

  config =
    let cfg = config.services.logseq-sync; in
    lib.mkIf cfg.enable
      {
        # TODO assertions on path.

        virtualisation.quadlet = {
          enable = true;

          images = {
            # Ensure the image is pulled into our cache.
            logseq-sync-worker = {
              imageConfig.Image = "ghcr.io/yshalsager/logseq-selfhost-sync-worker";
              imageConfig.ImageTag = "ghcr.io/yshalsager/logseq-selfhost-sync-worker:latest";
            };
          };

          containers = {
            logseq-sync-worker = {
              containerConfig = {
                Image = "logseq-sync-worker.image";
                ContainerName = "logseq-sync-worker";
                Environment = {

                  COGNITO_ISSUER = "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_dtagLnju8";
                  COGNITO_CLIENT_ID = "69cs1lgme7p8kbgld8n5kseii6";
                  COGNITO_JWKS_URL = "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_dtagLnju8/.well-known/jwks.json";
                  #   COGNITO_CLIENT_IDS: ${COGNITO_CLIENT_IDS:-}
                  #   OPENAI_APPS_CHALLENGE: ${OPENAI_APPS_CHALLENGE:-}
                  #   DB_SYNC_ADMIN_TOKEN: ${DB_SYNC_ADMIN_TOKEN:-}
                  WRANGLER_LOG = "info";

                  #   COGNITO_ISSUER: ${COGNITO_ISSUER:-https://cognito-idp.us-east-1.amazonaws.com/us-east-1_dtagLnju8}
                  #   COGNITO_CLIENT_ID: ${COGNITO_CLIENT_ID:-69cs1lgme7p8kbgld8n5kseii6}
                  #   COGNITO_JWKS_URL: ${COGNITO_JWKS_URL:-https://cognito-idp.us-east-1.amazonaws.com/us-east-1_dtagLnju8/.well-known/jwks.json}
                  #   COGNITO_CLIENT_IDS: ${COGNITO_CLIENT_IDS:-}
                  #   OPENAI_APPS_CHALLENGE: ${OPENAI_APPS_CHALLENGE:-}
                  #   DB_SYNC_ADMIN_TOKEN: ${DB_SYNC_ADMIN_TOKEN:-}
                  #   WRANGLER_LOG: ${WRANGLER_LOG:-info}
                };
                NoNewPrivileges = true;
                DropCapability = "ALL";
                ReadOnly = true;
                PublishPort = [ "8787:8787" ];
                Volume = "${cfg.persistencePath}:/data";
                Mount = [
                  "type=tmpfs,destination=/tmp"
                  "type=tmpfs,destination=/app/worker/.wrangler/tmp,tmpfs-mode=777"
                  "type=tmpfs,destination=/app/worker/node_modules/.mf,tmpfs-mode=777"
                ];
              };
            };

          };
        };
      };
}
