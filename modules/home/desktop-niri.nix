{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.my.niri;
  launchDevDashboard = pkgs.writeShellScript "dev-dashboard" ''
    window_id=$(niri msg --json windows 2>/dev/null |
      ${pkgs.jq}/bin/jq -r 'first(.[] | select(.app_id == "chrome-code.rockhopper-paradise.ts.net__-Default") | .id) // empty')
    if [ -n "$window_id" ] && niri msg action focus-window --id "$window_id"; then
      exit 0
    fi

    profile="''${XDG_DATA_HOME:-$HOME/.local/share}/chromium/dev-dashboard"
    if [ "''${1:-}" != "--startup" ]; then
      niri msg action focus-workspace org-mode
    fi
    exec chromium --ozone-platform=wayland --user-data-dir="$profile" --no-first-run \
      --app=https://code.rockhopper-paradise.ts.net:8444/
  '';
  # Mod+Z / numen "prompt paste": paste a project's next-step prompt from the dev dashboard
  # into the focused herdr terminal. Reads the dashboard API instead of clicking its
  # Copy prompt button, so it works without hovering (voice, Home Assistant). docs/niri.md.
  pastePrompt = pkgs.writeShellApplication {
    name = "paste-prompt";
    # niri, vicinae, notify-send and herdr-app come from the session PATH.
    runtimeInputs = [pkgs.curl pkgs.jq pkgs.wl-clipboard];
    text = ''
      json=$(curl -sf -m 5 --retry 2 https://code.rockhopper-paradise.ts.net:8444/api/status) || {
        notify-send paste-prompt "Dev dashboard unreachable"
        exit 1
      }
      # Argument: a project name, or N = the Nth project with a prompt, in dashboard order.
      mapfile -t names < <(jq -r --arg n "''${1:-}" '
        [.projects[] | select((.stage.prompt // "") != "") | .name]
        | if ($n | test("^[0-9]+$")) then .[($n | tonumber) - 1:($n | tonumber)]
          elif $n != "" then map(select(. == $n)) else . end
        | .[]' <<<"$json")
      case ''${#names[@]} in
        0) notify-send paste-prompt "No next prompt''${1:+ for $1}"; exit 1 ;;
        1) name=''${names[0]} ;;
        *) name=$(for i in "''${!names[@]}"; do echo "$((i + 1)) ''${names[i]}"; done |
             vicinae dmenu -p "Paste prompt for...") || exit 0
           name=''${name#* }
           [ -n "$name" ] || exit 0 ;;
      esac
      jq -r --arg n "$name" '.projects[] | select(.name == $n) | .stage.prompt' <<<"$json" | wl-copy -n
      # Paste through herdr's own command instead of a fake Ctrl+Shift+V: from Mod+Z, the
      # physical Super key is still held, so the keystroke arrived as Super+Ctrl+Shift+V.
      herdr=$(niri msg --json windows | jq -r 'first(.[] | select(.app_id == "herdr-app") | .id) // empty')
      [ -n "$herdr" ] || { notify-send paste-prompt "Prompt copied, but no herdr window is open"; exit 1; }
      niri msg action focus-window --id "$herdr"
      herdr-app "do" terminal.paste >/dev/null
    '';
  };
in {
  # niri + DMS (Dux Shell) desktop layer, shared by Fedora and NixOS.
  # niri and dms themselves come from dnf/COPR on Fedora and from configuration.nix on NixOS.
  imports = [
    ./niri-kde-apps.nix
    ./dms-plugins.nix
    ./app-vicinae.nix
  ];

  options.my.niri = {
    deviceConfig = lib.mkOption {
      type = lib.types.path;
      description = "Per-machine niri config (outputs, input devices), linked to ~/.config/niri/device-config.kdl.";
      example = lib.literalExpression "../dotfiles/.config/niri/laptop-config.kdl";
    };
    dmsSettings = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        File name under dotfiles/.config/dms/ to link as ~/.config/dms/settings.json.
        Linked out of the store so DMS can still edit it from the GUI. null leaves it unmanaged.
      '';
      example = "laptop-settings.json";
    };
  };

  config = {
    home.packages = [pastePrompt];

    # Fedora: niri (Fedora repo), dms + greeter + calendar from the Dux Labs COPR. duxlabs/dms
    # pulls in duxlabs/dux-repo (greeter, calendar, quickshell) as a COPR dependency.
    # On NixOS these come from configuration.nix and this is ignored.
    my.fedora.dnf = {
      coprs = ["duxlabs/dms"];
      packages = [
        "niri"
        "dms"
        "dux-greeter"
        "dux-calendar"
        "qt6-qtwebsockets-devel" # QtWebSockets QML module for the DMS Home Assistant plugin (must match system Qt)
        "gnome-keyring-pam" # lets greetd unlock the login keyring with your password
      ];
      # Old avengemedia names. dux-calendar doesn't obsolete dankcalendar-git (both ship /usr/bin/dcal).
      swaps = {
        "dankcalendar-git" = "dux-calendar";
        "dms-greeter" = "dux-greeter";
      };
    };

    home.file =
      {
        ".config/niri/config.kdl".source = ../../dotfiles/.config/niri/config.kdl;
        ".config/niri/device-config.kdl".source = cfg.deviceConfig;
        ".config/niri/scripts/arrange-columns.sh" = {
          source = ../../dotfiles/.config/niri/scripts/arrange-columns.sh;
          executable = true;
        };
        ".config/niri/scripts/focus_keyguard.sh".source = ../../dotfiles/.config/niri/scripts/focus_keyguard.sh;
        ".config/niri/scripts/dev-dashboard".source = launchDevDashboard;
        ".config/niri/scripts/portrait-columns".source = pkgs.writeShellScript "portrait-columns" ''
          exec ${lib.getExe pkgs.python3} ${../../dotfiles/.config/niri/scripts/portrait-columns.py} "$@"
        '';
        ".config/niri/scripts/syncthingtray_startup_delay.sh".source = ../../dotfiles/.config/niri/scripts/syncthingtray_startup_delay.sh;
        "${config.xdg.configHome}/xdg-desktop-portal" = {
          source = ../../dotfiles/.config/xdg-desktop-portal;
          recursive = true;
        };
      }
      // lib.optionalAttrs (cfg.dmsSettings != null) {
        ".config/dms/settings.json".source =
          config.lib.file.mkOutOfStoreSymlink
          "${config.home.homeDirectory}/.nix/dotfiles/.config/dms/${cfg.dmsSettings}";
      };

    # Secrets for DMS plugins (e.g. OPENAI_API_KEY for the AI Assistant, Mod+A) come from
    # ~/.ssh/dms.env, outside the repo. A dedicated file on purpose: every DMS plugin runs in the
    # shell process and can read its environment, so keep only plugin keys here (not ~/.ssh/.env).
    # The leading "-" makes a missing file fine. Fedora's dms.service comes from the COPR rpm.
    xdg.configFile."systemd/user/dms.service.d/secrets.conf".text = ''
      [Service]
      EnvironmentFile=-%h/.ssh/dms.env
    '';

    # Chromium reads External Extensions from its --user-data-dir, so programs.chromium.extensions
    # (default profile only) can't reach the Dev Dashboard profile. Installs Vimium C there.
    xdg.dataFile."chromium/dev-dashboard/External Extensions/hfjbmagddngcpeloejdejnfgbamkjaeg.json".text =
      builtins.toJSON {external_update_url = "https://clients2.google.com/service/update2/crx";};

    # Launcher entries for Dev Dashboard and DMS Settings (Vicinae, fuzzel...).
    # DMS ships none: its own .desktop
    # files are NoDisplay. To add a page, put `<tab> = "<Title>";` in `pages`; list the tab IDs
    # with `dms ipc call settings tabs`.
    xdg.desktopEntries = let
      mkEntry = name: exec: {
        inherit name exec;
        icon = "dev.duxlabs.shell";
        categories = ["Settings"];
        terminal = false;
      };
      pages = {
        # plugins = "Plugins";
      };
    in
      {
        dms-settings = mkEntry "DMS Settings" "dms ipc call settings focusOrToggle";
        dev-dashboard = {
          name = "Dev Dashboard";
          exec = "${launchDevDashboard}";
          icon = "chromium";
          settings.StartupWMClass = "chrome-code.rockhopper-paradise.ts.net__-Default";
          categories = ["Development"];
          terminal = false;
        };
      }
      // lib.mapAttrs' (tab: title:
        lib.nameValuePair "dms-settings-${tab}"
        (mkEntry "DMS Settings: ${title}" "dms ipc call settings openWith ${tab}"))
      pages;

    # Desktop notifications from the media server's ntfy topic.
    # Secrets (MEDIASERVER_HOST, MEDIASERVER_NTFY_SERVER, MEDIASERVER_NTFY_AUTH_TOKEN)
    # come from ~/.ssh/.env, outside the repo.
    systemd.user.services.ntfy-listener = let
      # Own script so title/message stay quoted (ntfy runs the command through sh -c).
      notify = pkgs.writeShellScript "ntfy-notify" ''
        exec ${pkgs.libnotify}/bin/notify-send "[$NTFY_TOPIC] $NTFY_TITLE" "$NTFY_MESSAGE"
      '';
      # If the server answers a ping, hand over to ntfy (exec). Otherwise sleep 60s and exit,
      # so systemd retries: about 70s between checks when away from home.
      # The token goes through $NTFY_TOKEN, not --token, so it never shows up in ps.
      listener = pkgs.writeShellScript "ntfy-listener" ''
        if ${pkgs.iputils}/bin/ping -c 1 -W 2 "$MEDIASERVER_HOST" >/dev/null 2>&1; then
          export NTFY_TOKEN="$MEDIASERVER_NTFY_AUTH_TOKEN"
          exec ${pkgs.ntfy-sh}/bin/ntfy sub "$MEDIASERVER_NTFY_SERVER/Server" ${notify}
          exec ${pkgs.ntfy-sh}/bin/ntfy sub "$MEDIASERVER_NTFY_SERVER/TV" ${notify}
          exec ${pkgs.ntfy-sh}/bin/ntfy sub "$MEDIASERVER_NTFY_SERVER/Movies" ${notify}
          exec ${pkgs.ntfy-sh}/bin/ntfy sub "$MEDIASERVER_NTFY_SERVER/Barista-Assistant" ${notify}
          exec ${pkgs.ntfy-sh}/bin/ntfy sub "$MEDIASERVER_NTFY_SERVER/Providers" ${notify}
        fi
        sleep 60
      '';
    in {
      Unit = {
        Description = "ntfy Desktop Notifications";
        After = ["graphical-session.target"];
      };
      Install.WantedBy = ["graphical-session.target"];
      Service = {
        EnvironmentFile = "%h/.ssh/.env";
        ExecStart = "${listener}";
        Restart = "always";
        RestartSec = "10";
      };
    };
  };
}
