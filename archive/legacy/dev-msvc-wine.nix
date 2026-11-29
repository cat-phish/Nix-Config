# MSVC toolchain (cl.exe, link.exe, Windows SDK) under Wine via mstorsjo/msvc-wine.
# No Visual Studio IDE: the VS 2026 installer doesn't run in Wine. See docs/msvc-wine.md.
{
  config,
  lib,
  pkgs,
  ...
}: let
  prefix = "${config.home.homeDirectory}/.local/share/wineprefixes/msvc";
  src = "${config.home.homeDirectory}/.local/share/msvc-wine-src";
  dest = "${config.home.homeDirectory}/.local/opt/msvc";

  msvc-wine-setup = pkgs.writeShellApplication {
    name = "msvc-wine-setup";
    runtimeInputs = with pkgs; [git python3 msitools wineWowPackages.waylandFull coreutils];
    text = ''
      # Downloads/updates MSVC + Windows SDK into ${dest}. Extra args go to
      # vsdownload.py (e.g. --major 17 for VS 2022's toolset). It asks you to
      # accept Microsoft's license itself.
      export WINEPREFIX=${prefix}
      export WINEDEBUG=-all
      mkdir -p "$(dirname ${src})" "$WINEPREFIX"
      if [ -d ${src}/.git ]; then
        git -C ${src} pull --ff-only
      else
        git clone https://github.com/mstorsjo/msvc-wine ${src}
      fi
      cd ${src}
      PYTHONUNBUFFERED=1 python3 ./vsdownload.py --dest ${dest} "$@"
      ./install.sh ${dest}
      echo "Done. Run 'msvc-shell' to get cl/link/etc. on PATH."
    '';
  };

  # Subshell with the MSVC wrappers first on PATH. Not added globally because
  # msvc-wine's `link` would shadow coreutils' `link`.
  msvc-shell = pkgs.writeShellApplication {
    name = "msvc-shell";
    runtimeInputs = [pkgs.wineWowPackages.waylandFull];
    text = ''
      arch="''${MSVC_ARCH:-x64}"
      if [ ! -d ${dest}/bin/"$arch" ]; then
        echo "No toolchain at ${dest}/bin/$arch; run msvc-wine-setup first." >&2
        exit 1
      fi
      export WINEPREFIX=${prefix}
      export WINEDEBUG=-all
      export PATH="${dest}/bin/$arch:$PATH"
      export MSVC_WINE_ACTIVE=$arch
      if [ $# -gt 0 ]; then exec "$@"; fi
      echo "MSVC ($arch) on PATH. Try: CC=cl CXX=cl cmake -G Ninja -B build"
      exec "''${SHELL:-bash}"
    '';
  };
in {
  home.packages = [msvc-wine-setup msvc-shell] ++ (with pkgs; [cmake ninja]);
}
