# niri workspaces

On Fedora desktop, `Mod+Shift+Delete` toggles hands-free monitor focus. This is
a one-press toggle. While enabled, the eMeet tracks sustained head turns and
focuses the corresponding monitor. [Head tracking setup](echo-show-camera-plan.md#hands-free-focus-on-fedora)

## Video playback on Fedora desktop

mpv uses Wayland shared-memory output (`vo=wlshm`) on Fedora desktop.
Its GPU renderers fail to initialize with the Nix graphics drivers on this
NVIDIA machine, and the DMA-BUF fallback fails to upload video frames. The
shared-memory renderer plays the saved OBS recordings using software scaling.
[mpv video outputs](https://mpv.io/manual/stable/#video-output-drivers)

## Startup column order

`dotfiles/.config/niri/scripts/arrange-columns.sh <workspace> <app-id>...` waits for the listed
apps to open on a named workspace and moves them into that left-to-right order, since startup
apps finish loading in random order. Each host's `*-config.kdl` calls it for the `org-mode`
workspace:

- Desktop: Dux Calendar, Emacs (Org Mode), Dev Dashboard, then FUTO Notes.
- Laptop: Emacs (org mode), Dev Dashboard, FUTO Notes, then Dux Calendar.

On the desktop's left monitor, `passwords` sits immediately below `org-mode`.
Konsole starts on `utilities` below `passwords`, and XWayland Video Bridge has
its own workspace below `utilities`.

Keyguard replaces KeePassXC as the password manager and is installed from Flathub.
It starts on login and opens maximized on the desktop’s `passwords` workspace,
or in a half-width column on the laptop’s `utilities` workspace. `Mod+P` and the
KMonad password-manager shortcut focus its existing window or start it if needed.
niri blocks its window from screen capture, as it did for KeePassXC.

`rbw` is also installed through Nix for command-line access to Vaultwarden.
Set your server URL and account email locally with `rbw config set base_url
https://vaultwarden.example.com` and `rbw config set email you@example.com`,
then run `rbw login` to authenticate and `rbw sync` to download the vault.
Use your actual server URL and email in place of the examples.

Dev Dashboard starts at login in Chromium app mode, which hides the tabs and address bar.
niri opens it as a maximized column on `org-mode` so the DMS panel and normal gaps stay
visible. The startup command and the Vicinae **Dev Dashboard** entry share the launcher in
`modules/home/desktop-niri.nix`. Chromium gives the app window the site-derived ID
`chrome-code.rockhopper-paradise.ts.net__-Default`. The workspace rule, both startup
ordering commands, and the launcher use that ID to find the window while the page is loading.
The dashboard stores its session in a dedicated Chromium profile at
`${XDG_DATA_HOME:-$HOME/.local/share}/chromium/dev-dashboard`. If you were signed in through
the old Firefox kiosk profile, you may need to sign in again on first launch.

That profile is separate from your normal Chromium profile, so it doesn't share its
extensions. `programs.chromium.extensions` can't help here because it only installs into the
default profile. Instead, `desktop-niri.nix` writes
`chromium/dev-dashboard/External Extensions/<id>.json` under `XDG_DATA_HOME`. Chromium reads
that folder inside whatever `--user-data-dir` it's given, and uses it to install Vimium C
(`hfjbmagddngcpeloejdejnfgbamkjaeg`) from the Web Store on the next launch. To add another
extension, add another file there named after its Web Store ID. Vimium C settings aren't
synced, so export/import them from your main profile if you've customized them.

The same script puts herdr-app left of kitty on the `terminal` workspace (both hosts). herdr-app is
started by `spawn-at-startup "herdr-app"` in the shared `config.kdl` and sent to `terminal`
(maximized, unfocused) by a window rule in each host config, so herdr is ready next to kitty after
boot. The two arrange calls run one after the other in a single `spawn-sh-at-startup`, because the
script moves windows by focusing them and two copies running at once would move the wrong window.

App-ids are matched case-insensitively. Emacs's app-id is `emacs` (lowercase), and the configs
pass `Emacs`, so with exact matching the script never found the Emacs window and Emacs was left
wherever it happened to open, usually to the right of FUTO Notes.

## Paste the dev dashboard prompt

`Mod+Z` (one-handed) or the numen phrase "prompt paste" runs `paste-prompt`
(script in `dotfiles/.config/niri/scripts/paste-prompt.sh`, packaged in
`modules/home/desktop-niri.nix`). It reads the next-step prompts from the dev
dashboard's `/api/status`, the same text its Copy prompt button copies, so it works
without hovering over the button. That matters for voice and, later, Home Assistant.

Which prompt:

- The project the focused herdr agent is working in, if it has a prompt. herdr-app's
  focused pane (`herdr-app status`, `herdr-app ls`) gives the terminal, `hc get` gives
  its working directory, and the deepest folder named like a dashboard project wins
  (so `.../rifferr/src` is `rifferr`). This works for spaces on another machine
  (`code`), because hc reports the remote directory. It doesn't work for a local
  terminal where you typed `ssh code`: hc only sees the local `ssh` process, so it
  falls through to the rules below. Open remote work as a herdr space on the machine
  instead.
- Otherwise, if one project has a prompt, that one. If several do, Vicinae opens a
  numbered picker (`vicinae dmenu`).
- None, or the dashboard is unreachable: a notification, nothing pasted.

It copies the prompt with `wl-copy`, focuses the herdr-app window and runs
`herdr-app do terminal.paste`, which pastes into herdr's focused terminal. It does not
press Enter, so you can check the prompt first. An earlier version sent Ctrl+Shift+V
through `dotoolc`, but when started from Mod+Z the Super key was still held, so herdr
got Super+Ctrl+Shift+V and nothing was pasted. herdr's paste command needs no keys.
`paste-prompt <project>` or `paste-prompt <N>` skips the picker and the focused-agent
match, for callers such as Home Assistant that can't use the picker. N counts only
projects that have a prompt, in the order the dashboard API returns them, and matches the
picker's numbers ("prompt paste two" in numen). Projects hidden in the dashboard UI still
count, because hiding is a browser-only setting the API doesn't see. Reading the dashboard
API instead of clicking the button also avoids the stale `.plans/next.md` problem:
projects live on the code VM, not this machine.

After pasting it checks the agent against the dashboard's suggestion, because a
next step planned for one model/effort is easy to start in a session left on another:

- If the focused agent is in a different project than the prompt's (it fell back to
  the only prompt or you picked another), an urgent notification says so.
- For Claude Code, `~/.claude/sessions/<pid>.json` (pid of the terminal's foreground
  process) names the session, and the last reply in its transcript
  (`~/.claude/projects/*/<session>.jsonl`) has `message.model` and `effort`. On another
  machine these are read with `hc exec --on <machine>`. If the model (compared without
  the `claude-` prefix, date suffix or `[1m]`) or effort differs from the dashboard's
  `Claude Code: <model> · <effort>` line, an urgent notification shows both. A
  `/model` or `/effort` change takes effect in this check only after the next reply.
- If it can't tell (another harness, an `ssh` terminal, a session with no reply yet),
  it shows the suggested models as a reminder instead. A suggested plan mode is always
  mentioned.

The urgent notifications are sent with `-t 5000`. DMS keeps critical popups on screen
until you dismiss them (`notificationTimeoutCritical` defaults to 0), but it honors an
app's own timeout. When that timeout runs out it hides only the popup, so after 5 seconds
the warning is still in the notification center. They stay critical, so they still play
the critical sound and get through Do Not Disturb.

These are internal Claude Code files, not an API. If a Claude Code update moves them,
the check quietly falls back to the reminder.

## Window rules

- Zen (the default browser) launches at startup on the `browser` workspace.
  Regular Zen windows always open as maximized columns with niri's gaps and panel
  visible. Picture-in-Picture opens floating.
- The desktop's portrait outputs use full-width tiled columns. Their startup helper also
  expands narrow columns already there or moved there, including when a whole workspace
  changes outputs. This prevents niri from carrying a half-width column over from the
  center monitor. The width respects the normal gaps and struts, and the helper resizes
  by window ID so it leaves keyboard focus alone. The center output still defaults to
  half-width columns.
- FreeRDP (`win-vm`): titles starting with `FreeRDP: ` open tiled and maximized instead of as a fixed-size floating window, so the Windows VM fills a normal column. See `docs/remote-desktop.md`.
