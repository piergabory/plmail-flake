{ overlay }:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkIf;
  cfg = config.services.plmail;
  packages = pkgs.extend overlay;
  runtimeDir = "/run/plmail";
  appDir = "${runtimeDir}/app";
  secretsFile = "${cfg.dataDir}/secrets/generated.env";
  databaseVersion = lib.versions.major (
    if cfg.database.enable then
      config.services.postgresql.package.version
    else
      cfg.database.package.version
  );
  # systemd expands percent specifiers in Environment=, including encoded
  # characters in URLs. Escape them once when generating unit files.
  environment = lib.mapAttrs (_: lib.replaceStrings [ "%" ] [ "%%" ]) (
    {
      APP_ENV = "prod";
      APP_DEBUG = "0";
      APP_VERSION = lib.getVersion cfg.package;
      APP_SECRETS_FILE = secretsFile;
      APP_STORAGE_DIR = "var";
      # DBAL requires a host in the URL; the query parameter replaces it with
      # the Unix socket directory for peer authentication.
      DATABASE_URL = "postgresql://${lib.escapeURL cfg.user}@localhost/${lib.escapeURL cfg.database.name}?host=/run/postgresql&serverVersion=${databaseVersion}&charset=utf8";
      MERCURE_URL = "http://127.0.0.1:${toString cfg.mercurePort}/.well-known/mercure";
      MERCURE_COOKIE_NAME = "mercure_access_token";
    }
    // lib.optionalAttrs ((cfg.package.sourceRevision or null) != null) {
      APP_COMMIT = cfg.package.sourceRevision;
    }
    // cfg.environment
  );
  php = cfg.package.phpPackage;
  envFiles = lib.optional (cfg.secretsFile != null) cfg.secretsFile;
in
{
  imports = [
    ./database.nix
    ./mercure.nix
    ./nginx.nix
  ];
  options.services.plmail = import ./options.nix {
    inherit
      config
      lib
      packages
      pkgs
      ;
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.dataDir && cfg.dataDir != "/";
        message = "services.plmail.dataDir must be an absolute directory other than /.";
      }
      {
        assertion = !cfg.database.enable || cfg.database.name == cfg.user;
        message = "The managed plMail database name must match services.plmail.user.";
      }
      {
        assertion =
          !cfg.database.enable || lib.versionAtLeast config.services.postgresql.package.version "17";
        message = "plMail requires PostgreSQL 17 or later; upgrade PostgreSQL explicitly before enabling it.";
      }
      {
        assertion = cfg.database.enable || cfg.secretsFile != null || cfg.environment ? DATABASE_URL;
        message = "An external plMail database requires DATABASE_URL in services.plmail.secretsFile or environment.";
      }
    ];

    users.users = mkIf (cfg.user == "plmail") {
      plmail = {
        isSystemUser = true;
        group = cfg.group;
      };
    };
    users.groups = mkIf (cfg.group == "plmail") { plmail = { }; };

    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0700 ${cfg.user} ${cfg.group} - -"
      "d ${cfg.dataDir}/var 0700 ${cfg.user} ${cfg.group} - -"
      "d ${cfg.dataDir}/secrets 0700 ${cfg.user} ${cfg.group} - -"
    ];

    systemd.services.plmail-setup = {
      description = "Prepare plMail and migrate its database";
      after = [ "network.target" ] ++ lib.optionals cfg.database.enable [ "postgresql.target" ];
      requires = lib.optionals cfg.database.enable [ "postgresql.target" ];
      before = [
        "phpfpm-plmail.service"
        "plmail-worker.service"
        "plmail-mercure.service"
      ];
      path = [
        php
        pkgs.coreutils
        pkgs.findutils
        pkgs.openssl
      ];
      restartTriggers = [ cfg.package ];
      # var/ is persistent mail storage, but Symfony's compiled container and
      # system cache are specific to the application release. Drop those before
      # migrations so neither the migration command nor the restarted workers
      # can boot against stale metadata. Keep application cache pools intact.
      preStart = ''
        cache=${lib.escapeShellArg "${cfg.dataDir}/var/cache/prod"}
        if [ -d "$cache" ]; then
          find "$cache" -mindepth 1 -maxdepth 1 ! -name pools -exec rm -rf -- {} +
          rm -rf -- "$cache/pools/system"
        fi
      '';
      inherit environment;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = cfg.user;
        Group = cfg.group;
        RuntimeDirectory = "plmail";
        RuntimeDirectoryMode = "0755";
        RuntimeDirectoryPreserve = "yes";
        EnvironmentFile = envFiles;
        UMask = "0077";
      };
      script = ''
        set -eu
        if [ ! -f ${lib.escapeShellArg secretsFile} ]; then
          if [ -e ${lib.escapeShellArg "${cfg.dataDir}/.initialized"} ]; then
            echo "plMail's generated secrets are missing; restore them from backup." >&2
            exit 1
          fi
          umask 077
          temporary=$(mktemp ${lib.escapeShellArg "${cfg.dataDir}/secrets/generated.env.XXXXXXXX"})
          trap 'rm -f "$temporary"' EXIT
          {
            printf 'APP_SECRET=%s\n' "$(openssl rand -hex 32)"
            printf 'APP_ENCRYPTION_KEY=%s\n' "$(openssl rand -base64 32)"
            printf 'MERCURE_JWT_SECRET=%s\n' "$(openssl rand -hex 32)"
          } > "$temporary"
          mv "$temporary" ${lib.escapeShellArg secretsFile}
          trap - EXIT
        fi
        rm -rf ${appDir}
        cp -R ${cfg.package}/share/php/plmail ${appDir}
        chmod -R u+w ${appDir}
        chmod -R a+rX ${appDir}
        rm -rf ${appDir}/var
        ln -s ${lib.escapeShellArg "${cfg.dataDir}/var"} ${appDir}/var
        cd ${appDir}
        php bin/console app:db:wait
        php bin/console app:db:migrate --no-interaction
        php bin/console app:secrets:init
        touch ${lib.escapeShellArg "${cfg.dataDir}/.initialized"}
      '';
    };

    services.phpfpm.pools.plmail = {
      inherit (cfg) user group;
      phpPackage = php;
      phpOptions = {
        "date.timezone" = "UTC";
        "memory_limit" = "2G";
        "upload_max_filesize" = "25M";
        "post_max_size" = "60M";
        "expose_php" = false;
      };
      settings = {
        "listen.owner" = config.services.nginx.user;
        "listen.group" = config.services.nginx.group;
        "listen.mode" = "0660";
        "clear_env" = false;
        "catch_workers_output" = true;
        "pm" = "dynamic";
        "pm.max_children" = 16;
        "pm.start_servers" = 2;
        "pm.min_spare_servers" = 2;
        "pm.max_spare_servers" = 4;
      };
    };
    systemd.services.phpfpm-plmail = {
      requires = [ "plmail-setup.service" ];
      after = [ "plmail-setup.service" ];
      partOf = [ "plmail-setup.service" ];
      restartTriggers = [ cfg.package ];
      inherit environment;
      serviceConfig.EnvironmentFile = envFiles;
    };

    systemd.services.plmail-worker = {
      description = "plMail workers and scheduler";
      wantedBy = [ "multi-user.target" ];
      requires = [ "plmail-setup.service" ];
      after = [
        "plmail-setup.service"
        "network-online.target"
      ];
      partOf = [ "plmail-setup.service" ];
      wants = [ "network-online.target" ];
      restartTriggers = [ cfg.package ];
      path = [
        php
        pkgs.coreutils
        pkgs.gnupg
        cfg.database.package
      ];
      environment = environment // {
        APP_CONTAINER_NAME = "worker";
      };
      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = appDir;
        EnvironmentFile = envFiles;
        ExecStart = "${lib.getExe php} bin/console app:work --without=mercure";
        Restart = "on-failure";
        RestartSec = 5;
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
      };
    };
  };
}
