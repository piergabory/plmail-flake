{ config, lib, ... }:

let
  cfg = config.services.plmail;
in
{
  config = lib.mkIf cfg.enable {
    services.nginx = {
      enable = true;
      virtualHosts.${cfg.virtualHost} = {
        listen = [
          {
            addr = cfg.host;
            port = cfg.port;
          }
        ];
        root = "/run/plmail/app/public";
        locations = {
          "/".tryFiles = "$uri /index.php$is_args$args";
          "^~ /.well-known/mercure" = {
            proxyPass = "http://127.0.0.1:${toString cfg.mercurePort}";
            extraConfig = ''
              proxy_http_version 1.1;
              proxy_set_header Host $host;
              proxy_set_header Connection "";
              proxy_buffering off;
              proxy_read_timeout 24h;
            '';
          };
          "= /index.php".extraConfig = ''
            include ${config.services.nginx.package}/conf/fastcgi_params;
            fastcgi_param SCRIPT_FILENAME $document_root/index.php;
            fastcgi_param DOCUMENT_ROOT $document_root;
            fastcgi_pass unix:${config.services.phpfpm.pools.plmail.socket};
          '';
          "~ \\.php$".extraConfig = "return 404;";
        };
        extraConfig = ''
          client_max_body_size 60M;
          add_header X-Frame-Options SAMEORIGIN always;
          add_header X-Content-Type-Options nosniff always;
          add_header Referrer-Policy strict-origin-when-cross-origin always;
        '';
      };
    };
    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}
