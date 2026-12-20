# Browsers

Zen is the default browser on every desktop and laptop, configured in
`modules/home/utilities.nix`. Home Manager sets the browser environment variable
and updates web link and HTML file associations on switch, preserving other
applications' file associations. Firefox is still installed.

- **Zen** (Firefox fork) comes from the `zen-browser` flake input, because it isn't in nixpkgs.
  Its Home Manager module provides `programs.zen-browser`. The `beta` channel is used;
  `twilight` and `twilight-official` are the others.
- **Floorp** (Firefox fork) is the `one.ablaze.floorp` Flatpak, because `floorp-bin` was removed
  from nixpkgs.
