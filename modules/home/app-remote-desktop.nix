# Remote desktop clients for the Windows VM on Proxmox (see docs/remote-desktop.md):
# FreeRDP (wrapped by `win-vm`) for daily use, Remmina as a GUI alternative.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.my.winvm;
  win-vm = pkgs.writeShellApplication {
    name = "win-vm";
    runtimeInputs = [pkgs.freerdp pkgs.coreutils];
    text = ''
      # Connect to the Windows VM over RDP. Extra args go to sdl-freerdp
      # (e.g. /f for fullscreen). Override target with WINVM_HOST / WINVM_USER.
      host="''${WINVM_HOST:-${cfg.host}}"
      user="''${WINVM_USER:-${cfg.user}}"
      share="${cfg.shareDir}"
      mkdir -p "$share"
      exec sdl-freerdp "/v:$host" "/u:$user" /cert:tofu \
        +dynamic-resolution +clipboard -gfx /sound \
        "/drive:shared,$share" "$@"
    '';
  };
in {
  options.my.winvm = {
    host = lib.mkOption {
      type = lib.types.str;
      default = "windows.vm.lan";
      description = "Hostname or IP of the Windows VM.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = config.home.username;
      description = "Windows account to log in as.";
    };
    shareDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/VMShare";
      description = "Host folder shared into Windows as \\\\tsclient\\shared.";
    };
  };

  config.home.packages = with pkgs; [freerdp remmina win-vm];
}
