{
  config,
  lib,
  packages,
  pkgs,
}:

let
  inherit (lib) mkEnableOption mkOption types;
  cfg = config.services.plmail;
in
{
  enable = mkEnableOption "plMail";

  package = mkOption {
    type = types.package;
    default = packages.plmail;
    defaultText = lib.literalExpression "plmail-flake.packages.\${pkgs.system}.plmail";
    description = "The plMail application package.";
  };

  mercurePackage = mkOption {
    type = types.package;
    default = packages.plmail-mercure;
    defaultText = lib.literalExpression "plmail-flake.packages.\${pkgs.system}.plmail-mercure";
    description = "Mercure hub package; plMail requires Mercure 1.x.";
  };

  dataDir = mkOption {
    type = types.str;
    default = "/var/lib/plmail";
    description = "Persistent directory for plMail's secrets and stored mail.";
  };

  user = mkOption {
    type = types.str;
    default = "plmail";
    description = "User account under which plMail runs.";
  };

  group = mkOption {
    type = types.str;
    default = "plmail";
    description = "Group under which plMail runs.";
  };

  host = mkOption {
    type = types.str;
    default = "127.0.0.1";
    description = "Address on which the HTTP server listens.";
  };

  port = mkOption {
    type = types.port;
    default = 8080;
    description = "HTTP port for plMail. Use a TLS reverse proxy for remote access.";
  };

  virtualHost = mkOption {
    type = types.str;
    default = "plmail";
    example = "mail.example.org";
    description = "nginx virtual host name. Set this to the Host header sent by your reverse proxy.";
  };

  mercurePort = mkOption {
    type = types.port;
    default = 3000;
    description = "Loopback-only port used by the Mercure hub.";
  };

  openFirewall = mkEnableOption "opening the plMail HTTP port in the firewall";

  environment = mkOption {
    type = types.attrsOf types.str;
    default = { };
    description = "Non-secret environment variables passed to the application. Values are world-readable in the Nix store.";
  };

  secretsFile = mkOption {
    type = types.nullOr types.str;
    default = null;
    example = "/run/secrets/plmail.env";
    description = "Optional systemd environment file for operator-managed secrets. Do not use a Nix path literal.";
  };

  database = {
    enable = mkEnableOption "a local PostgreSQL database for plMail" // {
      default = true;
    };
    name = mkOption {
      type = types.str;
      default = cfg.user;
      defaultText = lib.literalExpression "config.services.plmail.user";
      description = "Local PostgreSQL database name; must match the service user when automatically managed.";
    };
    package = mkOption {
      type = types.package;
      default = if cfg.database.enable then config.services.postgresql.package else pkgs.postgresql_18;
      defaultText = lib.literalExpression ''
        if config.services.plmail.database.enable then config.services.postgresql.package else pkgs.postgresql_18
      '';
      description = "PostgreSQL client tools used for plMail's database backups. Select a version at least as new as the database server.";
    };
  };
}
