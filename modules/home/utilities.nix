{
  config,
  inputs,
  lib,
  pkgs,
  pkgs-stable,
  isNixos,
  ...
}: {
  # Plasma Manager KDE Configuration
  imports = [
    inputs.zen-browser.homeModules.beta # provides programs.zen-browser; or twilight, twilight-official
  ];

  # sops.secrets = {
  # };

  home.packages =
    (with pkgs; [
      aerc
      appimage-run
      browsh
      cargo
      caligula # iso to disk burning, dd alternative
      chafa
      chirp # ham radio programmer
      cinny-unwrapped
      deskreen # screen mirroring
      # dropbox
      # TODO: package durdraw
      efibootmgr # show boot manager info
      element-desktop
      fastfetch
      filezilla
      fswatch # a file change watcher
      gparted
      httpie # http api tool
      # htop
      htop-vim
      librewolf
      localsend
      lshw # list detailed hardware information
      mkcert # manually generates local https certs, needs nss
      ncdu
      # nheko # matrix client # has cve in dependency
      noto-fonts-color-emoji
      nss # allows trusting of mkcert certs
      ntfy
      nurl # fetching nix package options from git, maybe others
      # obs-studio # driver issue on fedora
      pastel # cli color picker
      pinta
      qdirstat
      rbw # Bitwarden/Vaultwarden command-line client
      rclone
      rofi
      # rpi-imager # crashes
      sl
      strace # stack racer for linux system calls
      sqlite
      steam-run
      thunar
      tlrc # man page summaries, command is tldr
      traceroute # trace packets over network
      trashy # trash files
      winboat # run windows apps TODO: tmp disabled bc of dependency issue
      wl-color-picker
      # ventoy
      xmlto
      xwayland-run
      # cage
    ])
    ++ (with pkgs-stable; [
      audacity
      # netbird
      # netbird-ui
      rssguard
    ]);

  # Avoid the desktop wallet: libsecret can stall Chromium under niri.
  # The basic store does not protect saved credentials with a wallet key.
  programs.chromium = {
    enable = true;
    commandLineArgs = ["--password-store=basic"];
  };

  programs.zen-browser = {
    enable = true;
    setAsDefaultBrowser = true;
  };

  # Preserve other GUI-managed MIME associations in the writable mimeapps.list.
  home.activation.zenDefaultBrowser = lib.hm.dag.entryAfter ["installPackages"] ''
    run ${pkgs.xdg-utils}/bin/xdg-mime default zen-beta.desktop \
      x-scheme-handler/http x-scheme-handler/https x-scheme-handler/chrome \
      x-scheme-handler/about x-scheme-handler/unknown text/html application/xhtml+xml \
      application/x-extension-htm application/x-extension-html application/x-extension-shtml \
      application/x-extension-xht application/x-extension-xhtml
  '';

  # Fedora's launcher uses /usr/bin directly, bypassing the Nix wrapper.
  xdg.desktopEntries.chromium-browser = lib.mkIf (!isNixos) {
    name = "Chromium Web Browser";
    genericName = "Web Browser";
    exec = "/usr/bin/chromium-browser --password-store=basic %U";
    icon = "chromium-browser";
    terminal = false;
    categories = ["Network" "WebBrowser"];
    mimeType = ["text/html" "application/xhtml+xml" "x-scheme-handler/http" "x-scheme-handler/https"];
    settings.StartupWMClass = "Chromium-browser";
    actions = {
      new-window = {
        name = "Open a New Window";
        exec = "/usr/bin/chromium-browser --password-store=basic --new-window %U";
      };
      new-private-window = {
        name = "Open a New Private Window";
        exec = "/usr/bin/chromium-browser --password-store=basic --incognito %U";
      };
    };
  };

  services.flatpak = {
    enable = true;

    remotes = lib.mkOptionDefault [
      {
        name = "flathub";
        location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
      }
    ];
    packages = [
      # {
      #   appId = "com.brave.Browser";
      #   origin = "flathub";
      # }
      "com.artemchep.keyguard"
      "im.nheko.Nheko"
      "one.ablaze.floorp" # trying it out; removed from nixpkgs
    ];
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };

    uninstallUnmanaged = false;
  };

  home.file = {
    ".scripts" = {
      source = ../../dotfiles/.scripts;
      recursive = true;
    };
    ".config/navi" = {
      source = ../../dotfiles/.config/navi;
      recursive = true;
    };
    ".local/share/applications/org-mode.desktop" = {
      text = ''
        [Desktop Entry]
        Type=Application
        Name=Org Mode
        Comment=Launch Tasks
        Generic Name=Task Tracker
        Exec=emacs ${config.home.homeDirectory}/org/main/Tasks.org
        Icon=${config.home.homeDirectory}/.img/org-mode-unicorn.png
        Categories=Office:TextEditor;
        Keywords=organization;tasks;
        Terminal=false
        StartupWMClass=Emacs
        StartupNotify=false
      '';
    };
  };
}
