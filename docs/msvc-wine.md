# MSVC under Wine

`modules/home/dev-msvc-wine.nix` (imported by `common.nix`) provides the Microsoft C/C++ toolchain (`cl.exe`, `link.exe`, `lib.exe`, `rc.exe`, Windows SDK) running under Wine, using [mstorsjo/msvc-wine](https://github.com/mstorsjo/msvc-wine).

## Why not the Visual Studio IDE

The Visual Studio 2026 installer doesn't run under Wine (CrossOver rates it "Will Not Install"; VS 2022's installer also exits before showing a window on Wine 9). msvc-wine downloads the same packages from Microsoft's installer manifests without running the installer, so only the compiler/SDK is available. Edit with Neovim/VS Code/Rider and build with CMake + Ninja. If the full IDE is ever needed, use a Windows VM on the Proxmox host instead.

## Usage

```sh
msvc-wine-setup              # first install or update; prompts to accept Microsoft's license
msvc-wine-setup --major 17   # extra args go to vsdownload.py (here: VS 2022 toolset)
msvc-shell                   # subshell with cl/link/... on PATH (MSVC_ARCH=x86|arm64 for others)
msvc-shell cl '/?'           # or run one command (quote /? in zsh, it's a glob)

CC=cl CXX=cl cmake -G Ninja -B build && cmake --build build
```

- msvc-wine source is cloned to `~/.local/share/msvc-wine-src` (pulled on each setup run, not pinned, since it tracks Microsoft's manifests).
- The toolchain goes to `~/.local/opt/msvc`, in its own Wine prefix `~/.local/share/wineprefixes/msvc` so it can't clash with other Wine apps.
- The wrappers are not on PATH globally because msvc-wine's `link` would shadow coreutils' `link`; `msvc-shell` adds them for that shell only.
- Nothing here is managed by Home Manager beyond the two scripts plus `cmake`/`ninja`; deleting those three directories removes the toolchain.

## Wine version

`app-wine.nix` was moved from `pkgs-stable` (nixos-24.11, Wine 9.x) to unstable `pkgs` (Wine 11.x) because msvc-wine is tested against Wine 11. This also updates Wine for everything else (foobar2000 etc.).
