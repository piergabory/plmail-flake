{
  description = "Native NixOS module for plMail";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    plmail = {
      url = "github:karatektus/pl_mail/v0.6.0";
      flake = false;
    };
    mercure = {
      url = "github:dunglas/mercure/v1.1.8";
      flake = false;
    };
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      overlay = final: _prev: {
        plmail = final.callPackage ./pkgs/plmail { src = inputs.plmail; };
        plmail-mercure = final.callPackage ./pkgs/mercure { src = inputs.mercure; };
      };
    in
    {
      overlays.default = overlay;

      nixosModules.default = import ./modules/plmail {
        inherit overlay;
      };
      nixosModules.plmail = inputs.self.nixosModules.default;

      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system}.extend overlay;
        in
        {
          default = pkgs.plmail;
          inherit (pkgs) plmail plmail-mercure;
        }
      );
      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          test =
            args:
            import ./tests/nixos.nix (
              {
                inherit pkgs;
                module = inputs.self.nixosModules.default;
              }
              // args
            );
        in
        {
          module = import ./tests/module.nix {
            inherit nixpkgs pkgs system;
            module = inputs.self.nixosModules.default;
            sourceRevision = inputs.plmail.rev or null;
          };
          nixos = test { };
          nixos-postgresql-17 = test { postgresqlPackage = pkgs.postgresql_17; };
          nixos-postgresql-17-pgvector = test {
            postgresqlPackage = pkgs.postgresql_17;
            withPgvector = true;
          };
        }
      );
      formatter =
        nixpkgs.lib.genAttrs
          (
            systems
            ++ [
              "aarch64-darwin"
              "x86_64-darwin"
            ]
          )
          (
            system:
            let
              pkgs = nixpkgs.legacyPackages.${system};
            in
            pkgs.writeShellScriptBin "nixfmt-project" ''
              exec ${pkgs.nixfmt-tree}/bin/treefmt --tree-root "$PWD" "$@"
            ''
          );
    };
}
