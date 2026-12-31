#!/usr/bin/env bash
# Behavioral tests for shared/check-ci-parity.py — verifies real shellcheck
# execution against .github/workflows/*.yml targets and catches gitignored/failing scripts.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CIP="$REPO/shared/check-ci-parity.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

ok()   { echo "ok: $1"; PASS=$((PASS+1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# 1. Repo without CI workflows passes immediately
EMPTY="$WORK/no-ci"
mkdir -p "$EMPTY"
if python3 "$CIP" "$EMPTY" >/dev/null 2>&1; then
  ok "check-ci-parity passes cleanly when no .github/workflows exist"
else
  fail "check-ci-parity failed on repo without CI workflows"
fi

# 2. Catches SC2034 shellcheck warning declared in .github/workflows/ci.yml
BAD_SC="$WORK/bad-sc"
mkdir -p "$BAD_SC/.github/workflows" "$BAD_SC/scripts"
cat >"$BAD_SC/.github/workflows/ci.yml" <<'EOF'
name: CI
on: [push]
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - run: |
          shellcheck -S warning \
            scripts/demo.sh
EOF
cat >"$BAD_SC/scripts/demo.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
unused_var=1
echo "hello"
EOF
bad_out="$(python3 "$CIP" "$BAD_SC" 2>&1 || true)"
if grep -qF "SC2034" <<<"$bad_out" && ! python3 "$CIP" "$BAD_SC" >/dev/null 2>&1; then
  ok "check-ci-parity catches SC2034 shellcheck warning from ci.yml"
else
  fail "check-ci-parity missed SC2034 shellcheck warning: $bad_out"
fi

# 3. Passes once SC2034 is fixed
cat >"$BAD_SC/scripts/demo.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "hello"
EOF
if python3 "$CIP" "$BAD_SC" >/dev/null 2>&1; then
  ok "check-ci-parity passes once ci.yml shellcheck target is clean"
else
  fail "check-ci-parity failed on clean script"
  python3 "$CIP" "$BAD_SC" || true
fi

# 4. Catches missing CI-referenced target file
MISS="$WORK/missing"
mkdir -p "$MISS/.github/workflows"
cat >"$MISS/.github/workflows/ci.yml" <<'EOF'
name: CI
jobs:
  lint:
    steps:
      - run: shellcheck -S warning scripts/nonexistent.sh
EOF
miss_out="$(python3 "$CIP" "$MISS" 2>&1 || true)"
if grep -qF "target missing on disk: scripts/nonexistent.sh" <<<"$miss_out"; then
  ok "check-ci-parity catches missing shellcheck target file"
else
  fail "check-ci-parity missed missing target file: $miss_out"
fi

echo
echo "ci-parity: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
