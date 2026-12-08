# niri workspaces

## Startup column order

`dotfiles/.config/niri/scripts/arrange-columns.sh <workspace> <app-id>...` waits for the listed
apps to open on a named workspace and moves them into that left-to-right order, since startup
apps finish loading in random order. Each host's `*-config.kdl` calls it for the `org-mode`
workspace:

- Desktop: Emacs (org mode), Dev Dashboard, then FUTO Notes. Dux Calendar has its own `calendar` workspace.
- Laptop: Emacs (org mode), Dev Dashboard, FUTO Notes, then Dux Calendar.

Dev Dashboard starts at login in Chromium app mode, which hides the tabs and address bar.
niri opens it as a maximized column on `org-mode` so the DMS panel and normal gaps stay
visible. The startup command and the Vicinae **Dev Dashboard** entry share the launcher in
`modules/home/desktop-niri.nix`. Its dedicated `dev-dashboard` app ID lets niri place and
order it while the page is loading, and lets the launcher focus the existing window.
The dashboard stores its session in a dedicated Chromium profile at
`${XDG_DATA_HOME:-$HOME/.local/share}/chromium/dev-dashboard`. If you were signed in through
the old Firefox kiosk profile, you may need to sign in again on first launch.

The same script puts herdr-app left of kitty on the `terminal` workspace (both hosts). herdr-app is
started by `spawn-at-startup "herdr-app"` in the shared `config.kdl` and sent to `terminal`
(maximized, unfocused) by a window rule in each host config, so herdr is ready next to kitty after
boot. The two arrange calls run one after the other in a single `spawn-sh-at-startup`, because the
script moves windows by focusing them and two copies running at once would move the wrong window.

App-ids are matched case-insensitively. Emacs's app-id is `emacs` (lowercase), and the configs
pass `Emacs`, so with exact matching the script never found the Emacs window and Emacs was left
wherever it happened to open, usually to the right of FUTO Notes.

## Window rules

- Regular Firefox windows open as maximized columns with niri's gaps and panel visible. At
  startup they go to the `browser` workspace. Picture-in-Picture opens floating.
- Desktop windows default to full-width columns so new tiled windows fill the portrait
  outputs. The center output explicitly defaults to half-width columns.
- FreeRDP (`win-vm`): titles starting with `FreeRDP: ` open tiled and maximized instead of as a fixed-size floating window, so the Windows VM fills a normal column. See `docs/remote-desktop.md`.
