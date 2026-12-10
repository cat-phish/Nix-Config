# Agent tooling for the `code` VM (code.vm.lan). This is the swappable layer: changing which agent CLI
# or multiplexer the VM runs should only mean editing this file.
{
  lib,
  pkgs,
  inputs,
  ...
}: let
  # TEMPORARY: codex fails to build on current unstable (aws-lc-sys wants a system AWS-LC), so
  # it comes from the nixpkgs-hold input, same as modules/home/dev-environment.nix. Move it back
  # into the list below once it builds again (see backlog.md).
  pkgs-hold = import inputs.nixpkgs-hold {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in {
  # Lets prebuilt Linux binaries run (pip wheels with C extensions, uv-downloaded Pythons,
  # npm packages that ship binaries). Without it they fail with "No such file or directory".
  programs.nix-ld.enable = true;

  # Rootless Docker: each user runs their own daemon (`docker`/`docker compose` just work,
  # no docker group, which would be root-equivalent). LAN egress is blocked outside the
  # guest by the Proxmox firewall, so container traffic is covered either way.
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true; # sets DOCKER_HOST for every user
  };
  # Rootless containers need subordinate UID/GID ranges for the user running them.
  users.users.agent.autoSubUidGidRange = true;

  environment.systemPackages = with pkgs; [
    # --- Agent CLIs ---
    antigravity-cli
    claude-code
    pkgs-hold.codex # held back, see the let block above
    opencode

    # --- Dev basics ---
    chromium # headless browser for tests; without it they get skipped
    fd
    gh
    gitleaks # repos' pre-commit hooks (barista-assistant, ~/.nix) refuse to commit without it
    jq
    nodejs_22
    pnpm # corepack can't enable it here: node's bin dir is in the read-only store
    pre-commit # repos' pre-commit hooks
    python3
    uv
    ripgrep
    tmux

    # --- herdr ---
    # herdr-core provides `hc`; herdr-app on the desktop attaches over SSH (`ssh agent@code.vm.lan hc connect`, or the `code` alias from docs/code-vm.md).
    herdr-core
  ];

  # Start herdr's core at boot for `agent` (linger is on, so its user manager starts
  # without a login) instead of waiting for the first client to connect.
  systemd.user.services.herdr-core = {
    description = "herdr core";
    unitConfig.ConditionUser = "agent";
    wantedBy = ["default.target"];
    after = ["network-online.target"];
    # The core runs for days and spawns every new terminal with its own environment. NixOS's
    # default unit PATH is pinned /nix/store paths from the boot generation; once a deploy and
    # GC delete those, new tabs fail with "cannot start a terminal". Use generation-independent
    # paths instead.
    environment = {
      PATH = lib.mkForce "/run/wrappers/bin:/etc/profiles/per-user/agent/bin:/run/current-system/sw/bin";
      SHELL = "/run/current-system/sw/bin/zsh";
    };
    serviceConfig = {
      # `hc server start` launches the core and returns; the core stays in this unit's cgroup.
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.herdr-core}/bin/hc server start";
      ExecStop = "${pkgs.herdr-core}/bin/hc server stop";
      TimeoutStartSec = 60;
    };
  };

  # Bounded nightly cross-repo research brief from ~/code/dev-workflow (`wf brief --run`,
  # Claude/sonnet). Runs at 04:00 with a 05:00 retry; the script itself exits without
  # spending tokens if nothing changed since the last run or code was edited in the last
  # 45 minutes. `wf` is installed into ~/.local/bin by `wf sync-global`; until then the unit
  # is skipped instead of failing. Linger is on, so it fires while logged out.
  # Overrides go in ~/.config/wf-daily-brief.env (optional).
  systemd.user.services.wf-daily-brief = {
    description = "Bounded nightly cross-repo research brief (wf brief)";
    unitConfig = {
      ConditionUser = "agent";
      ConditionPathExists = "%h/.local/bin/wf";
    };
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = with pkgs; [claude-code git python3];
    environment = {
      WF_BRIEF_HARNESS = "claude";
      WF_BRIEF_MODEL = "sonnet";
      WF_BRIEF_MAX_TURNS = "12";
      WF_BRIEF_IDLE_MINUTES = "45";
      WF_BRIEF_TIMEOUT_MINUTES = "10";
    };
    serviceConfig = {
      Type = "oneshot";
      WorkingDirectory = "%h/code";
      EnvironmentFile = "-%h/.config/wf-daily-brief.env";
      ExecStart = "%h/.local/bin/wf brief --run";
      Nice = 10;
    };
  };

  systemd.user.timers.wf-daily-brief = {
    description = "Run bounded nightly research brief at 04:00 (05:00 retry)";
    unitConfig.ConditionUser = "agent";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "*-*-* 04,05:00:00";
      RandomizedDelaySec = "2m";
      Persistent = false;
    };
  };
}
