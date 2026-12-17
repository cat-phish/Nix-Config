# Rebuild and deploy scripts

The scripts in `dotfiles/.scripts/` that switch a Nix configuration all take `--rollback`, and
each one has the exact rollback command in a comment at the top of the file, so a bad switch can
be undone without looking anything up.

| Script | What it switches | `--rollback` runs |
|---|---|---|
| `nix-rebuild-home` | Home Manager on this machine | the previous generation's `activate` script |
| `nix-rebuild-system` | NixOS on this machine | `sudo nixos-rebuild switch --rollback` |
| `nix-rebuild-full` | both | both of the above, system first |
| `nix-deploy-code` | the agent VM (see `code-vm.md`) | `ssh -t code-admin sudo nixos-rebuild switch --rollback` |

Home Manager has no `--rollback` of its own. The previous generation is the second line of
`home-manager generations` (the first is the current one), and running its `activate` switches
back to it:

```sh
"$(home-manager generations | sed -n 2p | awk '{print $NF}')/activate"
```

`--rollback` skips everything else the script does (git sync, commits, builds), so it works
offline and never touches the repo. Rolling back doesn't change the repo either: the next
rebuild switches forward to whatever is committed again.

## Nix download buffer

Big updates printed `warning: download buffer is full; consider increasing the
'download-buffer-size' setting`, which means downloads paused while Nix caught up on unpacking.
The buffer is raised from 64 MiB to 512 MiB (it uses up to that much RAM while downloading).

- **Fedora:** `update-system` adds the line to `/etc/nix/nix.conf` once and restarts
  `nix-daemon`. Home Manager can't do it, because the daemon ignores this setting from users who
  aren't trusted.
- **NixOS:** set by `nix.settings.download-buffer-size` in `configuration.nix`.

## Desktop apps

Home Manager installs Thunderbird from Nixpkgs on the desktop and laptop for email.

On both Fedora hosts, Home Manager installs scrcpy from Nixpkgs for mirroring and controlling
Android devices. Run `scrcpy` with USB debugging enabled on the connected device.

## Flatpaks

Home Manager installs OTPClient from Flathub on the desktop and laptop for managing
two-factor authentication codes.

## AppImages

`update-system` downloads and updates the AppImages listed in
`dotfiles/.apps/appimages/appimages.conf` (the file's header explains the keys).

- **Macro Deck** (turns a phone or browser into a macro button pad) is installed this way because
  it isn't in nixpkgs. Its keyboard and mouse actions and focused-app detection use X11, so under
  niri they only reach some apps. See its
  [compatibility page](https://docs.macro-deck.app/guide/compatibility/).
