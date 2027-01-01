#!/usr/bin/env bash
# Tests for --telemetry-only and --allow-web options in install.sh.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="$REPO/install.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

ok()   { echo "ok: $1"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL + 1)); }

# --- --telemetry-only preserves telemetry env kill-switches and removes WebFetch/WebSearch deny ---
PROJ="$WORK/telemetry-only"
mkdir -p "$PROJ/.standards"
cat <<'JSON' >"$PROJ/.standards/settings.json"
{
  "env": {
    "LLM_BASE_URL": "http://127.0.0.1:8000/"
  },
  "permissions": {
    "deny": [
      "Bash(rm -rf:*)",
      "WebFetch",
      "WebSearch"
    ]
  }
}
JSON
chmod 0600 "$PROJ/.standards/settings.json"

bash "$INSTALL" --project "$PROJ" --no-telemetry --force >/dev/null
bash "$INSTALL" --project "$PROJ" --telemetry-only --force >/dev/null

MODE="$(stat -c '%a' "$PROJ/.standards/settings.json")"
if [ "$MODE" = "600" ] && python3 - "$PROJ/.standards/settings.json" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data["env"]["LLM_BASE_URL"] == "http://127.0.0.1:8000/"
assert data["env"]["DO_NOT_TRACK"] == "1"
assert data["env"]["DISABLE_TELEMETRY"] == "1"
assert data["env"]["DISABLE_ERROR_REPORTING"] == "1"
deny = data["permissions"]["deny"]
assert "WebFetch" not in deny, f"WebFetch still denied: {deny}"
assert "WebSearch" not in deny, f"WebSearch still denied: {deny}"
assert "Bash(rm -rf:*)" in deny, f"custom deny lost: {deny}"
PY
then
  ok "--telemetry-only keeps telemetry env kill-switches, removes WebFetch/WebSearch, keeps custom deny and 0600 mode"
else
  fail "--telemetry-only failed (mode=$MODE)"
fi

# --- --allow-web alone removes WebFetch/WebSearch without injecting --no-telemetry env ---
WEBONLY="$WORK/allow-web"
mkdir -p "$WEBONLY/.standards"
cat <<'JSON' >"$WEBONLY/.standards/settings.json"
{
  "permissions": {
    "deny": [
      "WebFetch",
      "WebSearch"
    ]
  }
}
JSON
chmod 0600 "$WEBONLY/.standards/settings.json"

bash "$INSTALL" --project "$WEBONLY" --allow-web --force >/dev/null
if python3 - "$WEBONLY/.standards/settings.json" <<'PY'
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data["permissions"]["deny"] == []
assert "DO_NOT_TRACK" not in data.get("env", {})
PY
then
  ok "--allow-web removes WebFetch/WebSearch without adding telemetry env"
else
  fail "--allow-web failed"
fi

echo
echo "telemetry-only: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
