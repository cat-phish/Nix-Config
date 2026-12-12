{pkgs, ...}: let
  script = ../../dotfiles/.scripts/head-tracking-preview.py;
  model = pkgs.fetchurl {
    url = "https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task";
    hash = "sha256-ZBhOIpsmMQe8K4BMZiXbE0H/K7cxh0sLzC/mVE4Lyf8=";
  };
  runner = pkgs.writeShellScript "run-head-tracking" ''
    export HEAD_TRACKING_MODEL=${model}
    export OPENCV_VIDEOIO_V4L_SELECT_TIMEOUT=1
    exec ${pkgs.uv}/bin/uv run --offline --python /usr/bin/python3 --script ${script} "$@"
  '';
  control = pkgs.writeShellApplication {
    name = "head-tracking";
    runtimeInputs = [pkgs.coreutils pkgs.systemd pkgs.util-linux];
    text = ''
      unit=head-tracking.service
      status_file="''${XDG_RUNTIME_DIR:?}/head-tracking.status"

      unit_state() {
        systemctl --user show "$unit" --property=ActiveState --value
      }

      case "''${1:-}" in
        setup)
          exec ${pkgs.uv}/bin/uv run --python /usr/bin/python3 --script ${script} --help
          ;;
        status)
          case "$(unit_state)" in
            active|activating) if [[ -s "$status_file" ]]; then cat "$status_file"; else echo starting; fi ;;
            deactivating) echo stopping ;;
            *)
              state=$(cat "$status_file" 2>/dev/null || true)
              if [[ "$state" == paused:* ]]; then
                echo "$state"
              elif [[ "$(unit_state)" == failed ]]; then
                echo 'paused: Tracker failed. See the user journal.'
              else
                echo off
              fi
              ;;
          esac
          exit
          ;;
        on|off|toggle|calibrate) action=$1 ;;
        *) echo 'Usage: head-tracking on|off|toggle|status|calibrate|setup' >&2; exit 2 ;;
      esac

      exec 9>"$XDG_RUNTIME_DIR/head-tracking.lock"
      flock 9
      state=$(unit_state)
      if [[ "$action" == toggle ]]; then
        case "$state" in active|activating) action=off ;; *) action=on ;; esac
      fi

      case "$action" in
        on)
          if [[ "$state" != active && "$state" != activating ]]; then
            rm -f "$status_file"
            systemctl --user start "$unit"
          fi
          ;;
        off|calibrate)
          systemctl --user stop "$unit"
          if [[ "$(unit_state)" == failed ]]; then
            systemctl --user reset-failed "$unit"
          fi
          rm -f "$status_file"
          if [[ "$action" == calibrate ]]; then
            exec /usr/bin/kitty --detach --title 'Head Tracking Calibration' ${runner} --calibrate 9>&-
          fi
          ;;
      esac
    '';
  };
  python = pkgs.python3.withPackages (p: [p.pyqt6]);
  tray = pkgs.writeScript "head-tracking-tray" (
    "#!${python}/bin/python3\n"
    + builtins.replaceStrings ["@control@"] ["${control}/bin/head-tracking"] (builtins.readFile ./head-tracking-tray.py)
  );
in {
  home.packages = [control];

  xdg.configFile."niri/head-tracking.kdl".text = ''
    binds {
      Mod+Shift+Delete repeat=false hotkey-overlay-title="Head tracking (on/off)" {
        spawn "${control}/bin/head-tracking" "toggle";
      }
    }
  '';
  home.file.".config/numen/phrases/head-tracking.phrases".text = ''
    head tracking on: run ${control}/bin/head-tracking on &
    head tracking off: run ${control}/bin/head-tracking off &
  '';

  systemd.user.services.head-tracking = {
    Unit = {
      Description = "Hands-free monitor focus";
      PartOf = ["graphical-session.target"];
      Requisite = ["graphical-session.target"];
      After = ["graphical-session.target"];
    };
    Service = {
      Type = "exec";
      ExecStart = "${runner} --continuous %t/head-tracking.status";
      Environment = ["PATH=/usr/bin"];
      # uv reports SIGTERM from the Python process as exit status 128 + 15.
      SuccessExitStatus = 143;
      TimeoutStopSec = 2;
      UMask = "0077";
    };
  };

  systemd.user.services.head-tracking-tray = {
    Unit = {
      Description = "Head tracking tray toggle";
      PartOf = ["graphical-session.target"];
      After = ["graphical-session.target" "dms.service"];
    };
    Service = {
      ExecStart = "${tray}";
      Restart = "on-failure";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  systemd.user.services.lnxlink.Service.Environment = [
    "HEAD_TRACKING_CONTROL=${control}/bin/head-tracking"
  ];

  # Voxtype waits for direct dotool to finish before writing idle. The dotoolc
  # fast path only queues keystrokes, so the tracker could resume too soon.
  systemd.user.services.voxtype.Service.Environment = ["DOTOOL_PIPE=/dev/null"];
}
