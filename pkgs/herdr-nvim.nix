# herdr-nvim (https://github.com/ChmaraX/herdr-nvim): the Files panel and nvim
# pane mods for herdr-app. This is upstream's prebuilt app bundle (the same
# one its install.sh downloads), patched to run against Nix's glibc: the
# v1.4.0 binary needs GLIBC_2.43, newer than Fedora 43's. Installed into
# herdr-app by .scripts/herdr-setup; see docs/herdr.md.
# To update: bump version, set hash to "", build, paste the hash Nix prints.
{
  stdenv,
  fetchzip,
  autoPatchelfHook,
  zlib,
}:
stdenv.mkDerivation rec {
  pname = "herdr-nvim";
  version = "1.4.0";
  src = fetchzip {
    url = "https://github.com/ChmaraX/herdr-nvim/releases/download/v${version}/herdr-nvim-app-x86_64-unknown-linux-gnu.tar.gz";
    hash = "sha256-7XG4qCO6hXcZrkxNQ4DxeNiX940skmxYkuIC1MZi71Y=";
  };
  nativeBuildInputs = [autoPatchelfHook];
  buildInputs = [zlib stdenv.cc.cc.lib];
  # app-install copies this whole bundle (bin, lua, plugin, herdr-app/mods),
  # so keep its layout as-is.
  installPhase = ''
    cp -r . $out
  '';
}
