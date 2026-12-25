{
  lib,
  php84,
  runCommand,
  tailwindcss_4,
  cacert,
  src,
}:

let
  version = "0.6.0";
  php = php84.buildEnv {
    extraConfig = ''
      memory_limit = 2G
      date.timezone = UTC
      upload_max_filesize = 25M
      post_max_size = 60M
      expose_php = Off
    '';
  };
  application = php.buildComposerProject2 {
    pname = "plmail";
    inherit version src;
    vendorHash = "sha256-WHt/+c56py2oOjIx3ivhAAqqiGAin9YWRilL29BFLGk=";
    composerStrictValidation = false;
    doCheck = false;
    doInstallCheck = false;

    # Composer's runtime plugin creates vendor/autoload_runtime.php, which
    # Symfony's public entry point and console both require.
    postBuild = ''
      composer dump-autoload --classmap-authoritative --no-dev --no-scripts
    '';
  };

  # Symfony's import map downloads versioned modules from a CDN. Fetch them in
  # a fixed-output derivation rather than allowing network access at runtime.
  importmap =
    runCommand "plmail-importmap-${version}"
      {
        outputHashAlgo = "sha256";
        outputHashMode = "recursive";
        outputHash = "sha256-OxCsEjlL7Bn0wjXBpqumcQuoAw6jdVGG/Ah7B1WgdJc=";
        nativeBuildInputs = [ php ];
      }
      ''
        export HOME="$TMPDIR/home" APP_ENV=prod APP_DEBUG=0
        mkdir -p "$HOME" app
        cp -R ${application}/share/php/plmail/. app/
        chmod -R u+w app
        cd app
        php -d curl.cainfo=${cacert}/etc/ssl/certs/ca-bundle.crt \
          -d openssl.cafile=${cacert}/etc/ssl/certs/ca-bundle.crt \
          bin/console importmap:install --no-interaction
        cp -R assets/vendor "$out"
      '';
in
runCommand "plmail-${version}"
  {
    nativeBuildInputs = [
      php
      tailwindcss_4
    ];
    passthru = {
      phpPackage = php;
      inherit importmap;
      sourceRevision = src.rev or null;
    };
    meta = {
      description = "Self-hosted mail client";
      homepage = "https://github.com/karatektus/pl_mail";
      license = lib.licenses.agpl3Plus;
      platforms = lib.platforms.linux;
    };
  }
  ''
    export HOME="$TMPDIR/home" APP_ENV=prod APP_DEBUG=0
    mkdir -p "$HOME" "$out/share/php/plmail"
    cp -R ${application}/share/php/plmail/. "$out/share/php/plmail/"
    cd "$out/share/php/plmail"
    chmod -R u+w .
    cp -R ${importmap} assets/vendor
    mkdir -p var/tailwind
    tailwindcss --input assets/styles/app.css --output var/tailwind/app.built.css --minify
    php bin/console assets:install public --no-interaction
    php bin/console asset-map:compile --no-interaction
    rm -rf var
  ''
