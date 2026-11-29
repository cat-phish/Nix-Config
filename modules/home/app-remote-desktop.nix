# Remote desktop clients for the Windows VM on Proxmox (see docs/remote-desktop.md):
# FreeRDP/Remmina for daily RDP use, virt-viewer (remote-viewer) for SPICE consoles.
{pkgs, ...}: {
  home.packages = with pkgs; [
    freerdp
    remmina
    virt-viewer
  ];
}
