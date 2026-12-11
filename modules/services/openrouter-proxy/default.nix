# Set up a Caddy proxy to broker access to OpenRouter
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.openrouter-proxy;
in
{
  options.services.openrouter-proxy = {
    enable = lib.mkEnableOption "Caddy proxy to broker access to OpenRouter";
    accessGroup = lib.mkOption {
      type = lib.types.str;
      default = "openrouter-proxy";
      description = "The group that mediates access to the brokered socket.";
    };
    tokenFile = lib.mkOption {
      type = lib.types.path;
      description = "The path to a secrets file containing the OpenRouter API key. This should be populated via an Age / SOPS secret, ideally.";
      example = "/var/run/secrets/openrouter-key";
    };
  };

  config = lib.mkIf cfg.enable {
    # Group that mediates access to the OpenRouter socket
    users.groups."${cfg.accessGroup}" = { };
    # Need to grant access to directory containing the socket
    systemd.tmpfiles.rules = [
      "d /run/openrouter-proxy 2750 caddy ${cfg.accessGroup} -"
      "Z /run/openrouter-proxy 2750 caddy ${cfg.accessGroup} -"
    ];

    services.caddy = {
      enable = true;
      # Disable automatic HTTPS since we only serve internal HTTP over a Unix socket
      globalConfig = ''
        auto_https off
      '';

      # Caddy binds to the socket passed into it by Systemd, not the real path
      virtualHosts."http://".extraConfig = ''
        bind unix//run/openrouter-proxy/proxy.sock|0660

        @allowed {
          path /api/v1/chat/completions /api/v1/completions /api/v1/responses /api/v1/models
        }
        handle @allowed {
          reverse_proxy https://openrouter.ai {
            header_up Host openrouter.ai
            header_up Authorization "Bearer {$OPENROUTER_API_KEY}"
          }
        }
        # Reject everything else (e.g., /api/v1/auth/key, /api/v1/credits, /api/v1/keys)
        handle {
          respond "Forbidden endpoint: Only discovery and inference endpoints are supported by this proxy" 403
        }
      '';
    };

    # Have systemd inject secret into an env file at runtime so that the secret
    # never ends up in plaintext in my Nix store.
    systemd.services.caddy = {
      path = [ pkgs.coreutils ];
      serviceConfig = {
        RuntimeDirectory = "caddy";
        LoadCredential = "openrouter_key:${cfg.tokenFile}";
        EnvironmentFile = "-/run/caddy/openrouter.env";
      };
      preStart = ''
        install -d -m 0750 /run/caddy
        install -m 0600 /dev/null /run/caddy/openrouter.env
        printf 'OPENROUTER_API_KEY=%s\n' "$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/openrouter_key")" > /run/caddy/openrouter.env
      '';
    };
  };
}
