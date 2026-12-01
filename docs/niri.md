# niri workspaces

## Startup column order

`dotfiles/.config/niri/scripts/arrange-columns.sh <workspace> <app-id>...` waits for the listed
apps to open on a named workspace and moves them into that left-to-right order, since startup
apps finish loading in random order. Each host's `*-config.kdl` calls it for the `org-mode`
workspace:

- desktop: Emacs (org mode), then FUTO Notes. Dux Calendar has its own `calendar` workspace.
- laptop: FUTO Notes, Emacs, Dux Calendar.

The same script puts herdr-app left of kitty on the `terminal` workspace (both hosts). herdr-app is
started by `spawn-at-startup "herdr-app"` in the shared `config.kdl` and sent to `terminal`
(maximized, unfocused) by a window rule in each host config, so herdr is ready next to kitty after
boot. The two arrange calls run one after the other in a single `spawn-sh-at-startup`, because the
script moves windows by focusing them and two copies running at once would move the wrong window.

App-ids are matched case-insensitively. Emacs's app-id is `emacs` (lowercase), and the configs
pass `Emacs`, so with exact matching the script never found the Emacs window and Emacs was left
wherever it happened to open, usually to the right of FUTO Notes.

## Window rules

- FreeRDP (`win-vm`): titles starting with `FreeRDP: ` open tiled and maximized instead of as a fixed-size floating window, so the Windows VM fills a normal column. See `docs/remote-desktop.md`.
