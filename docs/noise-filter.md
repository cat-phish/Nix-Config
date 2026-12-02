# Noise-filtered mic (RNNoise)

numen (voice commands) and Voxtype (dictation) record from a noise-filtered copy of the
default mic instead of the raw one. Everything is in `modules/home/noise-filter.nix`,
imported by `modules/home/common.nix`, so every host gets it.

## Why

Background noise made voice input unreliable:

- **Dictation cut-offs on the laptop.** The X1 Carbon's digital mic runs a DSP compressor
  (`Dmic0 Capture DRC`) that lifts a quiet room to peaks of -28 to -20 dBFS. Voxtype's
  silence auto-stop needed a -15 dBFS threshold there to ever stop, so quieter words counted as
  silence and the 2 s timeout cut recordings off. The timeout was raised to 4 s as a workaround.
- **numen** snaps stray sounds to short commands (see `docs/numen.md`).

With the noise removed before either app hears it, the laptop uses the normal -38 dBFS
threshold and the timeout is back to 2 s (see `docs/dictation.md`).

## How it works

- A `noise-filter` user service runs `pipewire -c <config>` with PipeWire's filter-chain
  module and the RNNoise LADSPA plugin (`rnnoise-plugin`, "noise-suppression-for-voice"). It is
  a separate PipeWire client, so it works the same with Fedora's PipeWire daemon and on NixOS,
  and both the binary and the plugin come from Nix (no dnf package, no mixing Nix plugins into
  dnf's PipeWire).
- It reads the default mic (`noise_filter.capture`) and offers a source called
  **"Noise-filtered mic"** (node `noise_filtered_mic`), mono, 48 kHz (PipeWire resamples).
- The `numen` and `voxtype` services set `PIPEWIRE_NODE=noise_filtered_mic`, which the
  PipeWire ALSA plugin uses as its target. If the filter isn't running, WirePlumber falls back to
  the default mic, so voice input still works, unfiltered.
- On Fedora, numen also gets `ALSA_PLUGIN_DIR` (as Voxtype already did), so Nix alsa-lib can
  load the PipeWire ALSA plugin and honours `PIPEWIRE_NODE`.
- The RNNoise controls (VAD threshold etc.) are params of the capture node
  (`noise_filter.capture`), not of `noise_filtered_mic`; `noise-filter-vad` reads and sets them
  there.
- The service is wanted by `pipewire.service`, so it starts with PipeWire at login. A
  `home-manager switch` doesn't start it in an already running session the first time: run
  `systemctl --user start noise-filter`, then `systemctl --user restart voxtype` (and numen if
  it's on).
- The filtered source is **not** made the default mic. Its input follows the default mic, so
  making it the default would feed it into itself. Other apps can pick "Noise-filtered mic"
  themselves (e.g. in pavucontrol or an app's audio settings).

## Settings

`my.noiseFilter.*`, per host in `hosts/<host>-home.nix`:

| Option | Default | What it does |
|---|---|---|
| `enable` | `true` | Run the filter and point numen/Voxtype at it. |
| `vadThreshold` | `50` | Voice probability (0-99) below which RNNoise mutes the audio outright, on top of its denoising. Higher removes more noise but can mute quiet words. |
| `gracePeriodMs` | `200` | Keep the gate open this long after voice stops (word endings). |
| `retroactiveGraceMs` | `50` | Also pass this much audio from before voice is detected (word starts). Delays the audio by the same amount. |

## Tuning the strictness

The goal is the highest `vadThreshold` that still keeps every word. Too high and quiet words
are muted: dictation stops early (muted words look like a pause) or loses words, and numen
misses short commands. 50 is RNNoise's default; tune each machine separately, since the mics
differ.

```sh
noise-filter-vad        # show the current value
noise-filter-vad 70     # try a value right away (lost when the service restarts)
```

For each value: dictate a few sentences quietly with Mod+D and pauses between them, and say a
few short numen commands with background noise (fan, music, typing). Go up in steps of about 10
until something gets cut off, then step back. Put the value in the host file, e.g.
`my.noiseFilter.vadThreshold = 70;`.

99 is the maximum (higher values are capped). TV or radio speech counts as voice, so it
mostly gets through even at 99; the threshold mainly removes non-speech noise.

Tuned so far: **fedora-laptop 99** (dictation and numen fine with the TV on), **fedora-desktop
99**.

If the dictation auto-stop still cuts off or never stops at a good VAD value, adjust
`my.dictation.speechThresholdDbfs` (`docs/dictation.md`).

## Troubleshooting

```sh
systemctl --user status noise-filter
journalctl --user -u noise-filter
pw-cli ls Node | grep -A3 noise_filtered_mic      # source exists?
pw-record --target noise_filtered_mic /tmp/f.wav  # listen to what numen/Voxtype hear
```

- **numen/Voxtype still hear noise.** Check the recording above. If the source is missing,
  they fell back to the raw mic: check the service log. Restart numen/Voxtype after the filter
  comes back (`systemctl --user restart voxtype numen`).
- **Words go missing.** Lower `vadThreshold` (try with `noise-filter-vad` first) or raise
  `retroactiveGraceMs`.
