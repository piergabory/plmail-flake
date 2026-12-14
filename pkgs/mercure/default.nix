{
  lib,
  buildGoModule,
  src,
}:

buildGoModule {
  pname = "plmail-mercure";
  version = "1.1.8";
  inherit src;

  modRoot = "caddy";
  vendorHash = "sha256-66ix4kDObEnagcJgpgudGC0LourPP+qX1775eJYCcwg=";
  subPackages = [ "mercure" ];
  doCheck = false;

  meta = {
    description = "Mercure hub for plMail";
    homepage = "https://mercure.rocks/";
    license = lib.licenses.agpl3Only;
    mainProgram = "mercure";
    platforms = lib.platforms.linux;
  };
}
