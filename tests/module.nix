{
  nixpkgs,
  pkgs,
  system,
  module,
}:

let
  configuration =
    settings:
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        module
        { system.stateVersion = "25.11"; }
        settings
      ];
    }).config;
  disabled = configuration { };
  local = configuration { services.plmail.enable = true; };
  external = configuration {
    services.plmail = {
      enable = true;
      database.enable = false;
      secretsFile = "/run/secrets/plmail.env";
      port = 8181;
      mercurePort = 3100;
      openFirewall = true;
    };
  };
in
assert !disabled.services.nginx.enable;
assert !disabled.services.postgresql.enable;
assert local.services.postgresql.enable;
assert (builtins.head local.services.nginx.virtualHosts.plmail.listen).addr == "127.0.0.1";
assert (builtins.head local.services.nginx.virtualHosts.plmail.listen).port == 8080;
assert !external.services.postgresql.enable;
assert (builtins.head external.services.nginx.virtualHosts.plmail.listen).addr == "127.0.0.1";
assert (builtins.head external.services.nginx.virtualHosts.plmail.listen).port == 8181;
assert builtins.elem 8181 external.networking.firewall.allowedTCPPorts;
assert builtins.elem "/run/secrets/plmail.env"
  external.systemd.services.plmail-worker.serviceConfig.EnvironmentFile;
pkgs.runCommand "plmail-module-evaluation" { } "touch $out"
