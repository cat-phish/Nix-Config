# shellcheck shell=bash
# paste-prompt [project|N]: paste a project's next-step prompt from the dev dashboard into
# the focused herdr terminal. Wrapped by writeShellApplication in modules/home/desktop-niri.nix
# (set -euo pipefail). niri, vicinae, notify-send, herdr-app and hc come from the session PATH.
# See docs/niri.md "Paste the dev dashboard prompt".

json=$(curl -sf -m 5 --retry 2 https://code.rockhopper-paradise.ts.net:8444/api/status) || {
  notify-send paste-prompt "Dev dashboard unreachable"
  exit 1
}

# The terminal herdr will paste into: its focused pane, and the machine of that pane's space
# (null = this one; a remote terminal is already addressed as "machine/t5"). Empty if herdr
# isn't running.
pane=$(herdr-app status 2>/dev/null | jq -r '.focused_pane // empty') || pane=
target=$(herdr-app ls 2>/dev/null | jq -c --arg p "$pane" '
  first(.spaces[] as $s | $s.tabs[].terminals[] | select(.pane == $p)
        | {machine: $s.machine, terminal}) // empty') || target=
machine=$(jq -r '.machine // empty' <<<"${target:-null}")
terminal=$(jq -r '.terminal // empty' <<<"${target:-null}")
info=
if [ -n "$terminal" ]; then
  [[ $terminal == */* || -z $machine ]] || terminal=$machine/$terminal
  info=$(hc get "$terminal" --json 2>/dev/null) || info=
fi
cwd=$(jq -r '.foreground.cwd // .cwd // empty' <<<"${info:-null}")
pid=$(jq -r '.foreground.pid // empty' <<<"${info:-null}")
app=$(jq -r '.status.app // empty' <<<"${info:-null}")

# Run a sh snippet on the terminal's machine (hc exec for a remote space).
on_machine() {
  if [ -n "$machine" ]; then
    hc exec --on "$machine" --timeout 10 sh -c "$1" _ "${@:2}"
  else
    sh -c "$1" _ "${@:2}"
  fi
}

# Projects with a prompt, in dashboard order. Argument: a project name, or N = the Nth
# of them. No argument: the project the focused agent is working in (the deepest folder of
# its cwd named like one of them), else all of them.
mapfile -t names < <(jq -r --arg n "${1:-}" --arg cwd "$cwd" '
  [.projects[] | select((.stage.prompt // "") != "") | .name] as $all
  | if ($n | test("^[0-9]+$")) then $all[($n | tonumber) - 1:($n | tonumber)]
    elif $n != "" then $all | map(select(. == $n))
    else ([$cwd | split("/") | reverse[] | select(. != "" and IN($all[]))][:1]
          | if length > 0 then . else $all end) end
  | .[]' <<<"$json")

case ${#names[@]} in
  0) notify-send paste-prompt "No next prompt${1:+ for $1}"; exit 1 ;;
  1) name=${names[0]} ;;
  *) name=$(for i in "${!names[@]}"; do echo "$((i + 1)) ${names[i]}"; done |
       vicinae dmenu -p "Paste prompt for...") || exit 0
     name=${name#* }
     [ -n "$name" ] || exit 0 ;;
esac
project=$(jq -c --arg n "$name" 'first(.projects[] | select(.name == $n))' <<<"$json")
# The project the focused agent is in, prompt or not, to warn about pasting into another one.
agent_project=$(jq -r --arg cwd "$cwd" '[.projects[].name] as $all
  | first($cwd | split("/") | reverse[] | select(. != "" and IN($all[]))) // empty' <<<"$json")
jq -r '.stage.prompt' <<<"$project" | wl-copy -n

# Paste through herdr's own command instead of a fake Ctrl+Shift+V: from Mod+Z, the
# physical Super key is still held, so the keystroke arrived as Super+Ctrl+Shift+V.
herdr=$(niri msg --json windows | jq -r 'first(.[] | select(.app_id == "herdr-app") | .id) // empty')
[ -n "$herdr" ] || { notify-send paste-prompt "Prompt copied, but no herdr window is open"; exit 1; }
niri msg action focus-window --id "$herdr"
herdr-app "do" terminal.paste >/dev/null
if [ -n "$agent_project" ] && [ "$agent_project" != "$name" ]; then
  notify-send -u critical -t 5000 "Pasted $name's prompt" "The focused agent is working in $agent_project."
fi

# Model check. The dashboard suggests "<harness>: <model> · <effort>" lines. For Claude Code,
# read the model and effort of the session's last reply: ~/.claude/sessions/<pid>.json names
# the session, its transcript is ~/.claude/projects/*/<session>.jsonl. A mismatch is an
# urgent notification; when it can't be checked, the suggestions are shown as a reminder.
mapfile -t suggested < <(jq -r '.stage.model // [] | .[]' <<<"$project")
plan=$(jq -r 'if .stage.planMode then "Plan mode: yes" else empty end' <<<"$project")
want=$(printf '%s\n' "${suggested[@]}" | sed -n 's/^Claude Code: *//p' | head -n 1)
running=
if [ "$app" = claude-code ] && [ -n "$pid" ] && [ -n "$want" ]; then
  # shellcheck disable=SC2016 # expanded by the sh on the terminal's machine
  session=$(on_machine 'cat "$HOME/.claude/sessions/$1.json"' "$pid" 2>/dev/null |
    jq -r '.sessionId // empty') || session=
  if [ -n "$session" ]; then
    # shellcheck disable=SC2016
    running=$(on_machine 'f=$(find "$HOME/.claude/projects" -maxdepth 2 -name "$1.jsonl" | head -n 1)
      [ -n "$f" ] && grep "\"type\":\"assistant\"" "$f" | tail -n 3' "$session" 2>/dev/null |
      jq -rs 'map(select(.type == "assistant" and .message.model)) | last
              | if . then "\(.message.model) \(.effort // "")" else empty end') || running=
  fi
fi
slug() { tr '[:upper:]' '[:lower:]' | sed -E 's/\[.*\]$//; s/^claude-//; s/-[0-9]{8}$//; s/[^a-z0-9]+/-/g; s/^-|-$//g'; }
if [ -n "$running" ]; then
  read -r run_model run_effort <<<"$running"
  want_model=${want%% · *}
  want_effort=$([ "$want_model" != "$want" ] && echo "${want##* · }" || true)
  if [ "$(slug <<<"$run_model")" != "$(slug <<<"$want_model")" ] ||
     { [ -n "$want_effort" ] && [ -n "${run_effort:-}" ] && [ "$want_effort" != "$run_effort" ]; }; then
    notify-send -u critical -t 5000 "Check model for $name" \
      "Running: $run_model${run_effort:+ · $run_effort}
Suggested: $want${plan:+
$plan}"
  elif [ -n "$plan" ]; then
    notify-send "Reminder for $name" "$plan"
  fi
elif [ ${#suggested[@]} -gt 0 ] || [ -n "$plan" ]; then
  notify-send "Suggested for $name" "$(printf '%s\n' "${suggested[@]}" ${plan:+"$plan"})"
fi
