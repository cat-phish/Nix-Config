{
  config,
  lib,
  pkgs,
  ...
}:
# Noise-filtered microphone for voice input (numen, Voxtype). docs/noise-filter.md
# A user service runs PipeWire's filter-chain with RNNoise as its own PipeWire
# client: it reads the default mic and offers a "Noise-filtered mic" source.
# numen and Voxtype record from it via PIPEWIRE_NODE (see noiseFilterEnv).
# Everything comes from Nix (pipewire binary, RNNoise LADSPA plugin), so it
# works the same against Fedora's PipeWire daemon and on NixOS.
let
  cfg = config.my.noiseFilter;

  filterConf = pkgs.writeText "noise-filter.conf" ''
    context.properties = { log.level = 0 }
    context.spa-libs = {
      audio.convert.* = audioconvert/libspa-audioconvert
      support.*       = support/libspa-support
    }
    context.modules = [
      { name = libpipewire-module-rt flags = [ ifexists nofail ] }
      { name = libpipewire-module-protocol-native }
      { name = libpipewire-module-client-node }
      { name = libpipewire-module-adapter }
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "Noise-filtered mic"
          media.name       = "Noise-filtered mic"
          filter.graph = {
            nodes = [
              { type   = ladspa
                name   = rnnoise
                plugin = "${pkgs.rnnoise-plugin.ladspa}/lib/ladspa/librnnoise_ladspa.so"
                label  = noise_suppressor_mono
                control = {
                  "VAD Threshold (%)"          = ${toString cfg.vadThreshold}
                  "VAD Grace Period (ms)"      = ${toString cfg.gracePeriodMs}
                  "Retroactive VAD Grace (ms)" = ${toString cfg.retroactiveGraceMs}
                }
              }
            ]
          }
          # RNNoise works at 48 kHz; PipeWire resamples for 16 kHz readers.
          audio.rate     = 48000
          audio.position = [ MONO ]
          capture.props = {
            node.name    = "noise_filter.capture"
            node.passive = true
          }
          playback.props = {
            node.name   = "${cfg.nodeName}"
            media.class = Audio/Source
          }
        }
      }
    ]
  '';

  # Try other strictness levels live, without a rebuild:
  #   noise-filter-vad        show the current value
  #   noise-filter-vad 85     set it (lost when the service restarts)
  noiseFilterVad = pkgs.writeShellApplication {
    name = "noise-filter-vad";
    runtimeInputs = [pkgs.pipewire pkgs.jq];
    text = ''
      # The RNNoise controls live on the filter's capture node, not the source.
      id=$(pw-dump | jq -r '.[] | select(.info.props."node.name" == "noise_filter.capture") | .id')
      if [ -z "$id" ]; then
        echo "noise filter not running (systemctl --user status noise-filter)" >&2
        exit 1
      fi
      if [ $# -eq 0 ]; then
        pw-dump "$id" | jq -r '.[0].info.params.Props[]?.params // empty
          | . as $p | range(0; length; 2) | select($p[.] | test("VAD Threshold")) | $p[. + 1]'
      else
        pw-cli s "$id" Props "{ params = [ \"rnnoise:VAD Threshold (%)\" $1 ] }" >/dev/null
        echo "VAD threshold $1 (until the service restarts; set my.noiseFilter.vadThreshold to keep it)"
      fi
    '';
  };
in {
  options.my.noiseFilter = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the RNNoise mic filter and record numen/Voxtype from it.";
    };
    nodeName = lib.mkOption {
      type = lib.types.str;
      default = "noise_filtered_mic";
      readOnly = true;
      description = "PipeWire node name of the filtered source.";
    };
    # Voice probability (0-99) below which RNNoise mutes the audio outright,
    # on top of its denoising. Higher filters more but can drop quiet words
    # (cut-off dictation, missed short commands). Tune per host with
    # noise-filter-vad, then set the value here.
    vadThreshold = lib.mkOption {
      type = lib.types.ints.between 0 99;
      default = 50;
    };
    # Keep the gate open this long after voice stops (word endings).
    gracePeriodMs = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 200;
    };
    # Also let through this much audio before voice is detected (word
    # starts). Delays the filtered audio by the same amount.
    retroactiveGraceMs = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 50;
    };
    # Environment for services that should record from the filtered source.
    # The PipeWire ALSA plugin reads PIPEWIRE_NODE as its target; if the
    # filter isn't running, WirePlumber falls back to the default mic.
    serviceEnv = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      default = lib.optional cfg.enable "PIPEWIRE_NODE=${cfg.nodeName}";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [noiseFilterVad];

    systemd.user.services.noise-filter = {
      Unit = {
        Description = "RNNoise-filtered microphone (PipeWire filter-chain)";
        After = ["pipewire.service" "wireplumber.service"];
        BindsTo = ["pipewire.service"];
        X-Restart-Triggers = ["${filterConf}"];
      };
      Service = {
        ExecStart = "${pkgs.pipewire}/bin/pipewire -c ${filterConf}";
        Restart = "on-failure";
        RestartSec = 3;
      };
      Install.WantedBy = ["pipewire.service"];
    };
  };
}
