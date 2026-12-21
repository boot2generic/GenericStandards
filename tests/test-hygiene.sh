#!/usr/bin/env bash
# Tests for shared/check-hygiene.py — secret, host-path, AI attribution,
# and unignored .env detection.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$REPO/shared/check-hygiene.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

expect() {
  local name="$1" dir="$2" want_exit="$3"; shift 3
  local out got_exit
  out="$(python3 "$CHECK" "$dir" 2>&1)"; got_exit=$?
  local ok=1
  [ "$got_exit" = "$want_exit" ] || { echo "FAIL: $name — exit $got_exit, wanted $want_exit"; ok=0; }
  for pat in "$@"; do
    grep -qF "$pat" <<<"$out" || { echo "FAIL: $name — missing: $pat"; ok=0; }
  done
  if [ "$ok" = 1 ]; then echo "ok: $name"; PASS=$((PASS+1)); else
    echo "$out" | sed 's/^/    /'; FAIL=$((FAIL+1)); fi
}

fixture() { local d="$WORK/$1"; mkdir -p "$d"; echo "$d"; }

# --- clean repo passes (including placeholder /home/user/ and ignored .env) ---
d="$(fixture clean)"
printf '.env\n' >"$d/.gitignore"
printf 'SECRET=local-only\n' >"$d/.env"
printf 'DOC_PATH = "/home/user/project"\n' >"$d/app.py"
expect "clean repo passes" "$d" 0 "0 violations"

# --- HG101: secret / private key detected (built dynamically so this test file stays clean) ---
d="$(fixture hg101)"
{
  printf 'KEY = "%s%s"\n' 'AKIA' 'IOSFODNN7EXAMPLE'
  printf 'PEM = "%s%s"\n' '-----BEGIN RSA ' 'PRIVATE KEY-----'
} >"$d/leak.py"
expect "HG101 catches AWS key and private key block" "$d" 1 \
  "HG101 AWS access key ID" "HG101 private key block"

# --- HG102: hardcoded personal home path ---
d="$(fixture hg102)"
printf 'CFG = "%s%s"\n' '/home/' 'realperson/config.yaml' >"$d/cfg.py"
expect "HG102 catches hardcoded personal home path" "$d" 1 "HG102"

# --- HG103: AI attribution leak ---
d="$(fixture hg103)"
printf '%s %s\n' 'Co-Authored-By:' 'AI Assistant <noreply@ai-assistant.invalid>' >"$d/RELEASE.md"
expect "HG103 catches AI attribution leak" "$d" 1 "HG103"

# --- HG104: unignored .env ---
d="$(fixture hg104)"
printf 'API_KEY=123\n' >"$d/.env"
printf '__pycache__/\n' >"$d/.gitignore"
expect "HG104 catches unignored .env" "$d" 1 "HG104"

# --- inline ignore marker suppresses intentional fixture ---
d="$(fixture ignored)"
printf 'KEY = "%s%s"  # hygiene: ignore\n' 'AKIA' 'IOSFODNN7EXAMPLE' >"$d/fixture.py"
expect "inline hygiene: ignore suppresses violation" "$d" 0 "0 violations"

# --- GenericStandards repo itself is hygiene-clean ---
expect "GenericStandards repo itself passes check-hygiene" "$REPO" 0 "0 violations"

echo
echo "hygiene: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
