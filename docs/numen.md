# Numen voice control and dictation

Numen handles voice **commands** (Vosk, phrase files in `dotfiles/.config/numen/phrases/`).
**Dictation** (typing prose) is Voxtype: see `docs/dictation.md`.

Everything here is in `modules/home/app-numen.nix`, imported by `modules/home/common.nix`, so
every host gets it (fedora-desktop and fedora-laptop included).

## Contents

1. [Starting and stopping](#starting-and-stopping)
2. [Voice commands](#voice-commands)
3. [Dictation](#dictation)
4. [Files](#files)
5. [Setting up a new machine](#setting-up-a-new-machine)
6. [Troubleshooting](#troubleshooting)

---

## Starting and stopping

Numen runs as the `numen` systemd user service. It is **not** started at login. The tray icon
(`numen-tray`) is, so you start numen when you want it.

**Tray icon** (microphone in the DMS tray):

| Icon | State |
|---|---|
| grey with a slash | stopped |
| grey outline | stopping |
| blue | starting (loading the model; not listening yet) |
| green | running, awake |
| amber with a "z" | running, asleep |
| purple | running, ignoring speech during an Assist session or after a local wake-word match |

**Mod+Delete:** start / stop numen (the tray icon stays and shows the state).

- Left click: start / stop numen
- Middle click: sleep / wake
- Right click: menu (status, start/stop, restart, sleep/wake, show log, quit tray)

**"Numen" launcher entry** (Mod+Space or fuzzel): starts numen, and brings the tray icon back
if it was quit or killed.

**From a terminal:**

```sh
numen-mode on        # start numen (and the tray if needed)
numen-mode off       # stop numen; the tray stays
numen-mode power     # on if stopped, off if running (Mod+Delete)
numen-mode sleep     # only listen for "wake up"
numen-mode wake
numen-mode ignore 20 # ignore speech for 20s, then go back
numen-mode status    # awake / asleep / ignoring
journalctl --user -fu numen   # numen's log (also "Show log" in the tray)
```

A numen started by hand in a terminal is detected too; the tray shows it and can stop it.

## Voice commands

Phrase files: `dotfiles/.config/numen/phrases/*.phrases`. A few that control numen itself:

| Say | Does |
|---|---|
| `sleep` | sleep mode: ignore everything except "wake up" |
| `wake up` | back to normal |
| `alexa …` or `hey jarvis …` | ignore speech for 20s so Echo commands and replies don't run Numen commands |
| `newman off` | stop numen (say it like "numen off"; "numen" isn't in Vosk's vocabulary) |

On Fedora desktop, say **head tracking on** or **head tracking off** while Numen
is awake. These commands use the same webcam toggle as the DMS tray and Echo Show.
[Head tracking setup](echo-show-camera-plan.md#hands-free-focus-on-fedora)

**Claude Code** (`programming.phrases`): "slash clear", "slash compact", "slash resume",
"slash review" (`/code-review`), "slash model", "slash context", "slash init" and "slash help"
type that slash command. "mode switch" presses Shift+Tab (cycle normal/auto-accept/plan mode),
"rewind" presses Escape twice (rewind or edit the previous prompt); "escape" alone still
interrupts. The slash phrases use a `slash` prefix because bare "clear" already clears modifiers
(`control.phrases`), and they don't press Enter (say "enter") so a misheard phrase can't wipe
the session context.

Sleep mode loads `~/.config/numen/sleep.phrases`, which is generated at build time from
`dotfiles/.config/numen/sleep-filler.words` plus every word in the phrase files, so random
speech doesn't wake it.

**Dev dashboard prompt** (`environment.phrases`): "prompt paste" runs `paste-prompt` ("prompt paste one/two/three" picks by number), which pastes the next-step prompt into herdr, like Mod+Z: the focused agent's project when it has one, with a notification if the agent's model or effort differs from the suggested one. It is not "paste prompt" because "paste" is already a phrase. See `docs/niri.md`.

**herdr-app** (`environment.phrases`): "agent up/down" and "space up/down" switch herdr-app agents and spaces through `herdr-app do`, so they work without focusing the app. See `docs/herdr.md`.

**Typing text:** "say <words>" types the words using numen's own Vosk transcription, and
"snake say", "camel say", "title say"... type them formatted (`voice.phrases`). If the whole
transcript is a single filler word (the, a, an, uh, um, huh, hmm, ah, oh, and), nothing is
typed: that's what Vosk makes of noise when a transcribe phrase is triggered by accident.
Longer dictation is Voxtype ("dictate", see below).

**Echo wake words** "alexa" and "hey jarvis" use `@transcribe` in `control.phrases` so Numen
swallows the rest of the utterance, such as "hey jarvis, turn off the lights". If you pause
after the wake word, Numen swallows the next utterance. It then runs `numen-mode ignore`,
which loads `~/.config/numen/ignore.phrases` for 20 seconds before running `numen-mode restore`.
While ignoring, either wake word said on its own restarts the timer. Sleep, wake, dictate
and off cancel the timer. This local check also covers devices that don't report
their listening state to Home Assistant.

On Fedora desktop, Home Assistant pauses Numen when the Echo Show hears **Hey Jarvis**
or either Echo Dot hears **Alexa**. The pause lasts through the spoken answer and
ends when all three Assist satellites finish. An Assist pause takes over from the
local 20-second timer and expires after 90 seconds without a new signal, so a dropped
connection cannot leave Numen paused indefinitely. Sleep mode resumes as sleep,
and Voxtype's **stop dictating** command stays available during the pause.
[Home Assistant automation and Fedora switch](lnxlink.md#pause-numen-during-voice-assist)

## Dictation

Say **"dictate"** (or press Mod+D) to start Voxtype, talk, then say **"stop dictating"** (or
press Mod+D). Meanwhile numen loads `~/.config/numen/dictating.phrases` (`numen-mode
dictating`), which, like sleep mode, holds only the stop phrase plus decoy words. Afterwards
`numen-mode restore` puts it back in the mode it was in. Details: `docs/dictation.md`.

The Vosk `@transcribe` phrases ("say …", "snake say …" etc. in `voice.phrases`) still type
short text through numen itself.

## Files

| File | What |
|---|---|
| `modules/home/app-numen.nix` | services, `numen-mode`, sleep/dictating phrase files, desktop entry |
| `modules/home/numen-tray.py` | tray icon |
| `dotfiles/.config/numen/phrases/` | numen voice commands |
| `dotfiles/.config/numen/sleep-filler.words` | extra decoy words for sleep and dictating modes |
| `dotfiles/.config/niri/config.kdl` | Mod+D (dictation) and Mod+Delete (on/off) bindings |
| `pkgs/numen.nix` | builds numen from `numen-src`, applies the local fixes below |
| `pkgs/numen-unk.patch` | `[unk]` noise rejection and timestamped phrase log (see below) |
| `$XDG_RUNTIME_DIR/numen-phrases.log` | what numen matched, ran or ignored, with times; recreated each time numen starts (`--phraselog` in the service) |

User services: `numen` (on demand) and `numen-tray` (at login); `voxtype` is in
`docs/dictation.md`.

## Local package fixes

`pkgs/numen.nix` changes upstream numen in these ways:

- **`numen-unk.patch`: noise rejection.** Numen limits Vosk's grammar to the words in your
  phrases, so stock numen maps any speech or noise onto the nearest command: random "say",
  arrow keys, letters. The patch adds `[unk]` to the grammar (`vox/vox.go`, in
  `NewRecognizer` and `SetGrm`), so speech that isn't a phrase comes out as `[unk]`. In
  `numen.go`, a result containing `[unk]` drops the whole utterance instead of trying Vosk's
  next alternative, unless a `@transcribe` phrase ("say", "snake say"...) matched first; dropped
  utterances are logged as `(ignored: ...)`. The patch also puts the time at the start of each
  `--phraselog` line. Limit: short filler sounds can still match short commands (in a test,
  "um yeah I guess so" still ran "gust" and "oh"). In practice `[unk]` almost never wins: a
  session with several ghost "up", "left" and "say" commands logged no `(ignored: ...)` lines.
- **`numen-unk.patch`: empty best guess.** Numen asks Vosk for 3 alternatives per utterance.
  When the best one is empty (Vosk's verdict on noise), stock numen skips it and runs the next
  alternative. That ran ghost commands: a lone "oh" (types `o`) with no score line in the log.
  The patch drops the utterance instead and logs `(ignored: best guess empty, next: ...)`.
- **`numen-unk.patch`: score gate.** Because `[unk]` rarely wins, the patch also checks Vosk's
  score for each command utterance (the `confidence` of the top alternative; numen asks for 3).
  Every utterance is logged as `(score <top>, <seconds>s: <text> | next <score>: <text>)`
  (the score grows with length, so long noise heard as "the" scores high), and when the top
  score is below `NUMEN_MIN_CONFIDENCE` (set in the service from `minConfidence` in
  `modules/home/app-numen.nix`; 0 = off) the utterance is dropped and logged with
  `| ignored: low score`. Added because ghost arrow keys and "say" kept firing with nobody
  talking; lowering mic gain doesn't help, since Vosk has no loudness threshold and largely
  cancels out input volume. The score applies only to commands, not to what a transcribe
  phrase types.
- **`postPatch`: filler-word filter.** A transcribe phrase triggered by noise transcribes that
  noise, which Vosk hears as "the". A rule added to `scripts/tweak` empties the transcript when
  it is one filler word (the, a, an, uh, um, huh, hmm, ah, oh, and), so nothing is typed.

If a `numen-src` update makes the patch fail, make it again: copy `numen.go` and `vox/` from the
new source, re-apply the changes, and `diff -ru` the two copies into `pkgs/numen-unk.patch`. If
`substituteInPlace` fails, upstream changed the `{ print; print line }` line in `scripts/tweak`.

## Setting up a new machine

Home Manager installs numen itself: `pkgs/numen.nix` builds `numen`/`numenc` from the
`numen-src` flake input (upstream master, updated by `nix flake update` / `update-system`) with
the prebuilt libvosk and the `en-us-0.22-lgraph` Vosk model, and links its helper scripts to
`~/.config/numen/scripts` (used by `voice.phrases`). If an update fails with a hash mismatch on
`numen-…-go-modules`, upstream changed its Go dependencies: paste the "got:" hash into
`vendorHash` in `pkgs/numen.nix`. Still needed outside this repo on Fedora:

- the uinput udev rule (`/etc/udev/rules.d/80-dotool.rules`) and your user in the `input` group
  (dotool itself comes from nixpkgs)

Then `home-manager switch --flake ~/.nix#jordan@<host>` and log out and back in (or
`systemctl --user start numen-tray`).

## Troubleshooting

- **Tray icon missing:** launch "Numen" from the launcher, or `systemctl --user start numen-tray`.
- **Numen shows "failed" after stopping:** expected. Numen often hangs while exiting, so the
  service kills it after 2 s, which systemd records as a failed stop. Starting it again works.
- **Started, but commands don't work yet:** wait for the icon to turn green (blue = still loading).
- **Dictation:** see the troubleshooting section of `docs/dictation.md`.
- **Commands or words firing on their own:** see what numen matched or ignored, and when:
  `tail -f $XDG_RUNTIME_DIR/numen-phrases.log`. The `[unk]` patch catches most stray speech
  (see "Local package fixes"); a short phrase that keeps misfiring needs a longer name. Each
  utterance's `(score ...)` line shows how close a ghost was to real speech: raise
  `minConfidence` in `modules/home/app-numen.nix` above the ghosts' scores (and below your real
  commands'), switch, and restart numen.
- **Ghost "the" typed:** a transcribe phrase ("say"...) was triggered by noise. The filler
  filter should stop it typing anything; if another word gets through, find it in the phrase
  log and add it to the filter in `pkgs/numen.nix`.

## Noise filter

numen records from the RNNoise-filtered mic (`PIPEWIRE_NODE=noise_filtered_mic` on the
service), so background noise is removed before Vosk hears it. On Fedora the service also sets
`ALSA_PLUGIN_DIR`, so Nix alsa-lib can load the PipeWire ALSA plugin. Strictness and tuning:
`docs/noise-filter.md`.
