{
  lib,
  pkgs,
  mylib,
  config,
  ...
}: {
  home.packages = lib.optionals pkgs.stdenv.hostPlatform.isLinux (with pkgs; [
    vivaldi
  ]);
}
