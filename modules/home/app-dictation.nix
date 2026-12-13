{
  config,
  lib,
  pkgs,
  isNixos,
  host,
  ...
}:
# Dictation with Voxtype (Parakeet on CPU, typed with dotool). docs/dictation.md
#   hold F9                   push-to-talk: types when you let go
#   Mod+D                     start; stops after a pause (or Mod+D again)
#   numen "dictate"  start; stops after a pause (or "stop dictating")
# Numen keeps doing voice commands; while Voxtype records it only listens for
# "stop dictating" (numen-mode dictating, in app-numen.nix).
let
  isFedoraDesktop = host == "fedora-desktop";
  # onnxSupport: Parakeet/Moonshine (off by default in nixpkgs, Whisper only).
  # sqlite/oniguruma: our nixpkgs pin links them without listing them ("cannot
  # find -lsqlite3"); newer nixpkgs has the fix, drop them after a flake update.
  voxtype = (pkgs.voxtype.override {onnxSupport = true;}).overrideAttrs (old: {
    buildInputs = (old.buildInputs or []) ++ [pkgs.sqlite pkgs.oniguruma];
    # Voxtype's output.pre_recording_command runs after capture starts.
    postPatch = if isFedoraDesktop then (old.postPatch or "") + ''
      substituteInPlace src/daemon.rs \
        --replace-fail '        self.duck_media_streams().await;' '        self.duck_media_streams().await;
              if let Some(check) = std::env::var_os("VOXTYPE_BEFORE_CAPTURE") {
                  self.update_state("preparing");
                  let _ = tokio::process::Command::new(check).status().await;
              }' \
        --replace-fail '    fn restore_recording_media(&mut self) {' '    fn restore_recording_media(&mut self) {
              if self.state_file_path.as_ref().is_some_and(|path| {
                  std::fs::read_to_string(path).is_ok_and(|state| state.trim() == "preparing")
              }) {
                  self.update_state("idle");
              }'
    '' else old.postPatch or null;
  });
  voxtypeModel = "parakeet-tdt-0.6b-v3-int8";

  echoReady = pkgs.writeText "voxtype-echo-ready.py" ''
    import json
    import os
    from pathlib import Path
    from time import monotonic, sleep
    from urllib.request import ProxyHandler, Request, build_opener

    # This matches the player scope in docs/home-assistant/echo-voice-pause.yaml.
    template = """{% set show = 'media_player.vaca_amzn_echo_show_5_5391_sendspin_player' %}
    {% set vaca = 'media_player.vaca_amzn_echo_show_5_5391_media_player' %}
    {% set group = states.media_player | selectattr('state', 'eq', 'playing')
       | selectattr('attributes.mass_player_type', 'defined')
       | selectattr('attributes.mass_player_type', 'eq', 'group')
       | selectattr('attributes.group_members', 'defined')
       | selectattr('attributes.group_members', 'contains', show)
       | map(attribute='entity_id') | first | default("") %}
    {{ group or (show if is_state(show, 'playing') else "")
             or (vaca if is_state(vaca, 'playing') else "") }}"""

    config_home = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
    try:
        token = (config_home / "lnxlink/home-assistant.token").read_text().strip()
        base_url = "http://10.44.44.44:8123/api"
        headers = {"Authorization": f"Bearer {token}"}
        request = Request(
            f"{base_url}/template",
            data=json.dumps({"template": template}).encode(),
            headers={**headers, "Content-Type": "application/json"},
        )
        opener = build_opener(ProxyHandler({}))
        deadline = monotonic() + 1
        with opener.open(request, timeout=0.25) as response:
            player = response.read().decode().strip()
        if not player.startswith("media_player."):
            raise SystemExit(0)

        request = Request(f"{base_url}/states/{player}", headers=headers)
        while monotonic() < deadline:
            with opener.open(request, timeout=0.25) as response:
                if json.load(response)["state"] in ("paused", "idle", "off", "unknown", "unavailable"):
                    break
            sleep(0.08)
    except OSError:
        pass  # Keep dictation usable if Home Assistant is unreachable.
  '';
  waitForEcho = pkgs.writeShellScript "voxtype-wait-for-echo" ''
    exec ${pkgs.coreutils}/bin/timeout 1.2s ${pkgs.python3}/bin/python3 ${echoReady}
  '';

  #   dictate [toggle]  start, or stop if recording (Mod+D)
  #   dictate start     start (numen "dictate")
  #   dictate stop      stop and type (numen "stop dictating")
  #   dictate cancel    stop without typing
  # Voxtype's pre_recording_command puts numen in dictating mode and
  # post_output_command restores it (awake/asleep). numen-mode comes from
  # app-numen.nix via PATH.
  dictate = pkgs.writeShellApplication {
    name = "dictate";
    runtimeInputs = [voxtype pkgs.coreutils pkgs.libnotify];
    text = ''
      notify() { (notify-send -a Dictation -t 1500 "Dictation" "$1" || true) & }
      numen() { if command -v numen-mode >/dev/null; then numen-mode "$1" || true; fi; }
      state() { voxtype status 2>/dev/null; }

      start() {
        if ! systemctl --user is-active --quiet voxtype; then
          notify "voxtype isn't running (systemctl --user status voxtype)"
          exit 1
        fi
        voxtype record start || { numen restore; exit 1; }
      }
      stop() {
        voxtype record "$1" || true
        numen restore
      }

      case "''${1:-toggle}" in
        toggle)
          case "$(state)" in
            preparing) stop cancel ;;
            recording|streaming) stop stop ;;
            *) start ;;
          esac ;;
        start)
          case "$(state)" in
            preparing|recording|streaming) ;;
            *) start ;;
          esac ;;
        stop) stop stop ;;
        cancel) stop cancel ;;
        *) echo "usage: dictate [toggle|start|stop|cancel]" >&2; exit 2 ;;
      esac
    '';
  };

  # Voxtype is still recording when you say "stop dictating", so it hears the
  # phrase too: drop it from the end of the text (empty output types nothing).
  stripStopPhrase = pkgs.writeShellScript "voxtype-strip-stop" ''
    ${pkgs.gnused}/bin/sed -zE 's/[[:space:],]*\bstop dictat(ing|ion)[[:punct:]]*[[:space:]]*$//I'
  '';

  voxtypeConfig = (pkgs.formats.toml {}).generate "voxtype-config.toml" {
    engine = "parakeet";
    state_file = "auto"; # needed by `voxtype record toggle` / `voxtype status`
    # Push-to-talk. Voxtype reads the key with evdev (user is in `input`);
    # the key still reaches apps. Mod+D and numen call `dictate` instead.
    hotkey = {
      enabled = true;
      key = "F9";
      mode = "push_to_talk";
    };
    audio = {
      device = "default";
      sample_rate = 16000;
      max_duration_secs = 600; # default 60
      # Beeps at start and stop.
      feedback = {
        enabled = true;
        theme = "subtle";
      };
      # Only `voxtype record start` (Mod+D, numen): stop after a pause.
      # Push-to-talk ignores it.
      external_trigger_silence_timeout_secs = 2.0;
      # Peak level that counts as speech; per host, see my.dictation below.
      external_trigger_speech_threshold_dbfs = config.my.dictation.speechThresholdDbfs;
    } // lib.optionalAttrs isFedoraDesktop {pause_media = true;};
    # Drop silent recordings (e.g. an accidental F9 tap).
    vad.enabled = true;
    # Waveform panel while recording. The gtk4 frontend isn't built by
    # nixpkgs; the Quickshell one uses DMS's qs and the QML from the source
    # (VOXTYPE_OSD_QML_PATH in the service).
    osd = {
      enabled = true;
      frontend = "quickshell";
    };
    parakeet = {
      model = voxtypeModel;
      on_demand_loading = false; # keep it loaded: no wait at start
    };
    output = {
      mode = "type";
      driver_order = ["dotool" "wtype" "clipboard"];
      fallback_to_clipboard = true;
      type_delay_ms = 0;
      # Numen only listens for "stop dictating" while recording, then goes back.
      pre_recording_command = "numen-mode dictating";
      post_output_command = "numen-mode restore";
      post_process = {
        command = "${stripStopPhrase}";
        timeout_ms = 2000;
        fallback_on_empty = false; # "stop dictating" alone types nothing
      };
      notification = {
        on_recording_start = false;
        on_recording_stop = false;
        on_transcription = false;
        on_no_speech = true;
      };
    };
    text.filter_filler_words = true;
  };
in {
  # Voxtype's default (-20) is louder than the desktop mic, so recordings
  # always stopped after 2 s. Desktop noise floor is about -53, room noise up
  # to -34 (raw mic; the RNNoise filter in noise-filter.nix now mutes most of
  # it). Raise it on a host whose recordings never stop by themselves.
  options.my.dictation.speechThresholdDbfs = lib.mkOption {
    type = lib.types.float;
    default = -38.0;
    description = "Peak level (dBFS) Voxtype counts as speech for its silence auto-stop.";
  };

  config.home.packages = [voxtype dictate];

  # Linked out of the store would block `voxtype config set`/the TUI; that's
  # fine: edit it here. Validate with `voxtype config`.
  config.xdg.configFile."voxtype/config.toml".source = voxtypeConfig;

  # Download the model once (~640 MB, into ~/.local/share/voxtype/models).
  config.home.activation.voxtypeModel = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ ! -e "${config.xdg.dataHome}/voxtype/models/${voxtypeModel}" ]; then
      echo "voxtype: downloading ${voxtypeModel}..."
      run ${voxtype}/bin/voxtype setup --download --model ${voxtypeModel} --quiet \
        || echo "voxtype: model download failed; run: voxtype setup --download --model ${voxtypeModel}"
    fi
  '';

  config.systemd.user.services.voxtype = {
    Unit = {
      Description = "Voxtype dictation daemon";
      PartOf = ["graphical-session.target"];
      After = ["graphical-session.target" "pipewire-pulse.service" "noise-filter.service"];
      X-Restart-Triggers = ["${voxtypeConfig}"];
    };
    Service = {
      # Text is typed after you stop: nixpkgs builds voxtype without
      # parakeet.streaming (live typing). Parakeet int8 on CPU is quick anyway.
      ExecStart = "${voxtype}/bin/voxtype daemon";
      # Fedora: Nix alsa-lib can't find dnf's PipeWire ALSA plugin ("Cannot open
      # shared library libasound_module_pcm_pipewire.so"), so no mic.
      # Records from the RNNoise-filtered mic (noise-filter.nix).
      Environment =
        ["VOXTYPE_OSD_QML_PATH=${voxtype.src}/quickshell"]
        ++ config.my.noiseFilter.serviceEnv
        ++ lib.optional isFedoraDesktop "VOXTYPE_BEFORE_CAPTURE=${waitForEcho}"
        ++ lib.optional (!isNixos) "ALSA_PLUGIN_DIR=${pkgs.pipewire}/lib/alsa-lib";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = ["graphical-session.target"];
  };
}
