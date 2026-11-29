{
  config,
  inputs,
  lib,
  pkgs,
  pkgs-stable,
  ...
}: {
  # Plasma Manager KDE Configuration
  imports = [
  ];

  # sops.secrets = {
  # };

  home.packages =
    # Unstable (Wine 11.x) rather than pkgs-stable (Wine 9.x): msvc-wine
    # (dev-msvc-wine.nix) is tested against Wine 11. See docs/msvc-wine.md.
    (with pkgs; [
      # wine
      wineasio
      winetricks
      # wineWowPackages.full
      # wineWowPackages.unstable
      wineWowPackages.waylandFull
      # erosanix.packages.i686-linux.foobar2000
    ])
    ++ (with pkgs-stable; [
      ]);

  home.file = {
  };
}
