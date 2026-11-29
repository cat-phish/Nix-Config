# MSVC under Wine (removed)

This used to provide the MSVC toolchain (`cl.exe`, `link.exe`, Windows SDK) under Wine via [mstorsjo/msvc-wine](https://github.com/mstorsjo/msvc-wine), with `msvc-wine-setup`/`msvc-shell` scripts, `cmake` and `ninja`, and moved `app-wine.nix` from `pkgs-stable` (Wine 9.x) to unstable (Wine 11.x), which msvc-wine is tested against.

It was removed because Wine 11 from unstable compiled from source on the laptop and took far too long, and the full Visual Studio IDE is now used in the Windows VM over RDP instead (see `docs/remote-desktop.md`). `app-wine.nix` is back on `pkgs-stable`.

The module is kept in `archive/legacy/dev-msvc-wine.nix`; `git mv` it back to `modules/home/`, import it in `common.nix` and move Wine to unstable again to revive it.

Leftovers on machines where it was set up (safe to delete): `~/.local/opt/msvc`, `~/.local/share/msvc-wine-src`, `~/.local/share/wineprefixes/msvc`.
