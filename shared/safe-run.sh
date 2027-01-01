#!/usr/bin/env bash
# safe-run.sh — bounded, zero-swap, orphan-reaping command runner and host
# memory/PSI admission gate for GenericStandards agents and validation gates.
#
# Usage:
#   safe-run.sh check [--need-mb MB] [--reserve-mb MB] [--per-agent-mb MB] [--max-psi PCT] [--advisory]
#   safe-run.sh [exec] [options] -- <cmd...>
#
# Exec options:
#   --mem SIZE|auto      Physical RAM limit (default: auto, <= 4096M; e.g. 512M, 2G)
#   --swap-max SIZE      Swap cap for child cgroup (default: 0 to prevent swap thrashing)
#   --timeout SEC        Wall-clock timeout in seconds (default: 600; 0 disables)
#   --max-procs N        Max processes/threads in child scope (default: 256; 0 disables)
#   --cpus N             CPU quota in cores (default: 0 = uncapped)
#   --max-output-kb KB   Cap captured stdout/stderr to KB KiB (default: 0 = stream)
#   --cwd DIR            Working directory for command
#   --backend MODE       auto (default) | systemd | ulimit | none
#   --force              Bypass preflight admission refusal while keeping resource limits
#   --quiet              Suppress [safe-run] stderr diagnostics on OOM/timeout

set -euo pipefail

usage() {
  sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

validate_uint() {
  local val="$1" flag="$2"
  if [[ ! "$val" =~ ^[0-9]+$ ]]; then
    echo "safe-run: $flag requires a non-negative integer, got: $val" >&2
    exit 2
  fi
}

parse_size_to_bytes() {
  local raw="$1" flag="$2"
  local upper num unit
  upper="$(printf '%s' "$raw" | tr '[:lower:]' '[:upper:]')"
  if [[ "$upper" =~ ^([0-9]+)(B|K|KB|KIB|M|MB|MIB|G|GB|GIB|T|TB|TIB)?$ ]]; then
    num="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[2]:-B}"
    case "$unit" in
      B)            printf '%s' "$num" ;;
      K|KB|KIB)     printf '%s' $((num * 1024)) ;;
      M|MB|MIB)     printf '%s' $((num * 1024 * 1024)) ;;
      G|GB|GIB)     printf '%s' $((num * 1024 * 1024 * 1024)) ;;
      T|TB|TIB)     printf '%s' $((num * 1024 * 1024 * 1024 * 1024)) ;;
      *)            echo "safe-run: invalid size unit for $flag: $raw" >&2; exit 2 ;;
    esac
  else
    echo "safe-run: invalid size for $flag: $raw" >&2
    exit 2
  fi
}

detect_cpus() {
  if [ -n "${_SAFE_RUN_NPROC:-}" ] && [[ "${_SAFE_RUN_NPROC}" =~ ^[0-9]+$ ]] && [ "${_SAFE_RUN_NPROC}" -gt 0 ]; then
    printf '%s' "${_SAFE_RUN_NPROC}"
    return 0
  fi
  local n=""
  if command -v nproc >/dev/null 2>&1; then
    n="$(nproc 2>/dev/null || true)"
  elif command -v getconf >/dev/null 2>&1; then
    n="$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
  elif command -v sysctl >/dev/null 2>&1; then
    n="$(sysctl -n hw.ncpu 2>/dev/null || true)"
  fi
  if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -gt 0 ]; then
    printf '%s' "$n"
  else
    printf '2'
  fi
}

# Populates global metric variables from meminfo and PSI
MEM_TOTAL_MB=8192
MEM_AVAIL_MB=4096
SWAP_TOTAL_MB=0
SWAP_FREE_MB=0
PSI_FULL_AVG10="0.00"
RESERVE_MB=2048
HEADROOM_MB=0
SAFE_MEM_CAP_MB=256
ADMIT="yes"
REASON="ok"
RECOMMENDED_MAX_SUBAGENTS=1
RECOMMENDED_JOBS=1

compute_mem_metrics() {
  local need_mb="$1" req_reserve="$2" per_agent_mb="$3" max_psi="$4"
  local meminfo="${_SAFE_RUN_MEMINFO:-/proc/meminfo}"
  local psi_file="${_SAFE_RUN_PSI:-/proc/pressure/memory}"

  if [ -r "$meminfo" ]; then
    local parsed
    parsed="$(awk '
      /^MemTotal:/     { total = int($2 / 1024) }
      /^MemAvailable:/ { avail = int($2 / 1024); has_avail = 1 }
      /^MemFree:/      { mfree = int($2 / 1024) }
      /^Buffers:/      { bufs  = int($2 / 1024) }
      /^Cached:/       { cache = int($2 / 1024) }
      /^SwapTotal:/    { stot  = int($2 / 1024) }
      /^SwapFree:/     { sfree = int($2 / 1024) }
      END {
        if (!has_avail) avail = mfree + bufs + cache
        printf "%d %d %d %d\n", total, avail, stot, sfree
      }
    ' "$meminfo")"
    read -r MEM_TOTAL_MB MEM_AVAIL_MB SWAP_TOTAL_MB SWAP_FREE_MB <<<"$parsed"
  elif command -v sysctl >/dev/null 2>&1; then
    local bytes
    bytes="$(sysctl -n hw.memsize 2>/dev/null || echo 0)"
    if [[ "$bytes" =~ ^[0-9]+$ ]] && [ "$bytes" -gt 0 ]; then
      MEM_TOTAL_MB=$((bytes / 1024 / 1024))
      MEM_AVAIL_MB=$((MEM_TOTAL_MB / 2))
    fi
    SWAP_TOTAL_MB=0
    SWAP_FREE_MB=0
  fi

  PSI_FULL_AVG10="0.00"
  if [ -r "$psi_file" ]; then
    local psi_val
    psi_val="$(awk '/^full / { for (i = 2; i <= NF; i++) if ($i ~ /^avg10=/) { sub(/^avg10=/, "", $i); print $i; exit } }' "$psi_file" 2>/dev/null || true)"
    if [[ "$psi_val" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
      PSI_FULL_AVG10="$psi_val"
    fi
  fi

  if [ -n "$req_reserve" ] && [ "$req_reserve" != "auto" ]; then
    RESERVE_MB="$req_reserve"
  elif [ "$MEM_TOTAL_MB" -ge 5120 ]; then
    local pct20=$((MEM_TOTAL_MB * 20 / 100))
    if [ "$pct20" -gt 2048 ]; then
      RESERVE_MB="$pct20"
    else
      RESERVE_MB=2048
    fi
  else
    local pct25=$((MEM_TOTAL_MB * 25 / 100))
    if [ "$pct25" -gt 256 ]; then
      RESERVE_MB="$pct25"
    else
      RESERVE_MB=256
    fi
  fi

  HEADROOM_MB=$((MEM_AVAIL_MB - RESERVE_MB))
  if [ "$HEADROOM_MB" -lt 0 ]; then
    HEADROOM_MB=0
  fi

  local cap=$((HEADROOM_MB * 70 / 100))
  if [ "$cap" -lt 256 ]; then
    cap=256
  elif [ "$cap" -gt 4096 ]; then
    cap=4096
  fi
  SAFE_MEM_CAP_MB="$cap"

  ADMIT="yes"
  REASON="ok"

  local psi_exceeded=0
  if awk -v cur="$PSI_FULL_AVG10" -v lim="$max_psi" 'BEGIN { exit !(cur + 0.0 >= lim + 0.0) }'; then
    psi_exceeded=1
  fi

  if [ "$MEM_AVAIL_MB" -lt $((RESERVE_MB + need_mb)) ]; then
    ADMIT="no"
    REASON="low_mem_available"
  elif [ "$psi_exceeded" -eq 1 ]; then
    ADMIT="no"
    REASON="high_memory_psi"
  elif [ "$SWAP_TOTAL_MB" -gt 0 ] && [ $((SWAP_FREE_MB * 100 / SWAP_TOTAL_MB)) -lt 5 ] && [ "$HEADROOM_MB" -lt $((need_mb * 2)) ]; then
    ADMIT="no"
    REASON="swap_exhausted"
  fi

  local cpus
  cpus="$(detect_cpus)"
  if [ "$ADMIT" = "no" ]; then
    RECOMMENDED_MAX_SUBAGENTS=0
    RECOMMENDED_JOBS=1
  else
    local sub=$((HEADROOM_MB / per_agent_mb))
    if [ "$sub" -lt 1 ]; then
      sub=1
    elif [ "$sub" -gt 8 ]; then
      sub=8
    fi
    RECOMMENDED_MAX_SUBAGENTS="$sub"

    local mem_jobs=$((HEADROOM_MB / 1024))
    [ "$mem_jobs" -lt 1 ] && mem_jobs=1
    local jobs="$cpus"
    [ "$mem_jobs" -lt "$jobs" ] && jobs="$mem_jobs"
    [ "$jobs" -lt 1 ] && jobs=1
    [ "$jobs" -gt 16 ] && jobs=16
    RECOMMENDED_JOBS="$jobs"
  fi
}

cmd_check() {
  local need_mb="${SAFE_RUN_NEED_MB:-512}"
  local req_reserve="${SAFE_RUN_RESERVE_MB:-auto}"
  local per_agent_mb="${SAFE_RUN_PER_AGENT_MB:-2048}"
  local max_psi="${SAFE_RUN_MAX_PSI:-20}"
  local advisory=0

  while [ $# -gt 0 ]; do
    case "$1" in
      --need-mb)      need_mb="$2"; shift 2 ;;
      --reserve-mb)   req_reserve="$2"; shift 2 ;;
      --per-agent-mb) per_agent_mb="$2"; shift 2 ;;
      --max-psi)      max_psi="$2"; shift 2 ;;
      --advisory)     advisory=1; shift ;;
      -h|--help)      usage 0 ;;
      *)              echo "safe-run: unknown check option: $1" >&2; exit 2 ;;
    esac
  done

  validate_uint "$need_mb" "--need-mb"
  if [ "$req_reserve" != "auto" ]; then
    validate_uint "$req_reserve" "--reserve-mb"
  fi
  validate_uint "$per_agent_mb" "--per-agent-mb"
  if [ "$per_agent_mb" -lt 1 ]; then
    echo "safe-run: --per-agent-mb must be >= 1" >&2
    exit 2
  fi
  if [[ ! "$max_psi" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    echo "safe-run: --max-psi requires a non-negative number, got: $max_psi" >&2
    exit 2
  fi

  compute_mem_metrics "$need_mb" "$req_reserve" "$per_agent_mb" "$max_psi"

  printf 'ADMIT=%s\n' "$ADMIT"
  printf 'REASON=%s\n' "$REASON"
  printf 'MEM_TOTAL_MB=%s\n' "$MEM_TOTAL_MB"
  printf 'MEM_AVAIL_MB=%s\n' "$MEM_AVAIL_MB"
  printf 'RESERVE_MB=%s\n' "$RESERVE_MB"
  printf 'HEADROOM_MB=%s\n' "$HEADROOM_MB"
  printf 'SWAP_TOTAL_MB=%s\n' "$SWAP_TOTAL_MB"
  printf 'SWAP_FREE_MB=%s\n' "$SWAP_FREE_MB"
  printf 'PSI_FULL_AVG10=%s\n' "$PSI_FULL_AVG10"
  printf 'SAFE_MEM_CAP_MB=%s\n' "$SAFE_MEM_CAP_MB"
  printf 'RECOMMENDED_MAX_SUBAGENTS=%s\n' "$RECOMMENDED_MAX_SUBAGENTS"
  printf 'RECOMMENDED_JOBS=%s\n' "$RECOMMENDED_JOBS"

  if [ "$ADMIT" = "yes" ] || [ "$advisory" -eq 1 ]; then
    return 0
  fi
  return 75
}

is_high_vsz_runtime() {
  local base="$1"
  case "$base" in
    go|node|bun|java|javac|dotnet|cargo|rustc) return 0 ;;
    *) return 1 ;;
  esac
}

ACTIVE_SCOPE_UNIT=""
OUTPUT_TMP_FILE=""

cleanup_exec() {
  if [ -n "$ACTIVE_SCOPE_UNIT" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user kill --kill-who=all -s SIGKILL "${ACTIVE_SCOPE_UNIT}.scope" >/dev/null 2>&1 || true
    systemctl --user stop "${ACTIVE_SCOPE_UNIT}.scope" >/dev/null 2>&1 || true
    systemctl --user reset-failed "${ACTIVE_SCOPE_UNIT}.scope" >/dev/null 2>&1 || true
  fi
  if [ -n "$OUTPUT_TMP_FILE" ] && [ -f "$OUTPUT_TMP_FILE" ]; then
    rm -f "$OUTPUT_TMP_FILE"
  fi
}

probe_systemd_scope() {
  if ! command -v systemd-run >/dev/null 2>&1; then
    return 1
  fi
  systemd-run --user --scope --quiet -- true >/dev/null 2>&1
}

cmd_exec() {
  local mem_req="${SAFE_RUN_MEM:-auto}"
  local swap_req="${SAFE_RUN_SWAP_MAX:-0}"
  local timeout_sec="${SAFE_RUN_TIMEOUT:-600}"
  local max_procs="${SAFE_RUN_MAX_PROCS:-256}"
  local cpus="${SAFE_RUN_CPUS:-0}"
  local max_output_kb="${SAFE_RUN_MAX_OUTPUT_KB:-0}"
  local cwd=""
  local backend="${SAFE_RUN_BACKEND:-auto}"
  local force=0
  local quiet=0

  while [ $# -gt 0 ]; do
    case "$1" in
      --mem)           mem_req="$2"; shift 2 ;;
      --swap-max)      swap_req="$2"; shift 2 ;;
      --timeout)       timeout_sec="$2"; shift 2 ;;
      --max-procs)     max_procs="$2"; shift 2 ;;
      --cpus)          cpus="$2"; shift 2 ;;
      --max-output-kb) max_output_kb="$2"; shift 2 ;;
      --cwd)           cwd="$2"; shift 2 ;;
      --backend)       backend="$2"; shift 2 ;;
      --force)         force=1; shift ;;
      --quiet)         quiet=1; shift ;;
      --)              shift; break ;;
      -h|--help)       usage 0 ;;
      -*)              echo "safe-run: unknown option: $1" >&2; exit 2 ;;
      *)               break ;;
    esac
  done

  if [ $# -eq 0 ]; then
    echo "safe-run: missing command (usage: safe-run.sh [opts] -- <cmd...>)" >&2
    exit 2
  fi

  validate_uint "$timeout_sec" "--timeout"
  validate_uint "$max_procs" "--max-procs"
  validate_uint "$cpus" "--cpus"
  validate_uint "$max_output_kb" "--max-output-kb"

  case "$backend" in
    auto|systemd|ulimit|none) ;;
    *) echo "safe-run: invalid --backend: $backend" >&2; exit 2 ;;
  esac

  compute_mem_metrics \
    "${SAFE_RUN_NEED_MB:-512}" \
    "${SAFE_RUN_RESERVE_MB:-auto}" \
    "${SAFE_RUN_PER_AGENT_MB:-2048}" \
    "${SAFE_RUN_MAX_PSI:-20}"

  local mem_label="$mem_req"
  local mem_bytes=0
  if [ "$mem_req" = "auto" ]; then
    mem_label="${SAFE_MEM_CAP_MB}M"
    mem_bytes=$((SAFE_MEM_CAP_MB * 1024 * 1024))
  else
    mem_bytes="$(parse_size_to_bytes "$mem_req" "--mem")"
  fi

  local swap_bytes
  swap_bytes="$(parse_size_to_bytes "$swap_req" "--swap-max")"

  if [ "$force" -eq 0 ] && [ "$ADMIT" = "no" ]; then
    if [ "$quiet" -eq 0 ]; then
      printf '[safe-run] REFUSED (%s): MemAvailable=%sMB Reserve=%sMB SwapFree=%sMB PSI=%s (free memory or pass --force)\n' \
        "$REASON" "$MEM_AVAIL_MB" "$RESERVE_MB" "$SWAP_FREE_MB" "$PSI_FULL_AVG10" >&2
    fi
    return 75
  fi

  if [ -n "$cwd" ]; then
    cd "$cwd"
  fi

  local resolved_backend="$backend"
  if [ "$resolved_backend" = "auto" ]; then
    if probe_systemd_scope; then
      resolved_backend="systemd"
    else
      resolved_backend="ulimit"
    fi
  fi

  local -a run_argv=()
  trap cleanup_exec EXIT

  case "$resolved_backend" in
    systemd)
      ACTIVE_SCOPE_UNIT="safe-run-$$-${RANDOM}"
      local -a sd_cmd=(
        systemd-run --user --scope --quiet --collect
        "--unit=${ACTIVE_SCOPE_UNIT}"
      )
      if [ "$mem_bytes" -gt 0 ]; then
        sd_cmd+=(-p "MemoryMax=${mem_bytes}")
      fi
      sd_cmd+=(-p "MemorySwapMax=${swap_bytes}")
      if [ "$max_procs" -gt 0 ]; then
        sd_cmd+=(-p "TasksMax=${max_procs}")
      fi
      if [ "$timeout_sec" -gt 0 ]; then
        sd_cmd+=(-p "RuntimeMaxSec=$((timeout_sec + 5))" -p "TimeoutStopSec=5s" -p "KillMode=control-group")
      fi
      if [ "$cpus" -gt 0 ]; then
        sd_cmd+=(-p "CPUQuota=$((cpus * 100))%")
      fi
      sd_cmd+=(-- "$@")
      if [ "$timeout_sec" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
        run_argv=(timeout -k 5s "$timeout_sec" "${sd_cmd[@]}")
      else
        run_argv=("${sd_cmd[@]}")
      fi
      ;;

    ulimit)
      local target_base
      target_base="$(basename "$1")"
      local apply_as=1
      if [ "$backend" = "auto" ] && is_high_vsz_runtime "$target_base"; then
        apply_as=0
      fi
      local -a inner=("$@")
      if [ "$mem_bytes" -gt 0 ] && [ "$apply_as" -eq 1 ] && command -v prlimit >/dev/null 2>&1; then
        inner=(prlimit "--as=${mem_bytes}" -- "${inner[@]}")
      fi
      local safe_nproc=0
      if [ "$max_procs" -gt 0 ]; then
        local cur_procs=0
        if command -v ps >/dev/null 2>&1; then
          cur_procs="$(ps -u "$(id -u)" -o pid= 2>/dev/null | wc -l | tr -d ' ' || echo 0)"
        fi
        safe_nproc="$max_procs"
        if [ $((cur_procs + 64)) -gt "$safe_nproc" ]; then
          safe_nproc=$((cur_procs + 64))
        fi
      fi
      local -a wrap_cmd=(bash -c '
        lim_u="$1"; lim_v_kb="$2"; shift 2
        if [ "$lim_u" -gt 0 ]; then ulimit -u "$lim_u" 2>/dev/null || true; fi
        if [ "$lim_v_kb" -gt 0 ]; then ulimit -v "$lim_v_kb" 2>/dev/null || true; fi
        exec "$@"
      ' _)
      local ulimit_v_kb=0
      if [ "$mem_bytes" -gt 0 ] && [ "$apply_as" -eq 1 ] && ! command -v prlimit >/dev/null 2>&1; then
        ulimit_v_kb=$((mem_bytes / 1024))
      fi
      wrap_cmd+=("$safe_nproc" "$ulimit_v_kb" "${inner[@]}")
      if [ "$timeout_sec" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
        run_argv=(timeout -k 5s "$timeout_sec" "${wrap_cmd[@]}")
      else
        run_argv=("${wrap_cmd[@]}")
      fi
      ;;

    none)
      if [ "$timeout_sec" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
        run_argv=(timeout -k 5s "$timeout_sec" "$@")
      else
        run_argv=("$@")
      fi
      ;;
  esac

  local start_ts rc elapsed
  start_ts="$(date +%s)"
  set +e
  if [ "$max_output_kb" -gt 0 ]; then
    OUTPUT_TMP_FILE="$(mktemp)"
    "${run_argv[@]}" >"$OUTPUT_TMP_FILE" 2>&1
    rc=$?
    local max_bytes=$((max_output_kb * 1024))
    local out_size=0
    out_size="$(wc -c <"$OUTPUT_TMP_FILE" | tr -d ' ')"
    head -c "$max_bytes" "$OUTPUT_TMP_FILE"
    if [ "$out_size" -gt "$max_bytes" ]; then
      printf '\n[safe-run] OUTPUT TRUNCATED at %s KiB (total %s bytes)\n' "$max_output_kb" "$out_size" >&2
    fi
  else
    "${run_argv[@]}"
    rc=$?
  fi
  set -e
  elapsed=$(( $(date +%s) - start_ts ))

  # Immediately reap any surviving detached/setsid orphans inside the scope
  cleanup_exec
  ACTIVE_SCOPE_UNIT=""
  OUTPUT_TMP_FILE=""

  if [ "$timeout_sec" -gt 0 ] && [ "$rc" -eq 143 ] && [ "$elapsed" -ge "$timeout_sec" ]; then
    rc=124
  fi

  if [ "$quiet" -eq 0 ]; then
    if [ "$rc" -eq 137 ]; then
      printf '[safe-run] KILLED (exit 137 — exceeded MemoryMax=%s with SwapMax=%s); refactor to stream/chunk data or bound caches instead of raising memory blindly.\n' \
        "$mem_label" "$swap_req" >&2
    elif [ "$rc" -eq 124 ]; then
      printf '[safe-run] TIMED OUT after %ss; all descendant processes reaped.\n' "$timeout_sec" >&2
    fi
  fi

  return "$rc"
}

main() {
  if [ $# -eq 0 ]; then
    usage 2
  fi
  case "$1" in
    check)    shift; cmd_check "$@" ;;
    exec)     shift; cmd_exec "$@" ;;
    -h|--help) usage 0 ;;
    *)        cmd_exec "$@" ;;
  esac
}

main "$@"
