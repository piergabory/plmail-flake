{
  pkgs,
  module,
  postgresqlPackage ? pkgs.postgresql_18,
  withPgvector ? false,
}:

let
  webPort = if withPgvector then 18580 else 8080;
  hubPort = if withPgvector then 18581 else 3000;
in
pkgs.testers.runNixOSTest {
  name = "plmail-postgresql-${pkgs.lib.versions.major postgresqlPackage.version}${pkgs.lib.optionalString withPgvector "-pgvector"}";

  nodes.machine = { ... }: {
    imports = [ module ];
    services.postgresql.package = postgresqlPackage;
    services.postgresql.extensions = pkgs.lib.mkIf withPgvector (ps: [ ps.pgvector ]);
    services.plmail = {
      enable = true;
      port = pkgs.lib.mkIf withPgvector webPort;
      mercurePort = pkgs.lib.mkIf withPgvector hubPort;
      environment.PLMAIL_TEST_VALUE = "value%2Fvalue";
    };
    environment.systemPackages = [
      pkgs.curl
      pkgs.iproute2
    ];
    virtualisation.memorySize = 4096;
  };

  testScript = ''
    machine.start(allow_reboot=True)
    machine.wait_for_unit("postgresql.target")
    machine.wait_for_unit("plmail-setup.service")
    machine.wait_for_unit("phpfpm-plmail.service")
    machine.wait_for_unit("plmail-worker.service")
    machine.wait_for_unit("plmail-mercure.service")
    machine.wait_for_unit("nginx.service")
    machine.wait_until_succeeds("ss -lnt | grep -q '127.0.0.1:${toString hubPort}'")
    machine.wait_until_succeeds("curl --fail --silent http://127.0.0.1:${toString webPort}/healthz")
    ${pkgs.lib.optionalString withPgvector ''
      machine.succeed("sudo -u postgres psql -d plmail -tAc \"SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector')\" | grep -Fx t")
    ''}
    machine.succeed("curl --fail --silent --location --output /dev/null http://127.0.0.1:${toString webPort}/")
    machine.succeed("test -s /run/plmail/app/public/assets/manifest.json")
    machine.succeed("test $(curl --silent --output /dev/null --write-out '%{http_code}' http://127.0.0.1:${toString webPort}/other.php) = 404")
    machine.succeed("systemctl show plmail-worker.service -p Environment | grep -F 'PLMAIL_TEST_VALUE=value%2Fvalue'")
    machine.succeed("test $(stat -c %a /var/lib/plmail/secrets/generated.env) = 600")

    # Setup runs again on package upgrades. Emulate the old release's compiled
    # Symfony container and system cache in persistent var/, plus an application
    # pool that must survive cache invalidation.
    machine.succeed("sudo -u plmail mkdir -p /var/lib/plmail/var/cache/prod/ContainerOld /var/lib/plmail/var/cache/prod/pools/system /var/lib/plmail/var/cache/prod/pools/app")
    machine.succeed("sudo -u plmail touch /var/lib/plmail/var/cache/prod/ContainerOld/stale.php /var/lib/plmail/var/cache/prod/pools/system/stale /var/lib/plmail/var/cache/prod/pools/app/persist")
    machine.succeed("systemctl restart plmail-setup.service")
    machine.wait_for_unit("plmail-setup.service")
    machine.wait_for_unit("phpfpm-plmail.service")
    machine.wait_for_unit("plmail-worker.service")
    machine.succeed("test ! -e /var/lib/plmail/var/cache/prod/ContainerOld/stale.php")
    machine.succeed("test ! -e /var/lib/plmail/var/cache/prod/pools/system/stale")
    machine.succeed("test -e /var/lib/plmail/var/cache/prod/pools/app/persist")
    machine.wait_until_succeeds("curl --fail --silent http://127.0.0.1:${toString webPort}/healthz")

    machine.succeed("sha256sum /var/lib/plmail/secrets/generated.env > /root/secrets.sha256")
    machine.reboot()
    machine.wait_for_unit("plmail-setup.service")
    machine.wait_until_succeeds("curl --fail --silent http://127.0.0.1:${toString webPort}/healthz")
    machine.succeed("sha256sum -c /root/secrets.sha256")
  '';
}
