{pkgs, ...}: {
  imports = [
    ../modules/home/desktop-niri.nix
    ../modules/home/app-head-tracking.nix
    ../modules/home/app-beets.nix
    ../modules/home/android-tools.nix
    ../modules/home/games.nix
    ../modules/home/app-talon.nix
    ../modules/home/app-wireguard-tray.nix
    ../modules/rclone/rclone-gdrivedesk.nix
    ../modules/rclone/rclone-mediaserversmb.nix
    # ../modules/rclone/rclone-hetzner.nix
  ];

  my.niri.deviceConfig = ../dotfiles/.config/niri/desktop-config.kdl;
  # my.niri.dmsSettings = "desktop-settings.json"; # see backlog.md

  # Strictest RNNoise voice gate (max 99); tested with dictation and numen.
  # docs/noise-filter.md
  my.noiseFilter.vadThreshold = 99;

  home.packages = with pkgs; [
    dotool
    chromaprint
    kid3-kde
    python312Packages.pyacoustid
    python312Packages.discogs-client
    python312Packages.flask
    python312Packages.pylyrics
    python312Packages.pylast
    python312Packages.requests
    qbittorrent
  ];

  services.flatpak.packages = [
    # "org.fcast.Sender"
  ];

  my.fedora.dnf.packages = ["ddcutil"];

  xdg.configFile."mpv/mpv.conf".text = "vo=wlshm\n";

  # dotool daemon for input automation (used by numen)
  systemd.user.services.dotool = {
    Unit = {
      Description = "dotool daemon for input automation";
      After = ["graphical-session.target"];
    };
    Service = {
      ExecStart = "${pkgs.dotool}/bin/dotoold";
      Restart = "on-failure";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  systemd.user.services.lnxlink = {
    Unit = {
      Description = "LNXLink desktop controls for Home Assistant";
      # Order after the session target to avoid a startup cycle through dotool.
      # Withdraw the voice sensor before Numen stops during session shutdown.
      After = ["graphical-session.target" "dotool.service" "numen.service"];
      Wants = ["dotool.service"];
      PartOf = ["graphical-session.target"];
      ConditionPathExists = ["%h/.config/lnxlink/lnxlink.yaml"];
      ConditionFileNotEmpty = ["%h/.config/lnxlink/home-assistant.token"];
      X-Restart-Triggers = ["${../dotfiles/.config/lnxlink/desktop_controls.py}"];
    };
    Service = {
      ExecStart = "%h/.local/bin/lnxlink -i -c %h/.config/lnxlink/lnxlink.yaml";
      Environment = [
        "PATH=${pkgs.dotool}/bin:/usr/bin"
        "PIP_NO_INDEX=1"
        "UV_OFFLINE=1"
      ];
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 10;
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  xdg.configFile."lnxlink/desktop_controls.py".source =
    ../dotfiles/.config/lnxlink/desktop_controls.py;

  # Keep the notification entity from pointing dashboard clients at GitHub.
  xdg.configFile."lnxlink/notify.py".text = ''
    from lnxlink.modules.notify import Addon as UpstreamNotify


    class Addon(UpstreamNotify):
        def exposed_controls(self):
            controls = super().exposed_controls()
            controls["notify"].pop("entity_picture", None)
            return controls
  '';
}
