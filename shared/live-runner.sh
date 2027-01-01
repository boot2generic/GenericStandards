#!/usr/bin/env bash
# live-runner.sh — run tests, scripts, TUIs, or validation gates in a terminal
# visible to the user (Herdr pane/tab, tmux tab/split, or hc terminal), while
# returning full captured output and the exact exit code to the calling agent.
#
# Usage:
#   live-runner.sh detect [--surface auto|herdr-app|tmux|hc|headless] [--tmux-socket NAME]
#   live-runner.sh run [options] -- <cmd...>
#   live-runner.sh start [options] [--wait-pattern REGEX] [--wait-timeout SEC] -- <cmd...>
#   live-runner.sh keys [--name SLUG] [--tmux-socket NAME] <key...>
#   live-runner.sh wait-for [--name SLUG] [--timeout SEC] [--tmux-socket NAME] <REGEX>
#   live-runner.sh snapshot [--name SLUG] [--lines N] [--tmux-socket NAME]
#   live-runner.sh stop [--name SLUG] [--keep] [--tmux-socket NAME]
#   live-runner.sh close [--name SLUG] [--tmux-socket NAME]
#
# Run / Start options:
#   --name SLUG          Short name for the tab/pane (default: verify)
#   --mode tab|pane      Reusable tab (default) or side split pane
#   --surface MODE       auto (default) | herdr-app | tmux | hc | headless
#   --cwd DIR            Working directory for the command (default: $PWD)
#   --hold SEC           Seconds to hold a temporary split pane on PASS (default: 2)
#   --hold-on-fail SEC   Seconds to hold a temporary split pane on FAIL (default: 10)
#   --keep               Keep split pane/window open after exit/stop
#   --focus              Focus the new tab/pane (default: non-focus-stealing)
#   --wait-pattern RE    (start) Poll until rendered screen matches extended regex RE
#   --wait-timeout SEC   (start) Timeout in seconds for --wait-pattern (default: 10)
#   --mem SIZE|auto      (run) Wrap payload in safe-run.sh with MemoryMax=SIZE, SwapMax=0
#   --timeout SEC        (run) Wrap payload in safe-run.sh with wall-clock timeout SEC
#   --tmux-socket NAME   Target a specific tmux server (-L NAME), useful for tests

set -euo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

sanitize_slug() {
  local raw="${1:-verify}"
  local clean
  clean="$(printf '%s' "$raw" | tr -cs 'A-Za-z0-9_.-' '-' | sed 's/^-*//;s/-*$//')"
  printf '%s' "${clean:-verify}"
}

detect_tmux_session() {
  local sock="$1"
  local -a tcmd=(tmux)
  if [ -n "$sock" ]; then
    tcmd+=(-L "$sock")
  fi
  if [ -z "$sock" ] && [ -n "${TMUX:-}" ]; then
    local cur
    cur="$("${tcmd[@]}" display-message -p '#S' 2>/dev/null || true)"
    if [ -n "$cur" ]; then
      printf '%s' "$cur"
      return 0
    fi
  fi
  local active
  active="$("${tcmd[@]}" list-clients -F '#{client_activity} #{session_name}' 2>/dev/null | sort -rn | head -n1 | awk '{print $2}' || true)"
  if [ -n "$active" ]; then
    printf '%s' "$active"
    return 0
  fi
  "${tcmd[@]}" list-sessions -F '#{session_name}' 2>/dev/null | head -n1 || true
}

detect_surface() {
  local req="${1:-${LIVE_RUNNER_SURFACE:-auto}}"
  local sock="${2:-}"

  if [ "$req" != "auto" ]; then
    printf '%s\n' "$req"
    return 0
  fi

  if [ -n "$sock" ] && command -v tmux >/dev/null 2>&1; then
    if tmux -L "$sock" list-sessions >/dev/null 2>&1; then
      printf 'tmux\n'
      return 0
    fi
  fi

  if command -v herdr-app >/dev/null 2>&1 && herdr-app status >/dev/null 2>&1; then
    printf 'herdr-app\n'
    return 0
  fi

  if command -v tmux >/dev/null 2>&1; then
    if [ -n "${TMUX:-}" ] || tmux list-clients 2>/dev/null | grep -q .; then
      printf 'tmux\n'
      return 0
    fi
  fi

  if command -v hc >/dev/null 2>&1 && hc ls >/dev/null 2>&1; then
    printf 'hc\n'
    return 0
  fi

  printf 'headless\n'
}

cmd_detect() {
  local req="${LIVE_RUNNER_SURFACE:-auto}"
  local sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --surface) req="$2"; shift 2 ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      -h|--help) usage 0 ;;
      *) echo "live-runner: unknown detect option: $1" >&2; exit 2 ;;
    esac
  done

  local surface detail=""
  surface="$(detect_surface "$req" "$sock")"
  case "$surface" in
    herdr-app) detail="local-window" ;;
    tmux)      detail="session=$(detect_tmux_session "$sock")" ;;
    hc)        detail="herdr-core" ;;
    headless)  detail="inline" ;;
  esac
  printf 'SURFACE=%s\n' "$surface"
  printf 'DETAIL=%s\n' "$detail"
}

write_payload() {
  local payload="$1" state_dir="$2" slug="$3" surface="$4" mode="$5" cwd="$6" capture_log="$7"
  shift 7
  local cmd_quoted=""
  printf -v cmd_quoted '%q ' "$@"

  cat <<EOF >"$payload"
#!/usr/bin/env bash
set -u
cd $(printf '%q' "$cwd")
if [ -t 1 ]; then
  printf '\033[1;36m━━━ LIVE VIEW [%s] (%s/%s) • %s ━━━\033[0m\n' $(printf '%q' "$slug") $(printf '%q' "$surface") $(printf '%q' "$mode") $(printf '%q' "$cwd")
else
  printf '=== LIVE VIEW [%s] (%s/%s) | %s ===\n' $(printf '%q' "$slug") $(printf '%q' "$surface") $(printf '%q' "$mode") $(printf '%q' "$cwd")
fi
EOF

  if [ "$capture_log" = "1" ]; then
    cat <<EOF >>"$payload"
set +e
if command -v script >/dev/null 2>&1; then
  script -qefc $(printf '%q' "$cmd_quoted") $(printf '%q' "$state_dir/screen.log")
  rc=\$?
else
  ${cmd_quoted} > >(tee $(printf '%q' "$state_dir/screen.log")) 2>&1
  rc=\$?
fi
EOF
  else
    cat <<EOF >>"$payload"
set +e
${cmd_quoted}
rc=\$?
EOF
  fi

  cat <<EOF >>"$payload"
if [ "\$rc" -eq 0 ]; then
  if [ -t 1 ]; then
    printf '\n\033[1;32m✓ PASS (exit 0) • %s\033[0m\n' "\$(date '+%H:%M:%S')"
  else
    printf '\nPASS (exit 0)\n'
  fi
else
  if [ -t 1 ]; then
    printf '\n\033[1;31m✗ FAIL (exit %s) • %s\033[0m\n' "\$rc" "\$(date '+%H:%M:%S')"
  else
    printf '\nFAIL (exit %s)\n' "\$rc"
  fi
fi
printf '%s\n' "\$rc" > $(printf '%q' "$state_dir/rc")
touch $(printf '%q' "$state_dir/done")
exit "\$rc"
EOF
  chmod 0755 "$payload"
}

herdr_state_dir() {
  local base="${XDG_RUNTIME_DIR:-/tmp}/live-runner-${UID}"
  mkdir -p "$base"
  chmod 0700 "$base" 2>/dev/null || true
  printf '%s' "$base"
}

validate_uint() {
  local val="$1" flag="$2"
  if [[ ! "$val" =~ ^[0-9]+$ ]]; then
    echo "live-runner: $flag requires a non-negative integer, got: $val" >&2
    exit 2
  fi
}

cmd_run() {
  local slug="verify"
  local mode="tab"
  local req_surface="${LIVE_RUNNER_SURFACE:-auto}"
  local cwd="$PWD"
  local hold="2"
  local hold_fail="10"
  local keep=0
  local focus=0
  local sock=""
  local mem_cap="${LIVE_RUNNER_MEM:-}"
  local run_timeout="${LIVE_RUNNER_TIMEOUT:-}"

  while [ $# -gt 0 ]; do
    case "$1" in
      --name)         slug="$2"; shift 2 ;;
      --mode)         mode="$2"; shift 2 ;;
      --surface)      req_surface="$2"; shift 2 ;;
      --cwd)          cwd="$2"; shift 2 ;;
      --hold)         hold="$2"; shift 2 ;;
      --hold-on-fail) hold_fail="$2"; shift 2 ;;
      --keep)         keep=1; shift ;;
      --focus)        focus=1; shift ;;
      --mem)          mem_cap="$2"; shift 2 ;;
      --timeout)      run_timeout="$2"; shift 2 ;;
      --tmux-socket)  sock="$2"; shift 2 ;;
      --)             shift; break ;;
      -h|--help)      usage 0 ;;
      -*)             echo "live-runner: unknown option: $1" >&2; exit 2 ;;
      *)              break ;;
    esac
  done

  if [ $# -eq 0 ]; then
    echo "live-runner: missing command (usage: live-runner.sh run [opts] -- <cmd...>)" >&2
    exit 2
  fi

  local -a run_cmd=("$@")
  if { [ -n "$mem_cap" ] || [ -n "$run_timeout" ]; } && [ -x "$SELF_DIR/safe-run.sh" ]; then
    local -a bounded=("$SELF_DIR/safe-run.sh" --mem "${mem_cap:-auto}")
    if [ -n "$run_timeout" ]; then
      validate_uint "$run_timeout" "--timeout"
      bounded+=(--timeout "$run_timeout")
    fi
    bounded+=(-- "${run_cmd[@]}")
    run_cmd=("${bounded[@]}")
  fi

  slug="$(sanitize_slug "$slug")"
  local surface
  surface="$(detect_surface "$req_surface" "$sock")"

  local state_dir
  state_dir="$(mktemp -d)"
  trap 'rm -rf "${state_dir:-}"' RETURN

  local payload="$state_dir/payload.sh"

  case "$surface" in
    tmux)
      write_payload "$payload" "$state_dir" "$slug" "$surface" "$mode" "$cwd" 0 "${run_cmd[@]}"
      local -a tcmd=(tmux)
      if [ -n "$sock" ]; then
        tcmd+=(-L "$sock")
      fi
      local session
      session="$(detect_tmux_session "$sock")"
      if [ -z "$session" ]; then
        # Fallback if no session is actually running
        bash "$payload"
        return $?
      fi

      local win_name="live:${slug}"
      local pane_id=""
      local -a focus_args=()
      if [ "$focus" -eq 0 ]; then
        focus_args=(-d)
      fi

      if [ "$mode" = "pane" ]; then
        pane_id="$("${tcmd[@]}" split-window "${focus_args[@]}" -h -l 48% -t "${session}:" -P -F '#{pane_id}' "sleep 300")"
        "${tcmd[@]}" set-option -p -t "$pane_id" remain-on-exit on >/dev/null 2>&1 || true
        "${tcmd[@]}" respawn-pane -k -t "$pane_id" "$payload"
      else
        if "${tcmd[@]}" list-windows -t "$session" -F '#{window_name}' 2>/dev/null | grep -qxF "$win_name"; then
          pane_id="$("${tcmd[@]}" list-panes -t "${session}:=${win_name}" -F '#{pane_id}' 2>/dev/null | head -n1 || true)"
          "${tcmd[@]}" set-option -w -t "${session}:=${win_name}" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" respawn-pane -k -t "$pane_id" "$payload"
          if [ "$focus" -eq 1 ]; then
            "${tcmd[@]}" select-window -t "${session}:=${win_name}" >/dev/null 2>&1 || true
          fi
        else
          pane_id="$("${tcmd[@]}" new-window "${focus_args[@]}" -t "${session}:" -n "$win_name" -P -F '#{pane_id}' "sleep 300")"
          "${tcmd[@]}" set-option -w -t "${session}:=${win_name}" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" set-option -p -t "$pane_id" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" respawn-pane -k -t "$pane_id" "$payload"
        fi
      fi

      while [ ! -f "$state_dir/done" ]; do
        if [ -n "$pane_id" ] && ! "${tcmd[@]}" list-panes -a -F '#{pane_id}' 2>/dev/null | grep -qxF "$pane_id"; then
          echo "live-runner: pane $pane_id was closed before command completed" >&2
          return 130
        fi
        sleep 0.1
      done

      local rc=1
      if [ -f "$state_dir/rc" ]; then
        rc="$(cat "$state_dir/rc")"
      fi

      if [ -n "$pane_id" ]; then
        "${tcmd[@]}" capture-pane -p -S -2000 -t "$pane_id" 2>/dev/null | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' || true
      fi

      if [ "$mode" = "pane" ] && [ "$keep" -eq 0 ] && [ -n "$pane_id" ]; then
        local wait_sec="$hold"
        if [ "$rc" -ne 0 ]; then
          wait_sec="$hold_fail"
        fi
        if [ "$wait_sec" != "0" ]; then
          sleep "$wait_sec"
        fi
        "${tcmd[@]}" kill-pane -t "$pane_id" >/dev/null 2>&1 || true
      fi

      return "$rc"
      ;;

    herdr-app)
      write_payload "$payload" "$state_dir" "$slug" "$surface" "$mode" "$cwd" 1 "${run_cmd[@]}"
      local focus_bool="false"
      if [ "$focus" -eq 1 ]; then
        focus_bool="true"
      fi
      if [ "$mode" = "pane" ]; then
        herdr-app "do" terminal.open --place right --folder "$cwd" --argv "[\"$payload\"]" >/dev/null
      else
        herdr-app "do" tab.new --name "live:${slug}" --folder "$cwd" --focus "$focus_bool" --argv "[\"$payload\"]" >/dev/null
      fi
      local waited=0 max_wait="${LIVE_RUNNER_MAX_WAIT_SEC:-3600}"
      while [ ! -f "$state_dir/done" ]; do
        if [ "$waited" -ge $((max_wait * 10)) ]; then
          echo "live-runner: herdr-app run timed out after ${max_wait}s" >&2
          return 124
        fi
        if [ $((waited % 20)) -eq 0 ] && ! herdr-app status >/dev/null 2>&1; then
          echo "live-runner: herdr-app became unavailable before command completed" >&2
          return 130
        fi
        sleep 0.1
        waited=$((waited + 1))
      done
      local rc=1
      if [ -f "$state_dir/rc" ]; then
        rc="$(cat "$state_dir/rc")"
      fi
      if [ -f "$state_dir/screen.log" ]; then
        cat "$state_dir/screen.log"
      fi
      return "$rc"
      ;;

    hc)
      write_payload "$payload" "$state_dir" "$slug" "$surface" "$mode" "$cwd" 0 "${run_cmd[@]}"
      local term_name="live-${slug}"
      hc rm "$term_name" >/dev/null 2>&1 || true
      hc run --bg --outlive-parent --name "$term_name" --cwd "$cwd" "$payload" >/dev/null
      local waited=0 max_wait="${LIVE_RUNNER_MAX_WAIT_SEC:-3600}"
      while [ ! -f "$state_dir/done" ]; do
        if [ "$waited" -ge $((max_wait * 10)) ]; then
          echo "live-runner: hc run timed out after ${max_wait}s" >&2
          return 124
        fi
        if [ $((waited % 20)) -eq 0 ] && ! hc ls 2>/dev/null | grep -qF "$term_name"; then
          [ -f "$state_dir/done" ] && break
          echo "live-runner: hc terminal $term_name closed before command completed" >&2
          return 130
        fi
        sleep 0.1
        waited=$((waited + 1))
      done
      local rc=1
      if [ -f "$state_dir/rc" ]; then
        rc="$(cat "$state_dir/rc")"
      fi
      hc read --lines 2000 "$term_name" 2>/dev/null || true
      return "$rc"
      ;;

    headless|*)
      write_payload "$payload" "$state_dir" "$slug" "headless" "inline" "$cwd" 0 "${run_cmd[@]}"
      bash "$payload"
      return $?
      ;;
  esac
}

resolve_tmux_pane() {
  local slug="$1" sock="$2"
  local -a tcmd=(tmux)
  [ -n "$sock" ] && tcmd+=(-L "$sock")
  local session
  session="$(detect_tmux_session "$sock")"
  [ -n "$session" ] || return 1
  local win_name="live:${slug}"
  "${tcmd[@]}" list-panes -t "${session}:=${win_name}" -F '#{pane_id}' 2>/dev/null | head -n1
}

cmd_snapshot() {
  local slug="verify" lines="200" sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) slug="$2"; shift 2 ;;
      --lines) lines="$2"; shift 2 ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      -h|--help) usage 0 ;;
      *) echo "live-runner: unknown snapshot option: $1" >&2; exit 2 ;;
    esac
  done
  slug="$(sanitize_slug "$slug")"

  if command -v tmux >/dev/null 2>&1; then
    local pane_id
    pane_id="$(resolve_tmux_pane "$slug" "$sock" || true)"
    if [ -n "$pane_id" ]; then
      local -a tcmd=(tmux)
      [ -n "$sock" ] && tcmd+=(-L "$sock")
      "${tcmd[@]}" capture-pane -p -S "-${lines}" -t "$pane_id" 2>/dev/null \
        | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' || true
      return 0
    fi
  fi

  if command -v hc >/dev/null 2>&1; then
    hc read --lines "$lines" "live-${slug}" 2>/dev/null && return 0
  fi

  local hlog
  hlog="$(herdr_state_dir)/herdr-${slug}.log"
  if [ -f "$hlog" ]; then
    tail -n "$lines" "$hlog" 2>/dev/null || true
    return 0
  fi
  echo "live-runner: no active live:${slug} view found" >&2
  return 1
}

cmd_wait_for() {
  local slug="verify" timeout="10" sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) slug="$2"; shift 2 ;;
      --timeout) timeout="$2"; shift 2 ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      --) shift; break ;;
      -h|--help) usage 0 ;;
      -*) echo "live-runner: unknown wait-for option: $1" >&2; exit 2 ;;
      *) break ;;
    esac
  done
  validate_uint "$timeout" "--timeout"
  local pattern="${1:-}"
  if [ -z "$pattern" ]; then
    echo "live-runner: wait-for requires a regex pattern" >&2
    exit 2
  fi
  local loops=$(( timeout * 10 ))
  local i=0 snap=""
  while [ "$i" -lt "$loops" ]; do
    local -a sargs=(--name "$slug")
    [ -n "$sock" ] && sargs+=(--tmux-socket "$sock")
    snap="$(cmd_snapshot "${sargs[@]}" 2>/dev/null || true)"
    if grep -Eq -e "$pattern" <<<"$snap"; then
      printf '%s\n' "$snap"
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  echo "live-runner: timed out (${timeout}s) waiting for pattern: $pattern" >&2
  [ -n "$snap" ] && printf '%s\n' "$snap" >&2
  return 124
}

cmd_start() {
  local slug="app" mode="tab" req_surface="${LIVE_RUNNER_SURFACE:-auto}"
  local cwd="$PWD" focus=0 wait_pat="" wait_timeout="10" sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name)         slug="$2"; shift 2 ;;
      --mode)         mode="$2"; shift 2 ;;
      --surface)      req_surface="$2"; shift 2 ;;
      --cwd)          cwd="$2"; shift 2 ;;
      --focus)        focus=1; shift ;;
      --wait-pattern) wait_pat="$2"; shift 2 ;;
      --wait-timeout) wait_timeout="$2"; shift 2 ;;
      --tmux-socket)  sock="$2"; shift 2 ;;
      --)             shift; break ;;
      -h|--help)      usage 0 ;;
      -*)             echo "live-runner: unknown start option: $1" >&2; exit 2 ;;
      *)              break ;;
    esac
  done
  if [ $# -eq 0 ]; then
    echo "live-runner: start requires a command" >&2
    exit 2
  fi
  slug="$(sanitize_slug "$slug")"
  local surface
  surface="$(detect_surface "$req_surface" "$sock")"

  local launch_cmd=""
  printf -v launch_cmd '%q ' "$@"
  local full_cmd
  full_cmd="cd $(printf '%q' "$cwd") && exec ${launch_cmd}"

  case "$surface" in
    tmux)
      local -a tcmd=(tmux)
      [ -n "$sock" ] && tcmd+=(-L "$sock")
      local session
      session="$(detect_tmux_session "$sock")"
      if [ -z "$session" ]; then
        echo "live-runner: no tmux session found for start" >&2
        return 1
      fi
      local win_name="live:${slug}"
      local -a focus_args=()
      [ "$focus" -eq 0 ] && focus_args=(-d)
      local pane_id=""
      if [ "$mode" = "pane" ]; then
        pane_id="$("${tcmd[@]}" split-window "${focus_args[@]}" -h -l 48% -t "${session}:" -P -F '#{pane_id}' "sleep 300")"
        "${tcmd[@]}" set-option -p -t "$pane_id" remain-on-exit on >/dev/null 2>&1 || true
        "${tcmd[@]}" respawn-pane -k -t "$pane_id" "bash -lc $(printf '%q' "$full_cmd")"
      else
        if "${tcmd[@]}" list-windows -t "$session" -F '#{window_name}' 2>/dev/null | grep -qxF "$win_name"; then
          pane_id="$("${tcmd[@]}" list-panes -t "${session}:=${win_name}" -F '#{pane_id}' 2>/dev/null | head -n1 || true)"
          "${tcmd[@]}" set-option -w -t "${session}:=${win_name}" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" respawn-pane -k -t "$pane_id" "bash -lc $(printf '%q' "$full_cmd")"
        else
          pane_id="$("${tcmd[@]}" new-window "${focus_args[@]}" -t "${session}:" -n "$win_name" -P -F '#{pane_id}' "sleep 300")"
          "${tcmd[@]}" set-option -w -t "${session}:=${win_name}" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" set-option -p -t "$pane_id" remain-on-exit on >/dev/null 2>&1 || true
          "${tcmd[@]}" respawn-pane -k -t "$pane_id" "bash -lc $(printf '%q' "$full_cmd")"
        fi
      fi
      ;;
    hc)
      hc kill "live-${slug}" >/dev/null 2>&1 || true
      hc rm "live-${slug}" >/dev/null 2>&1 || true
      hc run --bg --outlive-parent --name "live-${slug}" --cwd "$cwd" bash -lc "$full_cmd" >/dev/null
      ;;
    herdr-app)
      validate_uint "$wait_timeout" "--wait-timeout"
      local focus_bool="false"
      [ "$focus" -eq 1 ] && focus_bool="true"
      local hdir hlog hpid hwrap
      hdir="$(herdr_state_dir)"
      hlog="${hdir}/herdr-${slug}.log"
      hpid="${hdir}/herdr-${slug}.pid"
      hwrap="${hdir}/herdr-${slug}.sh"
      rm -f "$hlog" "$hpid"
      cat <<EOF >"$hwrap"
#!/usr/bin/env bash
set -u
printf '%s\n' "\$\$" > $(printf '%q' "$hpid")
cd $(printf '%q' "$cwd")
if command -v script >/dev/null 2>&1; then
  exec script -qefc $(printf '%q' "$launch_cmd") $(printf '%q' "$hlog")
else
  exec ${launch_cmd} > >(tee $(printf '%q' "$hlog")) 2>&1
fi
EOF
      chmod 0755 "$hwrap"
      if [ "$mode" = "pane" ]; then
        herdr-app "do" terminal.open --place right --folder "$cwd" --argv "[\"$hwrap\"]" >/dev/null
      else
        herdr-app "do" tab.new --name "live:${slug}" --folder "$cwd" --focus "$focus_bool" --argv "[\"$hwrap\"]" >/dev/null
      fi
      ;;
    *)
      echo "live-runner: start requires a live surface (tmux/hc/herdr-app), detected: $surface" >&2
      return 1
      ;;
  esac

  if [ -n "$wait_pat" ]; then
    local -a wargs=(--name "$slug" --timeout "$wait_timeout")
    [ -n "$sock" ] && wargs+=(--tmux-socket "$sock")
    cmd_wait_for "${wargs[@]}" "$wait_pat"
  else
    printf 'STARTED=%s (%s/%s)\n' "$slug" "$surface" "$mode"
  fi
}

cmd_keys() {
  local slug="verify" sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) slug="$2"; shift 2 ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      --) shift; break ;;
      -h|--help) usage 0 ;;
      -*) echo "live-runner: unknown keys option: $1" >&2; exit 2 ;;
      *) break ;;
    esac
  done
  if [ $# -eq 0 ]; then
    echo "live-runner: keys requires at least one key argument" >&2
    exit 2
  fi
  slug="$(sanitize_slug "$slug")"

  if command -v tmux >/dev/null 2>&1; then
    local pane_id
    pane_id="$(resolve_tmux_pane "$slug" "$sock" || true)"
    if [ -n "$pane_id" ]; then
      local -a tcmd=(tmux)
      [ -n "$sock" ] && tcmd+=(-L "$sock")
      "${tcmd[@]}" send-keys -t "$pane_id" "$@"
      return 0
    fi
  fi

  if command -v hc >/dev/null 2>&1; then
    hc keys "live-${slug}" "$@" && return 0
  fi
  echo "live-runner: no active live:${slug} target for keys" >&2
  return 1
}

cmd_stop() {
  local slug="verify" keep=0 sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) slug="$2"; shift 2 ;;
      --keep) keep=1; shift ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      -h|--help) usage 0 ;;
      *) echo "live-runner: unknown stop option: $1" >&2; exit 2 ;;
    esac
  done
  slug="$(sanitize_slug "$slug")"

  local stopped_tmux=""
  if command -v tmux >/dev/null 2>&1; then
    local pane_id
    pane_id="$(resolve_tmux_pane "$slug" "$sock" || true)"
    if [ -n "$pane_id" ]; then
      local -a tcmd=(tmux)
      [ -n "$sock" ] && tcmd+=(-L "$sock")
      "${tcmd[@]}" send-keys -t "$pane_id" C-c 2>/dev/null || true
      stopped_tmux=1
      sleep 0.1
    fi
  fi
  if [ -z "$stopped_tmux" ] && command -v hc >/dev/null 2>&1; then
    hc interrupt "live-${slug}" >/dev/null 2>&1 || true
  fi
  local hpid
  hpid="$(herdr_state_dir)/herdr-${slug}.pid"
  if [ -f "$hpid" ]; then
    local pid_val
    pid_val="$(cat "$hpid" 2>/dev/null || true)"
    if [[ "$pid_val" =~ ^[0-9]+$ ]]; then
      kill -INT "$pid_val" 2>/dev/null || true
      sleep 0.1
      kill -TERM "$pid_val" 2>/dev/null || true
    fi
  fi

  if [ "$keep" -eq 0 ]; then
    local -a cargs=(--name "$slug")
    [ -n "$sock" ] && cargs+=(--tmux-socket "$sock")
    cmd_close "${cargs[@]}"
  fi
}

cmd_close() {
  local slug="verify"
  local sock=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) slug="$2"; shift 2 ;;
      --tmux-socket) sock="$2"; shift 2 ;;
      -h|--help) usage 0 ;;
      *) echo "live-runner: unknown close option: $1" >&2; exit 2 ;;
    esac
  done
  slug="$(sanitize_slug "$slug")"
  local win_name="live:${slug}"

  if command -v tmux >/dev/null 2>&1; then
    local -a tcmd=(tmux)
    if [ -n "$sock" ]; then
      tcmd+=(-L "$sock")
    fi
    local session
    session="$(detect_tmux_session "$sock")"
    if [ -n "$session" ] && "${tcmd[@]}" list-windows -t "$session" -F '#{window_name}' 2>/dev/null | grep -qxF "$win_name"; then
      "${tcmd[@]}" kill-window -t "${session}:=${win_name}" >/dev/null 2>&1 || true
    fi
  fi

  if command -v hc >/dev/null 2>&1; then
    hc kill "live-${slug}" >/dev/null 2>&1 || true
    hc rm "live-${slug}" >/dev/null 2>&1 || true
  fi

  local hdir
  hdir="$(herdr_state_dir)"
  if [ -f "${hdir}/herdr-${slug}.pid" ]; then
    local pid_val
    pid_val="$(cat "${hdir}/herdr-${slug}.pid" 2>/dev/null || true)"
    [[ "$pid_val" =~ ^[0-9]+$ ]] && kill -TERM "$pid_val" 2>/dev/null || true
  fi
  rm -f "${hdir}/herdr-${slug}.pid" "${hdir}/herdr-${slug}.log" "${hdir}/herdr-${slug}.sh" 2>/dev/null || true
}

main() {
  local sub="${1:-}"
  case "$sub" in
    detect)   shift; cmd_detect "$@" ;;
    run)      shift; cmd_run "$@" ;;
    start)    shift; cmd_start "$@" ;;
    keys)     shift; cmd_keys "$@" ;;
    wait-for) shift; cmd_wait_for "$@" ;;
    snapshot) shift; cmd_snapshot "$@" ;;
    stop)     shift; cmd_stop "$@" ;;
    close)    shift; cmd_close "$@" ;;
    -h|--help|"") usage 0 ;;
    *) echo "live-runner: unknown command: $sub" >&2; usage 2 ;;
  esac
}

main "$@"
