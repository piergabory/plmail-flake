{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.plmail;
  hubConfig = pkgs.writeText "plmail-mercure.Caddyfile" ''
    {
      admin off
      grace_period 5s
    }
    http://127.0.0.1:${toString cfg.mercurePort} {
      bind 127.0.0.1
      mercure {
        issuer https://plmail.invalid/.well-known/mercure {
          publisher {
            jwt {env.MERCURE_JWT_SECRET}
          }
          subscriber {
            jwt {env.MERCURE_JWT_SECRET}
          }
        }
        resource_identifier https://plmail.invalid/.well-known/mercure
        cookie_name mercure_access_token
      }
    }
  '';
in
{
  config = lib.mkIf cfg.enable {
    systemd.services.plmail-mercure = {
      description = "plMail Mercure hub";
      wantedBy = [ "multi-user.target" ];
      requires = [ "plmail-setup.service" ];
      after = [ "plmail-setup.service" ];
      partOf = [ "plmail-setup.service" ];
      environment = {
        XDG_DATA_HOME = "${cfg.dataDir}/mercure/data";
        XDG_CONFIG_HOME = "${cfg.dataDir}/mercure/config";
      };
      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        EnvironmentFile = [
          "${cfg.dataDir}/secrets/generated.env"
        ]
        ++ lib.optional (cfg.secretsFile != null) cfg.secretsFile;
        ExecStart = "${lib.getExe cfg.mercurePackage} run --config ${hubConfig} --adapter caddyfile";
        Restart = "on-failure";
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
      };
    };
  };
}
