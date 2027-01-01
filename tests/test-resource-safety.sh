#!/usr/bin/env bash
# Behavioral tests for GenericStandards resource & harness safety:
#   - shared/safe-run.sh (check admission, OOM cgroup/limit kill, timeout + setsid orphan reaping)
#   - shared/live-runner.sh (--mem / --timeout bounded payload execution)
#   - shared/guard-command.py (fork bombs, unbounded make -j, detached nohup/setsid/disown)
#   - shared/check-python-standards.py (PS115 unbounded caches + --include-research)

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SAFE_RUN="$REPO/shared/safe-run.sh"
LIVE="$REPO/shared/live-runner.sh"
GUARD="$REPO/shared/guard-command.py"
PY_CHK="$REPO/shared/check-python-standards.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

ok()   { echo "ok: $1"; PASS=$((PASS+1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

run_guard_agy() {
  local cmd="$1" want_dec="$2" label="$3"
  local payload out rc
  payload="$(python3 -c 'import json, sys; print(json.dumps({"cwd": sys.argv[1], "toolCall": {"name": "run_command", "args": {"CommandLine": sys.argv[2]}}}))' "$WORK" "$cmd")"
  out="$(python3 "$GUARD" <<<"$payload" 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ] && python3 - "$out" "$want_dec" <<'PY' 2>/dev/null
import json, sys
d = json.loads(sys.argv[1])
assert d.get("decision") == sys.argv[2], f"got {d}"
PY
  then
    ok "guard (agy): $label -> $want_dec"
  else
    fail "guard (agy): $label (rc=$rc out=$out, wanted $want_dec)"
  fi
}

run_guard_claude() {
  local cmd="$1" want_dec="$2" label="$3"
  local payload out rc
  payload="$(python3 -c 'import json, sys; print(json.dumps({"cwd": sys.argv[1], "tool_name": "Bash", "tool_input": {"command": sys.argv[2]}}))' "$WORK" "$cmd")"
  set +e
  out="$(python3 "$GUARD" <<<"$payload" 2>/dev/null)"
  rc=$?
  set -e
  if [ "$want_dec" = "allow" ]; then
    if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
      ok "guard (claude): $label -> allow"
    else
      fail "guard (claude): $label (rc=$rc out=$out, wanted allow)"
    fi
  elif [ "$want_dec" = "deny" ]; then
    if [ "$rc" -eq 2 ] && python3 - "$out" <<'PY' 2>/dev/null
import json, sys
d = json.loads(sys.argv[1])
assert d.get("hookSpecificOutput", {}).get("permissionDecision") == "deny"
PY
    then
      ok "guard (claude): $label -> deny"
    else
      fail "guard (claude): $label (rc=$rc out=$out, wanted deny)"
    fi
  fi
}

# --- 1-5: safe-run.sh check admission & subagent throttling ---
MEM_OK="$WORK/mem_ok"
cat >"$MEM_OK" <<'EOF'
MemTotal:       22528000 kB
MemFree:         4000000 kB
MemAvailable:   16384000 kB
SwapTotal:       5242880 kB
SwapFree:        5000000 kB
EOF
PSI_OK="$WORK/psi_ok"
cat >"$PSI_OK" <<'EOF'
some avg10=0.00 avg60=0.00 avg300=0.00 total=0
full avg10=0.00 avg60=0.00 avg300=0.00 total=0
EOF

out="$(_SAFE_RUN_MEMINFO="$MEM_OK" _SAFE_RUN_PSI="$PSI_OK" _SAFE_RUN_NPROC=8 "$SAFE_RUN" check)"
rc=$?
sub="$(awk -F= '/^RECOMMENDED_MAX_SUBAGENTS=/{print $2}' <<<"$out")"
if [ "$rc" -eq 0 ] && grep -qF "ADMIT=yes" <<<"$out" && [ "${sub:-0}" -ge 4 ]; then
  ok "safe-run check: healthy host -> ADMIT=yes, RECOMMENDED_MAX_SUBAGENTS=$sub"
else
  fail "safe-run check healthy host: rc=$rc out=$out"
fi

MEM_LOW="$WORK/mem_low"
cat >"$MEM_LOW" <<'EOF'
MemTotal:       22528000 kB
MemFree:          300000 kB
MemAvailable:    1500000 kB
SwapTotal:       5242880 kB
SwapFree:        4000000 kB
EOF
set +e
out="$(_SAFE_RUN_MEMINFO="$MEM_LOW" _SAFE_RUN_PSI="$PSI_OK" "$SAFE_RUN" check)"
rc=$?
set -e
if [ "$rc" -eq 75 ] && grep -qF "ADMIT=no" <<<"$out" && grep -qF "REASON=low_mem_available" <<<"$out" && grep -qF "RECOMMENDED_MAX_SUBAGENTS=0" <<<"$out"; then
  ok "safe-run check: low MemAvailable -> exit 75, ADMIT=no, REASON=low_mem_available"
else
  fail "safe-run check low MemAvailable: rc=$rc out=$out"
fi

out_adv="$(_SAFE_RUN_MEMINFO="$MEM_LOW" _SAFE_RUN_PSI="$PSI_OK" "$SAFE_RUN" check --advisory)"
rc_adv=$?
if [ "$rc_adv" -eq 0 ] && grep -qF "ADMIT=no" <<<"$out_adv"; then
  ok "safe-run check --advisory: reports ADMIT=no while exiting 0"
else
  fail "safe-run check --advisory: rc=$rc_adv out=$out_adv"
fi

MEM_MID="$WORK/mem_mid"
cat >"$MEM_MID" <<'EOF'
MemTotal:       22528000 kB
MemFree:         2000000 kB
MemAvailable:    8192000 kB
SwapTotal:       5242880 kB
SwapFree:        4000000 kB
EOF
PSI_HIGH="$WORK/psi_high"
cat >"$PSI_HIGH" <<'EOF'
some avg10=45.00 avg60=20.00 avg300=10.00 total=1000
full avg10=29.50 avg60=12.00 avg300=5.00 total=500
EOF
set +e
out="$(_SAFE_RUN_MEMINFO="$MEM_MID" _SAFE_RUN_PSI="$PSI_HIGH" "$SAFE_RUN" check)"
rc=$?
set -e
if [ "$rc" -eq 75 ] && grep -qF "ADMIT=no" <<<"$out" && grep -qF "REASON=high_memory_psi" <<<"$out" && grep -qF "RECOMMENDED_MAX_SUBAGENTS=0" <<<"$out"; then
  ok "safe-run check: high PSI full avg10 -> exit 75, REASON=high_memory_psi"
else
  fail "safe-run check high PSI: rc=$rc out=$out"
fi

MEM_SWAP_EXHAUST="$WORK/mem_swap_exhaust"
cat >"$MEM_SWAP_EXHAUST" <<'EOF'
MemTotal:       22528000 kB
MemFree:          500000 kB
MemAvailable:    5200000 kB
SwapTotal:       5242880 kB
SwapFree:            100 kB
EOF
set +e
out="$(_SAFE_RUN_MEMINFO="$MEM_SWAP_EXHAUST" _SAFE_RUN_PSI="$PSI_OK" "$SAFE_RUN" check)"
rc=$?
set -e
if [ "$rc" -eq 75 ] && grep -qF "ADMIT=no" <<<"$out" && grep -qF "REASON=swap_exhausted" <<<"$out"; then
  ok "safe-run check: exhausted swap with tight headroom -> exit 75, REASON=swap_exhausted"
else
  fail "safe-run check swap exhausted: rc=$rc out=$out"
fi

set +e
out="$(_SAFE_RUN_MEMINFO="$MEM_LOW" _SAFE_RUN_PSI="$PSI_OK" "$SAFE_RUN" -- echo should-not-run 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 75 ] && grep -qF "REFUSED (low_mem_available)" <<<"$out"; then
  ok "safe-run exec: refuses launch on thrashing host without --force (exit 75)"
else
  fail "safe-run exec refusal: rc=$rc out=$out"
fi

out="$(_SAFE_RUN_MEMINFO="$MEM_LOW" _SAFE_RUN_PSI="$PSI_OK" "$SAFE_RUN" --force --mem 128M --timeout 10 -- echo forced-ok)"
rc=$?
if [ "$rc" -eq 0 ] && grep -qF "forced-ok" <<<"$out"; then
  ok "safe-run exec --force: bypasses admission while keeping bounded execution"
else
  fail "safe-run exec --force: rc=$rc out=$out"
fi

# --- 6: Physical RAM + zero-swap OOM kill ---
t0="$(date +%s)"
set +e
oom_out="$("$SAFE_RUN" --force --mem 64M --swap-max 0 --timeout 15 -- python3 -c 'x = bytearray(220 * 1024 * 1024); print(len(x))' 2>&1)"
oom_rc=$?
set -e
oom_elapsed=$(( $(date +%s) - t0 ))
if [ "$oom_rc" -ne 0 ] && [ "$oom_elapsed" -lt 10 ]; then
  ok "safe-run OOM containment: 220M alloc killed under 64M cap (rc=$oom_rc in ${oom_elapsed}s)"
else
  fail "safe-run OOM containment: rc=$oom_rc elapsed=${oom_elapsed}s out=$oom_out"
fi

# --- 7: Timeout + setsid() grandchild orphan reaping ---
marker_to="gs_timeout_orphan_$$_${RANDOM}"
t0="$(date +%s)"
set +e
"$SAFE_RUN" --force --mem 256M --timeout 1 -- bash -c "python3 -c 'import os, time; os.setsid(); time.sleep(30)' $marker_to </dev/null >/dev/null 2>&1 & sleep 30" >/dev/null 2>&1
to_rc=$?
set -e
to_elapsed=$(( $(date +%s) - t0 ))
sleep 0.2
survivors="$(pgrep -f "$marker_to" || true)"
if [ "$to_rc" -ne 0 ] && [ "$to_elapsed" -lt 6 ] && [ -z "$survivors" ]; then
  ok "safe-run timeout: killed parent + setsid() grandchild cleanly (rc=$to_rc, 0 orphans)"
else
  fail "safe-run timeout: rc=$to_rc elapsed=${to_elapsed}s survivors='$survivors'"
  pkill -9 -f "$marker_to" 2>/dev/null || true
fi

# --- 8: Early-exit setsid() orphan reaping (exact PPID=1014 leak scenario) ---
if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope --quiet -- true >/dev/null 2>&1; then
  marker_early="gs_early_orphan_$$_${RANDOM}"
  "$SAFE_RUN" --force --mem 256M --timeout 15 -- bash -c "python3 -c 'import os, time; os.setsid(); time.sleep(30)' $marker_early </dev/null >/dev/null 2>&1 & exit 0" >/dev/null 2>&1
  early_rc=$?
  sleep 0.2
  survivors="$(pgrep -f "$marker_early" || true)"
  if [ "$early_rc" -eq 0 ] && [ -z "$survivors" ]; then
    ok "safe-run early-exit reaper: 0 surviving setsid() orphans after foreground exit 0"
  else
    fail "safe-run early-exit reaper: rc=$early_rc survivors='$survivors'"
    pkill -9 -f "$marker_early" 2>/dev/null || true
  fi
else
  ok "safe-run early-exit reaper: skipped (systemd user scope unavailable on host)"
fi

# --- live-runner.sh bounded payload execution ---
live_out="$("$LIVE" run --surface headless --mem 128M --timeout 10 -- echo "bounded-live-ok")"
live_rc=$?
if [ "$live_rc" -eq 0 ] && grep -qF "bounded-live-ok" <<<"$live_out"; then
  ok "live-runner --mem/--timeout: executes bounded payload cleanly"
else
  fail "live-runner --mem/--timeout: rc=$live_rc out=$live_out"
fi

# --- 9-11: guard-command.py resource & harness blocks (agy + claude) ---
run_guard_agy ':(){ :|:& };:' deny "fork bomb blocked"
run_guard_claude ':(){ :|:& };:' deny "fork bomb blocked"

run_guard_agy 'make -j' deny "bare make -j blocked"
run_guard_claude 'make -j' deny "bare make -j blocked"
run_guard_agy 'make -j all' deny "make -j all blocked"
run_guard_agy 'make --jobs' deny "make --jobs blocked"
run_guard_agy 'make -kj' deny "make -kj blocked"
run_guard_agy 'make -j0' deny "make -j0 blocked"
run_guard_agy 'make -j4' allow "bounded make -j4 allowed"
run_guard_claude 'make -j4' allow "bounded make -j4 allowed"
run_guard_agy 'make -j 4' allow "bounded make -j 4 allowed"
run_guard_agy 'make --jobs=4' allow "bounded make --jobs=4 allowed"
run_guard_agy 'make -Cjobs test' allow "make -Cjobs test allowed (no false positive)"

run_guard_agy 'nohup python3 sweep.py &' deny "unbounded nohup blocked"
run_guard_claude 'nohup python3 sweep.py &' deny "unbounded nohup blocked"
run_guard_agy 'setsid python3 sweep.py' deny "unbounded setsid blocked"
run_guard_agy 'python3 sweep.py & disown' deny "disown blocked"
run_guard_claude 'python3 sweep.py & disown' deny "disown blocked"
run_guard_agy 'echo safe-run.sh; nohup python3 sweep.py &' deny "segment bypass nohup blocked"
run_guard_agy '.standards/shared/safe-run.sh --mem 2G --timeout 300 -- python3 sweep.py' allow "safe-run wrapped command allowed"
run_guard_claude '.standards/shared/safe-run.sh --mem 2G --timeout 300 -- python3 sweep.py' allow "safe-run wrapped command allowed"
run_guard_agy 'nohup .standards/shared/safe-run.sh --mem 2G --timeout 300 -- python3 sweep.py &' allow "nohup wrapping safe-run.sh allowed"

# --- 12-14: check-python-standards.py PS115 & --include-research ---
PS115_BAD="$WORK/ps115_bad"
mkdir -p "$PS115_BAD/src"
cat >"$PS115_BAD/src/caches.py" <<'EOF'
import functools
from functools import cache, lru_cache


@functools.cache
def compute_a(val: int) -> int:
    return val + 1


@cache
def compute_b(val: int) -> int:
    return val + 1


@functools.lru_cache(maxsize=None)
def compute_c(val: int) -> int:
    return val + 1


@lru_cache(None)
def compute_d(val: int) -> int:
    return val + 1
EOF
set +e
py_bad_out="$(python3 "$PY_CHK" "$PS115_BAD" 2>&1)"
py_bad_rc=$?
set -e
ps115_hits="$(grep -c "PS115" <<<"$py_bad_out" || true)"
if [ "$py_bad_rc" -eq 1 ] && [ "$ps115_hits" -eq 4 ]; then
  ok "check-python-standards PS115: flagged all 4 unbounded cache forms"
else
  fail "check-python-standards PS115 bad: rc=$py_bad_rc hits=$ps115_hits out=$py_bad_out"
fi

PS115_OK="$WORK/ps115_ok"
mkdir -p "$PS115_OK/src"
cat >"$PS115_OK/src/caches.py" <<'EOF'
import functools
from functools import cache, lru_cache

MAX_ENTRIES = 256


@functools.lru_cache(maxsize=MAX_ENTRIES)
def compute_a(val: int) -> int:
    return val + 1


@lru_cache()
def compute_b(val: int) -> int:
    return val + 1


@cache  # ps115: ignore
def compute_c(val: int) -> int:
    return val + 1
EOF
py_ok_out="$(python3 "$PY_CHK" "$PS115_OK" 2>&1)"
py_ok_rc=$?
if [ "$py_ok_rc" -eq 0 ] && grep -qF "0 violations" <<<"$py_ok_out"; then
  ok "check-python-standards PS115: allows bounded lru_cache and # ps115: ignore"
else
  fail "check-python-standards PS115 ok: rc=$py_ok_rc out=$py_ok_out"
fi

PS115_RES="$WORK/ps115_res"
mkdir -p "$PS115_RES/research/spike/artifacts"
cat >"$PS115_RES/research/spike/artifacts/leak.py" <<'EOF'
from functools import cache


@cache
def slurp(key: str) -> str:
    return key
EOF
res_default_out="$(python3 "$PY_CHK" "$PS115_RES" 2>&1)"
res_default_rc=$?
set +e
res_inc_out="$(python3 "$PY_CHK" --include-research "$PS115_RES" 2>&1)"
res_inc_rc=$?
set -e
if [ "$res_default_rc" -eq 0 ] && grep -qF "0 violations" <<<"$res_default_out" && [ "$res_inc_rc" -eq 1 ] && grep -qF "PS115" <<<"$res_inc_out"; then
  ok "check-python-standards --include-research: skips research/ by default, catches PS115 when enabled"
else
  fail "check-python-standards --include-research: def_rc=$res_default_rc inc_rc=$res_inc_rc out=$res_inc_out"
fi

echo
echo "resource-safety: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
