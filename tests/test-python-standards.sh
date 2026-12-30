#!/usr/bin/env bash
# Tests for shared/check-python-standards.py — fixture projects with
# known violations, asserting each PS code fires (and doesn't fire) correctly.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$REPO/shared/check-python-standards.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0

expect() {
  # expect <name> <fixture-dir> <expected-exit> <must-grep>...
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

# --- clean project passes ---
d="$(fixture clean)"; mkdir -p "$d/src/app/api" "$d/tests"
cat >"$d/src/app/api/user_handler.py" <<'EOF'
"""One class, constants named, HTTPStatus used."""
from http import HTTPStatus

MAX_RETRIES = 3
DEFAULT_MODE = "verbose"


class UserHandler:
    def status_ok(self, status: int) -> bool:
        return status == HTTPStatus.OK
EOF
: >"$d/src/app/__init__.py"
: >"$d/src/app/api/__init__.py"
printf '"""Package docstring only."""\n' >"$d/tests/__init__.py"
cat >"$d/tests/test_user_handler.py" <<'EOF'
def test_status_ok():
    assert "anything" == "anything"  # literals fine in tests
EOF
expect "clean project passes" "$d" 0 "0 violations"

# --- PS101: second class in a module ---
d="$(fixture ps101)"
printf 'class First:\n    pass\n\nclass Second:\n    pass\n' >"$d/models.py"
expect "PS101 second class flagged" "$d" 1 "PS101" "Second"

# --- PS102: code in __init__.py ---
d="$(fixture ps102)"; mkdir -p "$d/pkg"
printf 'from .impl import thing\nVERSION = "1.0"\n' >"$d/pkg/__init__.py"
expect "PS102 code in __init__" "$d" 1 "PS102"

# --- PS103: misplaced / misnamed tests ---
d="$(fixture ps103a)"
printf 'def test_root():\n    pass\n' >"$d/test_stray.py"
expect "PS103 test file outside tests/" "$d" 1 "PS103"

d="$(fixture ps103b)"; mkdir -p "$d/tests"
printf 'HELPER = 1\n' >"$d/tests/helper_utils.py"
expect "PS103 non-test name inside tests/" "$d" 1 "PS103"

d="$(fixture ps103c)"
printf 'def test_hidden():\n    pass\n' >"$d/logic.py"
expect "PS103 test function in src module" "$d" 1 "PS103" "test_hidden"

# --- PS104: magic values in comparisons ---
d="$(fixture ps104)"
cat >"$d/checker.py" <<'EOF'
def classify(mode: str, retries: int) -> bool:
    if mode == "production":
        return True
    return retries == 7
EOF
expect "PS104 magic string and number" "$d" 1 \
  "PS104 magic string 'production'" "PS104 magic number 7"

# --- PS105: bare HTTP status codes ---
d="$(fixture ps105)"
cat >"$d/client.py" <<'EOF'
def check(resp, make_response):
    make_response(status_code=500)
    return resp.status_code == 404
EOF
expect "PS105 bare status codes" "$d" 1 \
  "PS105 bare HTTP status 404" "PS105 bare HTTP status 500"

# --- PS106: unlabeled literals in function bodies ---
d="$(fixture ps106)"
cat >"$d/worker.py" <<'EOF'
def start(sleep):
    sleep(30)
    return "started"
EOF
expect "PS106 unlabeled call arg and return" "$d" 1 \
  "PS106 unlabeled literal 30" "PS106 unlabeled literal 'started'"

d="$(fixture ps106ok)"
cat >"$d/worker.py" <<'EOF'
def start(sleep, retries=3):
    delay = 30
    sleep(delay)
    return f"started after {delay} seconds"
EOF
expect "PS106 labeled/default/f-string allowed" "$d" 0 "0 violations"

# --- PS107: same literal used twice ---
d="$(fixture ps107)"
cat >"$d/clients.py" <<'EOF'
def primary():
    url = "https://api.example.com"
    return url


def fallback():
    base = "https://api.example.com"
    return base
EOF
expect "PS107 repeated literal" "$d" 1 \
  "PS107 literal 'https://api.example.com' used 2x"

# --- PS108: swallowed / unused exceptions ---
d="$(fixture ps108)"
cat >"$d/fragile.py" <<'EOF'
def load(op):
    try:
        op()
    except ValueError:
        pass
    try:
        op()
    except KeyError as exc:
        return None
EOF
expect "PS108 swallowed and unused exceptions" "$d" 1 \
  "PS108 exception silently swallowed" \
  "PS108 caught exception 'exc' is never used"

d="$(fixture ps108ok)"
cat >"$d/sturdy.py" <<'EOF'
import logging

log = logging.getLogger(__name__)


def load(op):
    try:
        op()
    except ValueError as exc:
        log.error("load failed: %s", exc)
        raise
EOF
expect "PS108 logged and re-raised handler passes" "$d" 0 "0 violations"

# --- PS109: print goes through the logger ---
d="$(fixture ps109)"
printf 'def greet(name):\n    print(f"hello {name}")\n' >"$d/greeter.py"
expect "PS109 print flagged" "$d" 1 "PS109 print() call"

# --- PS110: stack traces gated to DEBUG ---
d="$(fixture ps110)"
cat >"$d/reporter.py" <<'EOF'
import logging

log = logging.getLogger(__name__)


def run(op):
    try:
        op()
    except RuntimeError as exc:
        log.exception("op failed: %s", exc)
    try:
        op()
    except ValueError as exc:
        log.error("op failed: %s", exc, exc_info=True)
EOF
expect "PS110 exception() and bare exc_info flagged" "$d" 1 \
  "PS110 logger.exception() always prints a stack trace" \
  "PS110 exc_info=True on logger.error()"

d="$(fixture ps110ok)"
cat >"$d/reporter.py" <<'EOF'
import logging

log = logging.getLogger(__name__)


def run(op):
    try:
        op()
    except RuntimeError as exc:
        log.error("op failed: %s", exc,
                  exc_info=log.isEnabledFor(logging.DEBUG))
    try:
        op()
    except ValueError as exc:
        log.debug("op failed: %s", exc, exc_info=True)
        raise
EOF
expect "PS110 gated exc_info and debug trace pass" "$d" 0 "0 violations"

# --- message text exempt from literal rules ---
d="$(fixture messages)"
cat >"$d/engine.py" <<'EOF'
import logging

log = logging.getLogger(__name__)


class Engine:
    def configure(self, parser) -> None:
        parser.add_argument("--log-level", default="INFO",
                            help="logging verbosity")

    def run(self) -> None:
        try:
            log.info("starting engine")
        except RuntimeError as exc:
            log.error("engine failed: %s", exc)
            raise RuntimeError("engine stopped") from exc
EOF
expect "raise/logger/argparse messages exempt" "$d" 0 "0 violations"

# --- the scaffold's log_setup.py + main.py templates are checker-clean ---
d="$(fixture scaffold)"; mkdir -p "$d/src/app"
: >"$d/src/app/__init__.py"
cat >"$d/src/app/log_setup.py" <<'EOF'
"""Unified logging configuration — the single place output format is defined."""

import logging
import sys

LOG_FORMAT = "%(asctime)s %(levelname)-8s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%d %H:%M:%S"
RESET = "\x1b[0m"
LEVEL_COLORS = {
    "DEBUG": "\x1b[36m",  # cyan
    "INFO": "\x1b[32m",  # green
    "WARNING": "\x1b[33m",  # yellow
    "ERROR": "\x1b[31m",  # red
    "CRITICAL": "\x1b[1;31m",  # bold red
}


class ColorFormatter(logging.Formatter):
    """Colorize the level name so severity is visible at a glance."""

    def format(self, record: logging.LogRecord) -> str:
        """Format the record, coloring its level name for terminals."""
        original = record.levelname
        color = LEVEL_COLORS.get(original)
        if color:
            record.levelname = f"{color}{original}{RESET}"
        formatted = super().format(record)
        record.levelname = original
        return formatted


def configure_logging(level_name: str = "INFO") -> None:
    """Configure the root logger once, at the entry point.

    Colors only when writing to a terminal — plain when piped/redirected.

    Args:
        level_name: Logging level name, e.g. "INFO" or "DEBUG".
    """
    level = getattr(logging, level_name.upper(), logging.INFO)
    handler = logging.StreamHandler()
    formatter_class = ColorFormatter if sys.stderr.isatty() else logging.Formatter
    handler.setFormatter(formatter_class(LOG_FORMAT, datefmt=DATE_FORMAT))
    logging.basicConfig(level=level, handlers=[handler])


def log_error(logger: logging.Logger, message: str, exc: BaseException) -> None:
    """Log an error with the standard display policy.

    The user always sees "message: {exc}"; the full stack trace is
    attached only when DEBUG is enabled.

    Args:
        logger: The module's logger.
        message: What was being attempted when it failed.
        exc: The caught exception.
    """
    logger.error("%s: %s", message, exc, exc_info=logger.isEnabledFor(logging.DEBUG))
EOF
cat >"$d/src/app/main.py" <<'EOF'
"""Application entry point."""

import argparse
import logging
import sys

from .log_setup import configure_logging, log_error

LOG_LEVELS = ["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"]

log = logging.getLogger(__name__)


def parse_args() -> argparse.Namespace:
    """Parse command-line arguments."""
    parser = argparse.ArgumentParser(description="<what this app does>")
    parser.add_argument("--log-level", default="INFO", choices=LOG_LEVELS, help="logging verbosity")
    return parser.parse_args()


def main() -> int:
    """Run the application; return the process exit code."""
    args = parse_args()
    configure_logging(args.log_level)
    try:
        log.info("starting")
        return 0
    except Exception as exc:  # top level: message always, trace only at DEBUG
        log_error(log, "unhandled error", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
EOF
expect "scaffold logging templates are clean" "$d" 0 "0 violations"

# --- research/ is exempt from the gate ---
d="$(fixture research)"; mkdir -p "$d/research/queue-benchmark/artifacts"
cat >"$d/research/queue-benchmark/artifacts/bench.py" <<'EOF'
def bench():
    print("quick and dirty")
    return 12345
EOF
expect "research/ code exempt from all checks" "$d" 0 "0 violations"

# --- PS108 catches lazy `_ = exc` / bare `exc` bypasses ---
d="$(fixture ps108bypass)"
cat >"$d/sneaky.py" <<'EOF'
def load(op):
    try:
        op()
    except ValueError as exc:
        _ = exc
        return None
EOF
expect "PS108 catches _ = exc bypass" "$d" 1 \
  "PS108 caught exception 'exc' is never used"

# --- PS106 allows Python 3.10+ match/case literal patterns ---
d="$(fixture ps106match)"
cat >"$d/router.py" <<'EOF'
def dispatch(cmd: str) -> int:
    match cmd:
        case "start":
            return 1
        case "stop":
            return 0
        case _:
            return -1
EOF
expect "PS106 allows match/case literal patterns" "$d" 0 "0 violations"

# --- PS111: sprawling function (> 60 lines) flagged ---
d="$(fixture ps111)"
{
  printf 'def giant() -> int:\n'
  printf '    total = 0\n'
  for i in $(seq 1 65); do
    printf '    total += 1\n'
  done
  printf '    return total\n'
} >"$d/sprawl.py"
expect "PS111 catches >60-line function" "$d" 1 "PS111 function 'giant' spans"

# --- PS112: subprocess shell=True and missing timeout= flagged; safe call passes ---
d="$(fixture ps112bad)"
cat >"$d/runner.py" <<'EOF'
import subprocess


def run_bad(cmd: str) -> None:
    subprocess.run(cmd, shell=True)
EOF
expect "PS112 catches shell=True and missing timeout=" "$d" 1 \
  "PS112 subprocess.run() with shell=True" \
  "PS112 subprocess.run() missing explicit timeout="

d="$(fixture ps112ok)"
cat >"$d/runner.py" <<'EOF'
import subprocess

CMD_TIMEOUT = 10


def run_ok(argv: list[str]) -> None:
    subprocess.run(argv, check=True, timeout=CMD_TIMEOUT)
EOF
expect "PS112 allows argv list with explicit timeout=" "$d" 0 "0 violations"

# --- PS113: unsafe tempfile.mktemp / pickle.loads / yaml.load flagged ---
d="$(fixture ps113)"
cat >"$d/unsafe.py" <<'EOF'
import pickle
import tempfile
import yaml


def bad(raw: bytes, text: str):
    path = tempfile.mktemp()
    obj = pickle.loads(raw)
    cfg = yaml.load(text)
    return path, obj, cfg
EOF
expect "PS113 catches mktemp, pickle.loads, and unsafe yaml.load" "$d" 1 \
  "PS113 unsafe tempfile.mktemp()" \
  "PS113 unsafe pickle.loads()" \
  "PS113 unsafe yaml.load()"

# --- allowed patterns don't fire ---
d="$(fixture allowed)"
cat >"$d/entry.py" <<'EOF'
LIMIT = 10


def run(count: int) -> bool:
    return count == 0 or count == 1 or count == -1


if __name__ == "__main__":
    run(LIMIT)
EOF
expect "sentinels and __main__ guard allowed" "$d" 0 "0 violations"

# --- PS114: production stubs flagged; abstract/overload/Protocol/# noop allowed ---
d="$(fixture ps114bad)"; mkdir -p "$d/src/app" "$d/tests"
cat >"$d/src/app/stubs.py" <<'EOF'
def stub_pass() -> None:
    pass


def stub_ellipsis() -> None:
    ...


def stub_not_impl() -> None:
    raise NotImplementedError("later")
EOF
cat >"$d/tests/test_stubs.py" <<'EOF'
def test_empty() -> None:
    pass


def test_fake() -> None:
    assert True
EOF
expect "PS114 catches production stubs and vacuous tests" "$d" 1 \
  "PS114 stub function 'stub_pass'" \
  "PS114 stub function 'stub_ellipsis'" \
  "PS114 stub function 'stub_not_impl'" \
  "PS114 vacuous test 'test_empty'" \
  "PS114 vacuous 'assert True' in 'test_fake'"

d="$(fixture ps114ok)"; mkdir -p "$d/src/app" "$d/tests"
cat >"$d/src/app/contracts.py" <<'EOF'
from abc import ABC, abstractmethod
from typing import Protocol, overload


@overload
def parse(value: int) -> int: ...
@overload
def parse(value: str) -> str: ...
def parse(value):
    return value


class Reader(Protocol):
    def read(self) -> bytes: ...
EOF
cat >"$d/src/app/base_hook.py" <<'EOF'
from abc import ABC, abstractmethod


class BaseHook(ABC):
    @abstractmethod
    def run(self) -> int:
        raise NotImplementedError

    def on_close(self) -> None:
        pass  # noop
EOF
cat >"$d/tests/test_contracts.py" <<'EOF'
def test_parse_real() -> None:
    result = 2 + 2
    assert result == 4
EOF
expect "PS114 allows @abstractmethod, @overload, Protocol, # noop, and real tests" "$d" 0 "0 violations"

echo
echo "python-standards: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
