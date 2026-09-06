{
  lib,
  pkgs,
  ...
}: {
  home.packages = with pkgs; [
    typora
  ];

  xdg.mimeApps.defaultApplications = lib.mkIf (!pkgs.stdenv.hostPlatform.isDarwin) {
    "text/markdown" = ["typora.desktop"];
  };
}
