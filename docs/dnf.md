# dnf packages on the Fedora hosts

dnf packages are declared in Nix like Nix packages, so the desktop and laptop stay in sync without
both getting everything. Home Manager doesn't install them. `dotfiles/.scripts/dnf-sync` reads the
merged list with `nix eval` and asks before installing or removing anything. All of this is ignored
on NixOS.

## Declaring packages

Set `my.fedora.dnf` (defined in `modules/home/fedora-dnf.nix`) in any bundle or host file. Lists
from every imported module are merged, so a host gets the dnf packages of the bundles it imports:

```nix
# modules/home/common.nix: every Fedora host
my.fedora.dnf = {
  coprs = ["gagbo/kitty-latest"];
  packages = ["zsh" "kitty" "wireguard-tools"];
};

# hosts/fedora-laptop-home.nix: this machine only
my.fedora.dnf.packages = ["fprintd" "fprintd-pam"];
```

| Option | Meaning |
|---|---|
| `packages` | Packages to keep installed (names or anything dnf can resolve, checked with `rpm -q --whatprovides`) |
| `coprs` | COPRs to enable, `"owner/project"` |
| `repoFiles` | `.repo` URLs, added with `dnf config-manager addrepo` if `/etc/yum.repos.d/<file>` is missing |
| `ignore` | Globs that `--save` never offers (setup-script packages, kernels, nix, git...) |
| `swaps` | Renamed packages, `{ old = "new"; }`: if old is installed, `dnf swap old new` instead of installing new |

Current declarations live in `common.nix`, `desktop-niri.nix` (niri, DMS from `duxlabs/dms`),
`app-tailscale.nix`, `app-wireguard-tray.nix`, `dev-environment.nix` and `hosts/fedora-laptop-home.nix`.

`repoFiles` also takes a local path. A repo that publishes no `.repo` URL can be written with
`pkgs.writeTextDir "<name>.repo"` and passed as `"${dir}/<name>.repo"`, which keeps the basename
clean for the `/etc/yum.repos.d` check. `dev-environment.nix` does this for MongoDB 7.0
(`mongodb-org`, `mongodb-mongosh`, `mongodb-database-tools`): the nixpkgs `mongodb` builds from
source and takes too long, and the database course projects need the server, `mongosh` and
`mongoimport`. Spark comes from Nix instead (`pyspark` in the Python env, which includes
`spark-submit`).

Packages saved by the capture step are stored in `setup/dnf-saved.json` (`packages.common`,
`packages.<host>`, `ignore.<host>`), which the module merges in. You can move an entry from there
into a bundle by hand at any time.

## Commands

```sh
fedora-install <pkg>...  # sudo dnf install, then choose where to keep each package
dnf-sync --status        # show what would be saved / installed / removed, change nothing
dnf-sync --save [pkg...] # sort packages you installed by hand (no sudo)
dnf-sync --apply         # repos, installs, removals (sudo)
```

### fedora-install

Use it instead of `sudo dnf install`. Arguments starting with `-` go to dnf as options. When the
install succeeds, each package gets the same `c/h/i/s` prompt as `--save` (below) and is written to
`setup/dnf-saved.json`. Package specs that aren't plain names (`'pkgconfig(gtk4)'`,
`/usr/bin/foo`) are recorded under the name of the package that provides them. Packages that were
already installed are offered too, so `fedora-install foo` also tracks something you installed
before. Packages already declared are reported and skipped. Groups (`@name`) and `.rpm` files are
installed but not tracked. It runs `dnf-sync --save <names>`, which skips the history and ignore
checks for the packages you name. Commit the JSON afterwards, or let `update-system` do it.

`update-system` runs `--save` before its commit prompt, so saved entries get committed and pushed,
and `--apply` after `dnf upgrade`. `init.sh` runs `--apply` right after the first Home Manager
switch.

All prompts are plain terminal input. Without a terminal, dnf-sync only reports.

### --save (capture manual installs)

Candidates are packages installed with reason "user" in dnf history after the OS image/installer
transactions, that are still installed and not already declared or ignored. Packages installed from
a local `.rpm` file (repo `@commandline`) are left out: no repo has them, so `--apply` on the other
host couldn't install them. This covers the `*craft` apps, which ArtCraft Launcher (an AppImage)
installs as RPMs.

If a package matches the section name or `name` of an entry in `appimages.conf` (ignoring case,
spaces and dashes), a warning is printed above its prompt, so you don't keep a second dnf copy of an
app you already have as an AppImage. `C`/`H` (all remaining) skips these per-package warnings, so
check the list it shows before confirming.

You make one choice per package:

```
  c  save to common (all Fedora hosts)
  h  save to fedora-laptop only
  i  ignore on fedora-laptop (never ask again)
  s  skip (ask next time; Enter does the same)
  C/H/I/S  same for this and all remaining (asks to confirm)
  r  start over from the first package
  q  stop (rest skipped)

[1/12] chromium            [c/h/i/s] c
[2/12] clang               [c/h/i/s] h
[3/12] golang              [c/h/i/s] I
```

Uppercase lists the packages it would cover and asks `Confirm? [y/N]`; answering no goes back to
the current package. After the last package you get a summary and `Save? [Y/n/r=start over]`.
Nothing is written before that, and `r` (at a package or at the Save prompt) throws away this
run's choices and starts again from the first package.

Each package can only end up in one place:
- saved to **common** → removed from every host list and every ignore list;
- saved to **this host** → removed from this host's ignore list.

`--status` (and `--save`) also warn about contradictions in `setup/dnf-saved.json` from hand edits:
a package in both `common` and a host list, or saved and ignored for the same host.

### --apply

1. Enables missing COPRs and repo files. It never removes repos.
2. **Install:** lists declared packages that aren't installed, then asks
   `Install all? [Y/n/p=pick]`. `p` asks for numbers (`1 3-4`). If a `swaps` entry's old package
   is installed, it's shown as "new (replaces old)" and swapped. Installs use
   `--skip-unavailable`, because otherwise one name that no enabled repo has (`zoom` once did
   this) makes dnf install nothing. Each package that didn't install is reported. Skipped packages stay declared and
   are offered again.
3. **Remove:** lists packages that were in the last applied list
   (`~/.local/state/dnf-sync-applied.json`) but aren't declared any more and are still installed,
   then asks `Remove all? [y/N/p=pick]` (default no). `dnf remove` runs without `-y`, so you see
   which dependents go with them. Removals you decline stay pending and are offered on every run
   until you confirm them or put the package back in the config. The first run (no snapshot) never
   removes anything.

## Not managed here

- `nix` (petersen/nix COPR) and `git`: `init.sh` installs them before the flake can be evaluated.
- The `setup/*.sh` scripts (nvidia, steam, docker, xone, gamemode, kmonad, secureboot) do more than
  install packages, so they stay scripts. Their packages are in the module's built-in `ignore` list.
