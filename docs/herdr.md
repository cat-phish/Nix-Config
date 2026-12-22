# herdr-app

herdr-app (the GUI for herdr, from `herdr-desktop` in `modules/home/dev-environment.nix`) keeps its keybindings in `~/.config/herdr-app/keys.json`. That file is tracked at `dotfiles/.config/herdr-app/keys.json` and linked out of store (`mkOutOfStoreSymlink`), so edits made in the app land in the repo and get committed by the update scripts.

## Theme and settings

`settings.json` and `themes/` are tracked next to `keys.json` (`dotfiles/.config/herdr-app/`) and linked out of store the same way, so every machine gets the same look. Before this, only `keys.json` was synced, so the laptop never had the desktop's blue theme.

The theme is set by `"theme": "screenofdeath"` in `settings.json` (the blue theme in `themes/screenofdeath.json`). Picking a theme in the app's theme menu is stored per machine in `layouts/.state/main.json`, which herdr-app says not to edit and which isn't synced. Such a pick overrides `settings.json` on that machine only. To change the theme everywhere, change `settings.json` and commit it. To add a theme, drop a file in `themes/`.

## Keybindings

Custom bindings in the `global` section:

| Key | Action | Why |
|---|---|---|
| Ctrl+Shift+H / Ctrl+Shift+Left | `tab.prev` | Same as kitty (`kitty_mod` = ctrl+shift, `previous_tab`) |
| Ctrl+Shift+L / Ctrl+Shift+Right | `tab.next` | Same as kitty (`next_tab`) |
| Ctrl+Shift+J | `agent.next` | Agents on the down/up home-row keys, matching their vertical list |
| Ctrl+Shift+K | `agent.prev` | |
| Alt+Shift+J | `space.next` | Spaces on the same J/K keys with Alt instead of Ctrl |
| Alt+Shift+K | `space.prev` | |
| Ctrl+Shift+Q | `tab.close` | Same as kitty (`close_tab`) |
| Ctrl+Shift+W | `pane.close` | Same as kitty (`close_window`; a kitty window is a herdr pane). Ctrl+Shift+X also still closes a pane |
| Ctrl+Shift+Enter | `pane.split:right` | Same as kitty (`launch --cwd=current`, a new window in the current folder) |
| Ctrl+Alt+Shift+T | `tab.rename` | Same as kitty (`set_tab_title`). F2 still works |
| Ctrl+Alt+Z | `pane.zoom` | Same as kitty (`toggle_layout stack`, show one window) |
| Ctrl+Shift+F2 | `app.settings` | Same as kitty (`edit_config_file`). Ctrl+, still works |
| Ctrl+Shift+Y | `layout.switch` | Moved off Ctrl+Shift+L |
| Ctrl+Shift+M | `mod.open:picker` | Moved off Ctrl+Shift+K |

Until 2026-12-21 spaces were on Ctrl+Shift+J/K and agents on Ctrl+Shift+U/I. Agents moved to J/K because down/up matches their vertical list, which is the one switched most; spaces moved to Alt+Shift+J/K. Alt+Shift+J/K are taken by herdr-app before the terminal sees them, so programs inside (nvim, shells) can't use them.

kitty binds with no herdr-app equivalent, left out: `move_tab_forward`/`move_tab_backward` (herdr-app only has `tab.move` to an absolute position; drag tabs instead), `next_window`/`previous_window` (no pane cycling, use Ctrl+Alt+H/J/K/L), and kitty's font-size keys (Ctrl+Shift+- is split down here; use Ctrl+=/Ctrl+-).

The defaults still work alongside these: Ctrl+Tab / Ctrl+Shift+Tab, Alt+[ / Alt+] and Ctrl+PageUp/PageDown for tabs, and Alt+Up/Down for agents, and Ctrl+Shift+PageUp/PageDown for spaces.

These were chosen for the following reasons:
- niri binds only Super (`Mod`) combos, plus Ctrl+Print, Alt+Print and Ctrl+Alt+Delete, so Ctrl+Shift keys never reach the compositor.
- Shift+Tab is left unbound on purpose. Claude Code uses it to cycle modes and shells use it for reverse completion.
- Ctrl+Shift+U is IBus's Unicode-entry key, but IBus isn't running under niri here. It's unbound in herdr-app now, so nothing is lost if an input method takes it.
- nvim's buffer keys (Alt+Shift+H/L, Home/End) don't overlap with these.

## Caveats

- If herdr-app ever replaces a linked file (`keys.json`, `settings.json`) instead of writing through the link (for example after the `ctrl-alt-shift-escape` reset, which moves `keys.json` aside), that file in `~/.config/herdr-app/` becomes a plain file. Check with `ls -l`. Copy any changes you want to keep into the repo copy, delete the plain file, then run `home-manager switch` to restore the link.
- An invalid file is rejected and the reason is written to `~/.config/herdr-app/keys.error`.

## Voice control

numen phrases in `dotfiles/.config/numen/phrases/environment.phrases`:

| Say | Runs |
|---|---|
| `agent up` / `agent down` | `herdr-app do agent.prev` / `agent.next` |
| `space up` / `space down` | `herdr-app do space.prev` / `space.next` |

They call `herdr-app do`, which sends the command to the open window over `~/.config/herdr-app/herdr-app.sock`, instead of pressing the keys. That way they work while another window has focus, and they can't leave a stuck modifier. "Up"/"down" match the sidebar order and avoid "next", which is already a phrase (Ctrl+N). Tabs still use the key-press phrases `tab left` / `tab right` (Ctrl+Shift+H/L), which also work in kitty.

Note that the `herdr` CLI (herdr 0.9.x, `herdr agent ...`) talks to a different server (`~/.config/herdr/herdr.sock`) and doesn't see herdr-app's agents. Use `herdr-app do` or `hc` for the app.

## Sidebar order

The spaces list sits above the agents list (Herdr's default order; it was swapped, agents on top, until 2026-12-21 and moved back by preference). The order is set by the `sidebar-lists` children in the `main-copy` layout, a clone of the shipped `main` layout (shipped layouts are overwritten on every start). It is tracked at `dotfiles/.config/herdr-app/layouts/main-copy.json` and linked out of store, so every machine gets the same layout.

## Reordering pinned agents

The shipped agents list can pin an agent to the top (pin icon on hover), but pins stay in the order they were pinned and can't be moved. `main-copy` therefore draws the agents list with `agents-dnd`, a clone of the shipped `agents` mod (`herdr-app do mod.clone '{"name":"agents","as":"agents-dnd"}'`, herdr-app 0.1.10) with one addition: drag a pinned row onto another pinned row to move it there. A line shows where it will land; letting go anywhere else cancels. This works the same way the spaces list's drag-to-reorder does. Only pinned rows can be dragged, since the other rows are sorted by space or priority.

`main.js` and `mod.json` are tracked in `dotfiles/.config/herdr-app/mods/agents-dnd/` and linked out of store. herdr-app writes the other files in that folder (`gpui-kit.d.ts`, `jsconfig.json`) and they aren't tracked.

Things to know:

- Clones never get Herdr's updates. After a herdr-app update changes the shipped `agents` mod, diff it against `agents-dnd/main.js` and port the changes (or re-clone and re-apply the drag block, marked by its comment).
- Pins live in the mod's own storage, `~/.config/herdr-app/data/<mod>/store.json`. The existing pins were copied from `data/agents/` to `data/agents-dnd/` once when switching; on another machine, copy that file the same way (pins are per machine anyway).

## Setting up a machine: herdr-setup

Two things can't be plain linked files, so `.scripts/herdr-setup` applies them to the open herdr-app window:

1. **Which layout is shown.** herdr-app stores the choice in `~/.config/herdr-app/shared.json`, next to per-machine data (space colours keyed by space IDs), so that file isn't tracked. The script runs `herdr-app do layout.switch '{"name":"main-copy"}'`.
2. **herdr-nvim** ([ChmaraX/herdr-nvim](https://github.com/ChmaraX/herdr-nvim)), which provides the `herdr-nvim` and `herdr-nvim-header` mods the layout uses (Files panel, nvim pane, pane headers). Its installer has to copy its bundle and edit the app's keys and layout, so Nix can't just link the mods. Instead `pkgs/herdr-nvim.nix` pins upstream's prebuilt app bundle (the one its own `install.sh` downloads) and patches it to run on Nix's glibc, because the v1.4.0 binary needs GLIBC_2.43 and Fedora 43 has an older one. It's in `home.packages` (`dev-environment.nix`), and the script runs its `herdr-nvim app-install` from a writable temp copy, since the installer writes into the files it copies and store files are read-only. The installed copy in `~/.local/share/herdr-nvim/app/` runs against those store paths, so keep the package in `home.packages`.

Run `herdr-setup` with herdr-app open:

- once on a new machine, after the first `home-manager switch`;
- after bumping herdr-nvim. To update: change `version` in `pkgs/herdr-nvim.nix`, set `hash = ""`, run `home-manager build`, paste the hash Nix prints, switch, then run `herdr-setup`.

Running it again is safe. herdr-nvim's installer reports what it changed. It leaves `main-copy` alone when it already uses herdr-nvim. It also adds its keys where they are free (`cmd-e`, `cmd-o`, `cmd-shift-e`) and saves `keys.json` as a plain file, which breaks the link to the repo. So the script remembers the links to `keys.json`, `settings.json` and `main-copy.json` before installing, and afterwards puts back any the installer replaced. It prints what that drops. Dropping those keys loses nothing: `cmd` is Super on Linux, niri takes Super combos first, and Ctrl+Shift+E/O/R already do the same here.

If a `main-copy.json` already exists on a new machine, use `home-manager switch -b backup`.
