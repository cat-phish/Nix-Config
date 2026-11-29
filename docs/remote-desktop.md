# Remote desktop (Windows VM)

`modules/home/app-remote-desktop.nix` (imported by `common.nix`) installs the clients used to reach the Windows LTSC VM on the Proxmox host. That VM is there for the full Visual Studio IDE, which doesn't run under Wine (see `docs/msvc-wine.md`).

- **FreeRDP** (`sdl-freerdp`, also `wlfreerdp`/`xfreerdp`): day-to-day client. RDP gives two-way clipboard (text and files), a shared host folder as a drive in Explorer, dynamic resolution and sound. `sdl-freerdp` runs natively on Wayland/niri.
- **Remmina**: GUI client with saved RDP/SPICE/VNC connections, for when a profile is handier than a command line.
- **virt-viewer** (`remote-viewer`): SPICE console from Proxmox, for the Windows install, boot problems or when networking/RDP is broken. Needs the VM display set to SPICE and `virtio-win-guest-tools` in the guest for clipboard and auto-resize.

RDP was chosen over VNC because VNC on Windows has weak clipboard/file support, and the Proxmox noVNC console barely does copy/paste. Windows Home can't host RDP; LTSC (Enterprise) can.

## Usage

Enable Remote Desktop in the guest (Settings > System > Remote Desktop), then:

```sh
mkdir -p ~/VMShare
sdl-freerdp /v:<vm-ip> /u:<user> /dynamic-resolution +clipboard /drive:shared,$HOME/VMShare /sound
```

`~/VMShare` shows up in Windows as `\\tsclient\shared` (under "This PC"). For SPICE, download the `.vv` file from the Proxmox console menu (Console > SPICE) and open it with `remote-viewer`.
