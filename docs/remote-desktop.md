# Remote desktop (Windows VM)

`modules/home/app-remote-desktop.nix` (imported by `common.nix`) installs the clients used to reach the Windows LTSC VM on the Proxmox host. That VM is there for the full Visual Studio IDE, which doesn't run under Wine (see `docs/msvc-wine.md`).

- **`win-vm`**: wrapper around FreeRDP's `sdl-freerdp` (native on Wayland/niri) with the flags we want: two-way clipboard (text and files), `~/VMShare` shared into Windows as `\\tsclient\shared`, dynamic resolution and sound. GFX (the RDP graphics pipeline) is turned off with `-gfx` because with it the login hung at "Welcome" on the LTSC (build 26100) VM; without it login works. The VM's certificate is self-signed, so it uses `/cert:tofu` (trust on first use, then pinned; a changed cert is refused).
- **FreeRDP** (`sdl-freerdp`, `wlfreerdp`, `xfreerdp`) for one-off connections.
- **Remmina**: GUI client with saved connections.

RDP was chosen over VNC because VNC on Windows has weak clipboard/file support. Windows Home can't host RDP; LTSC (Enterprise) can.

SPICE/virt-viewer was tried in the first version of this module and dropped to see whether RDP alone is enough: the Windows install and any boot/network problems use the Proxmox web console (noVNC) instead, which needs no client.

## Usage

Enable Remote Desktop in the guest (Settings > System > Remote Desktop), then:

```sh
win-vm              # connects to my.winvm.host as my.winvm.user, prompts for the password
win-vm /f           # extra args go to sdl-freerdp (here: fullscreen)
WINVM_HOST=192.168.1.50 win-vm   # one-off override of host (or WINVM_USER)
```

Defaults are set by options in the module: `my.winvm.host` (`windows.vm.lan`), `my.winvm.user` (the Home Manager username) and `my.winvm.shareDir` (`~/VMShare`). Set them in a host file if they differ.

## niri

`sdl-freerdp` opens as a fixed-size floating window, so a window rule in `dotfiles/.config/niri/config.kdl` (matching titles starting with `FreeRDP: `) tiles it and opens it maximized; `+dynamic-resolution` then resizes the Windows desktop to fit.
