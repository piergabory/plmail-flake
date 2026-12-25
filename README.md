# plMail for NixOS

An experimental NixOS module for [plMail](https://github.com/karatektus/pl_mail), running nginx, PHP-FPM, Mercure, workers and PostgreSQL natively. Supports `x86_64-linux` and `aarch64-linux` on nixos-unstable.

## Installation

Add the flake input and import its module into your NixOS configuration:

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.plmail = {
    url = "github:piergabory/plmail-flake";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, plmail, ... }: {
    nixosConfigurations.example = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./configuration.nix
        plmail.nixosModules.default
        { services.plmail.enable = true; }
      ];
    };
  };
}
```

The application listens on `127.0.0.1:8080`; Mercure listens on `127.0.0.1:3000`. The firewall remains closed. For remote access, use an HTTPS reverse proxy, set `services.plmail.virtualHost`, and configure the public URL and trusted proxies as described in the [upstream guide](https://github.com/karatektus/pl_mail/blob/v0.6.0/docs/install/reverse-proxy.md).

Configure the service with `services.plmail` options. Use `environment` only for non-secret values: Nix store contents are readable by local users. Put secrets in a systemd environment file outside the store and set `secretsFile` to its string path; restart the services after changes. PostgreSQL 17 or later is required; existing clusters are not automatically upgraded. To use an external server, disable `database.enable` and provide `DATABASE_URL` in that file. If pgvector is installed on the external server, an administrator must enable the `vector` extension in the database.

## Backups

Back up both PostgreSQL and `/var/lib/plmail` (or `dataDir`), including `secrets/generated.env`. Losing its encryption key makes stored mailbox credentials unreadable. Keep database and secret backups separate and protect both. Review upstream release notes and test backups before updating.

## Development

Run `nix flake check` on Linux to check the module and run NixOS integration tests for the default PostgreSQL configuration and PostgreSQL 17 with pgvector. These test the flake's packaging and service integration, not plMail's own functionality. Run `nix fmt` to format Nix files. The VM tests require a Linux builder capable of running NixOS tests.

The **Update plMail** workflow checks for stable upstream releases daily and can also be run manually from the Actions tab. It opens or updates a pull request after building the new package on Linux; the separate **Check** workflow runs the integration tests on the PR. Enable **Settings → Actions → General → Allow GitHub Actions to create and approve pull requests** for the workflow to open PRs. The PR's **Check** workflow may require approval from a maintainer because the updater uses `GITHUB_TOKEN`; verify that it has run before merging.

## License

[AGPL-3.0-or-later](LICENSE). plMail and Mercure are separately licensed.
