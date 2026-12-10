# Browsers on trial

Both are set up in `modules/home/utilities.nix`, to try them out. Neither is the default browser.

- **Zen** (Firefox fork) comes from the `zen-browser` flake input, because it isn't in nixpkgs.
  Its Home Manager module provides `programs.zen-browser`. The `beta` channel is used;
  `twilight` and `twilight-official` are the others.
- **Floorp** (Firefox fork) is the `one.ablaze.floorp` Flatpak, because `floorp-bin` was removed
  from nixpkgs.
