{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.plmail;
  postgresSetup = pkgs.writeShellScript "plmail-postgresql-setup" ''
    exec ${lib.getExe' config.services.postgresql.package "psql"} \
      --set=ON_ERROR_STOP=1 \
      --dbname=${lib.escapeShellArg cfg.database.name} \
      --file=${pkgs.writeText "plmail-postgresql-setup.sql" ''
        SELECT EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'vector') AS plmail_vector_available \gset
        \if :plmail_vector_available
        CREATE EXTENSION IF NOT EXISTS vector;
        \endif
      ''}
  '';
in
{
  config = lib.mkIf (cfg.enable && cfg.database.enable) {
    services.postgresql = {
      enable = true;
      ensureDatabases = [ cfg.database.name ];
      ensureUsers = [
        {
          name = cfg.user;
          ensureDBOwnership = true;
        }
      ];
    };

    # Migrations use pgvector if available, but creating it requires a superuser.
    systemd.services.postgresql-setup.serviceConfig.ExecStartPost = [ postgresSetup ];
  };
}
