#!/usr/bin/env python3
"""Check the suite's Python standards that ruff doesn't cover.

Usage: check-python-standards.py [--include-research] [DIR]

Codes:
  PS100  file could not be parsed
  PS101  more than one class in a module — one class per file
  PS102  code in __init__.py — it must stay empty (docstring only)
  PS103  test placement/naming — tests live in tests/ as test_*.py
  PS104  magic value in comparison — name it as an UPPER_SNAKE_CASE constant
  PS105  bare HTTP status code — use http.HTTPStatus
  PS106  unlabeled literal in a function body — assign it to a named
         variable or constant first
  PS107  same literal used more than once in a file — define it once as
         a constant
  PS108  caught exception not surfaced — log the error for the user or
         re-raise; no silent except/pass
  PS109  print() call — route output through the unified logger
  PS110  stack trace shown regardless of level — logger.exception() or
         exc_info=True on a non-debug call; use log_error() (or
         exc_info=logger.isEnabledFor(logging.DEBUG)) so the user sees
         "message: {exc}" normally and the trace only at DEBUG
  PS111  function spans more than 60 lines — split into smaller functions
  PS112  unsafe subprocess call — shell=True or missing explicit timeout=
  PS113  unsafe deserialization or temp API (pickle.load/loads, tempfile.mktemp,
         yaml.load without SafeLoader)
  PS114  unimplemented stub function (pass / ... / raise NotImplementedError
         outside @abstractmethod / @overload / Protocol / # noop) or vacuous
         test (pass / ... / assert True)
  PS115  unbounded in-memory cache (@functools.cache / @lru_cache(maxsize=None))
         — specify an explicit integer maxsize to prevent unbounded RAM growth

A literal counts as "labeled" when it appears in an assignment to a name,
a function-signature default, an f-string's static text, a dict key, an
annotation, or a docstring. Sentinels (None, True/False, -1/0/1, 0.0/1.0,
empty or single-character strings, empty bytes) never need a label.
Human-facing message text is exempt from PS106/PS107: arguments to raise,
to logger methods (debug/info/warning/error/critical/exception/log), to
print, to log_error (the standard helper), to argparse add_argument, and
help=/description=/epilog= keywords.

PS104–PS113 are skipped under tests/ (tests legitimately compare against
literal expected values and print debug output), and research/ is skipped
entirely (exploratory code is gate-exempt by standard). Exit 0 when clean,
1 when violations are found.
Stdlib only; runs on any Python 3.8+.
"""

import ast
import sys
from pathlib import Path

SKIP_DIRS = {
    ".git", ".venv", "venv", "__pycache__", ".mypy_cache", ".ruff_cache",
    ".pytest_cache", "node_modules", "build", "dist", ".eggs", ".tox",
    ".standards", ".claude", ".agent", ".agents", ".herdr", ".cursor",
    ".skill-backups", "target",
    "research",  # exploratory code is exempt from the gate by standard
}
ALLOWED_INTS = {-1, 0, 1}
ALLOWED_FLOATS = {0.0, 1.0}
HTTP_STATUS_RANGE = range(100, 600)
STATUS_KEYWORDS = {"status", "status_code", "code", "response_code", "error_code"}
TEST_DIR_NAME = "tests"
NON_TEST_FILES_OK = {"conftest.py", "__init__.py"}
REPR_LIMIT = 40
LOGGER_METHODS = {"debug", "info", "warning", "error", "critical",
                  "exception", "log"}
MESSAGE_KEYWORDS = {"help", "description", "epilog"}
MESSAGE_CALL_ATTRS = {"add_argument"} | LOGGER_METHODS
MESSAGE_CALL_NAMES = {"print", "log_error"}
NON_DEBUG_LOGGER_METHODS = LOGGER_METHODS - {"debug"}
MAX_FUNC_LINES = 60
SUBPROCESS_ALL = {"run", "Popen", "call", "check_call", "check_output"}
SUBPROCESS_SYNC = {"run", "call", "check_call", "check_output"}
SAFE_YAML_LOADERS = {"SafeLoader", "CSafeLoader", "BaseLoader", "CBaseLoader"}
STUB_EXEMPT_DECORATORS = {
    "abstractmethod", "abstractclassmethod", "abstractstaticmethod",
    "abstractproperty", "overload",
}
STUB_IGNORE_MARKERS = ("# noop", "standards: ignore", "ps114: ignore")
CACHE_IGNORE_MARKERS = ("standards: ignore", "ps115: ignore")


def iter_python_files(root: Path, include_research: bool = False):
    skip = SKIP_DIRS - {"research"} if include_research else SKIP_DIRS
    for path in sorted(root.rglob("*.py")):
        rel = path.relative_to(root)
        if any(part in skip for part in rel.parts):
            continue
        yield path, rel


def within_tests(rel: Path) -> bool:
    return TEST_DIR_NAME in rel.parts[:-1]


def is_sentinel(value) -> bool:
    if value is None or isinstance(value, bool):
        return True
    if isinstance(value, int):
        return value in ALLOWED_INTS
    if isinstance(value, float):
        return value in ALLOWED_FLOATS
    if isinstance(value, str):
        return len(value) < 2
    if isinstance(value, bytes):
        return len(value) < 1
    return True  # Ellipsis and other oddities


def short_repr(value) -> str:
    text = repr(value)
    if len(text) > REPR_LIMIT:
        text = text[:REPR_LIMIT] + "…"
    return text


def name_mentions_status(node: ast.expr) -> bool:
    if isinstance(node, ast.Name):
        label = node.id
    elif isinstance(node, ast.Attribute):
        label = node.attr
    else:
        return False
    label = label.lower()
    return "status" in label or "code" in label


def check_single_class(tree: ast.Module, report):
    classes = [n for n in tree.body if isinstance(n, ast.ClassDef)]
    for extra in classes[1:]:
        report(extra.lineno, "PS101",
               f"second class '{extra.name}' in module (also has "
               f"'{classes[0].name}') — one class per file")


def check_init_empty(tree: ast.Module, report):
    for node in tree.body:
        is_docstring = (isinstance(node, ast.Expr)
                        and isinstance(node.value, ast.Constant)
                        and isinstance(node.value.value, str))
        if not is_docstring:
            report(node.lineno, "PS102",
                   "__init__.py must contain no code (docstring only) — "
                   "move this to a concrete module")


def check_test_placement(rel: Path, tree: ast.Module, report):
    name = rel.name
    if within_tests(rel):
        if not name.startswith("test_") and name not in NON_TEST_FILES_OK:
            report(1, "PS103",
                   f"file in {TEST_DIR_NAME}/ must be named test_*.py "
                   "(or conftest.py)")
        return
    if name.startswith("test_"):
        report(1, "PS103",
               f"test file belongs under {TEST_DIR_NAME}/, mirroring src/")
        return
    for node in tree.body:
        if (isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
                and node.name.startswith("test_")):
            report(node.lineno, "PS103",
                   f"test function '{node.name}' belongs in "
                   f"{TEST_DIR_NAME}/test_*.py")


def mark_constants(sub: ast.AST, *sets):
    if sub is None:
        return
    for node in ast.walk(sub):
        if isinstance(node, ast.Constant):
            for target in sets:
                target.add(id(node))


def mark_assigned_constants(sub: ast.AST, labeled: set) -> None:
    """Mark constants directly inside an assignment RHS without exempting
    unlabeled arguments passed into function calls (e.g. `x = sleep(30)`)."""
    if sub is None:
        return
    if isinstance(sub, ast.Constant):
        labeled.add(id(sub))
        return
    if isinstance(sub, (ast.Call, ast.Lambda)):
        return
    if isinstance(sub, (ast.Tuple, ast.List, ast.Set)):
        for elt in sub.elts:
            mark_assigned_constants(elt, labeled)
    elif isinstance(sub, ast.Dict):
        for k in sub.keys:
            if k is not None:
                mark_assigned_constants(k, labeled)
        for v in sub.values:
            mark_assigned_constants(v, labeled)
    elif isinstance(sub, ast.UnaryOp):
        mark_assigned_constants(sub.operand, labeled)
    elif isinstance(sub, ast.BinOp):
        mark_assigned_constants(sub.left, labeled)
        mark_assigned_constants(sub.right, labeled)
    elif isinstance(sub, ast.BoolOp):
        for v in sub.values:
            mark_assigned_constants(v, labeled)
    elif isinstance(sub, ast.IfExp):
        mark_assigned_constants(sub.body, labeled)
        mark_assigned_constants(sub.orelse, labeled)
    elif isinstance(sub, ast.Subscript):
        mark_assigned_constants(sub.value, labeled)
        mark_assigned_constants(sub.slice, labeled)
    elif isinstance(sub, ast.Slice):
        mark_assigned_constants(sub.lower, labeled)
        mark_assigned_constants(sub.upper, labeled)
        mark_assigned_constants(sub.step, labeled)
    elif isinstance(sub, ast.Starred):
        mark_assigned_constants(sub.value, labeled)
    elif isinstance(sub, ast.NamedExpr):
        mark_assigned_constants(sub.value, labeled)


def collect_exemptions(tree: ast.Module):
    """labeled: exempt from PS106 (the literal has a name attached).
    uncounted: additionally exempt from PS107 counting (template/structural
    text: f-strings, dict keys, annotations, docstrings)."""
    labeled, uncounted = set(), set()
    for node in ast.walk(tree):
        if isinstance(node, (ast.Assign, ast.AnnAssign)) and node.value is not None:
            mark_assigned_constants(node.value, labeled)
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
            for default in list(node.args.defaults) + list(node.args.kw_defaults):
                if default is not None:
                    mark_constants(default, labeled)
        if isinstance(node, ast.JoinedStr):
            for value in node.values:
                if isinstance(value, ast.Constant):
                    labeled.add(id(value))
                    uncounted.add(id(value))
        if isinstance(node, ast.Dict):
            for key in node.keys:
                if isinstance(key, ast.Constant):
                    labeled.add(id(key))
                    uncounted.add(id(key))
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            annotations = [node.returns]
            args = node.args
            for arg in (args.posonlyargs + args.args + args.kwonlyargs
                        + [args.vararg, args.kwarg]):
                if arg is not None:
                    annotations.append(arg.annotation)
            for annotation in annotations:
                mark_constants(annotation, labeled, uncounted)
        if isinstance(node, ast.AnnAssign):
            mark_constants(node.annotation, labeled, uncounted)
        if isinstance(node, ast.Raise) and node.exc is not None:
            mark_constants(node.exc, labeled, uncounted)
        if isinstance(node, ast.Call):
            func = node.func
            is_message_call = (
                (isinstance(func, ast.Name) and func.id in MESSAGE_CALL_NAMES)
                or (isinstance(func, ast.Attribute)
                    and func.attr in MESSAGE_CALL_ATTRS))
            if is_message_call:
                for arg in node.args:
                    mark_constants(arg, labeled, uncounted)
                for keyword in node.keywords:
                    mark_constants(keyword.value, labeled, uncounted)
            else:
                for keyword in node.keywords:
                    if keyword.arg in MESSAGE_KEYWORDS:
                        mark_constants(keyword.value, labeled, uncounted)
        if hasattr(ast, "MatchValue") and isinstance(node, ast.MatchValue):
            mark_constants(node.value, labeled)
        if hasattr(ast, "MatchSingleton") and isinstance(node, ast.MatchSingleton):
            mark_constants(node, labeled)
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef,
                             ast.AsyncFunctionDef)):
            body = node.body
            if (body and isinstance(body[0], ast.Expr)
                    and isinstance(body[0].value, ast.Constant)
                    and isinstance(body[0].value.value, str)):
                labeled.add(id(body[0].value))
                uncounted.add(id(body[0].value))
    return labeled, uncounted


def check_comparisons(tree: ast.Module, report) -> set:
    """PS104/PS105 on comparisons and status-keyword arguments.
    Returns the node ids already reported so PS106 doesn't repeat them."""
    reported = set()

    def flag(node: ast.Constant, context: ast.expr):
        value = node.value
        if is_sentinel(value):
            return
        if isinstance(value, int) and not isinstance(value, bool):
            if value in HTTP_STATUS_RANGE and name_mentions_status(context):
                report(node.lineno, "PS105",
                       f"bare HTTP status {value} — use http.HTTPStatus")
            else:
                report(node.lineno, "PS104",
                       f"magic number {value} — name it as an "
                       "UPPER_SNAKE_CASE constant")
        elif isinstance(value, float):
            report(node.lineno, "PS104",
                   f"magic number {value} — name it as an "
                   "UPPER_SNAKE_CASE constant")
        elif isinstance(value, str):
            report(node.lineno, "PS104",
                   f"magic string {short_repr(value)} — name it as an "
                   "UPPER_SNAKE_CASE constant")
        elif isinstance(value, bytes):
            report(node.lineno, "PS104",
                   f"magic bytes {short_repr(value)} — name them as an "
                   "UPPER_SNAKE_CASE constant")
        else:
            return
        reported.add(id(node))

    for node in ast.walk(tree):
        if isinstance(node, ast.Compare):
            if isinstance(node.left, ast.Name) and node.left.id == "__name__":
                continue
            for comparator in node.comparators:
                if isinstance(comparator, ast.Constant):
                    flag(comparator, node.left)
        elif isinstance(node, ast.Call):
            for keyword in node.keywords:
                if (keyword.arg in STATUS_KEYWORDS
                        and isinstance(keyword.value, ast.Constant)
                        and isinstance(keyword.value.value, int)
                        and not isinstance(keyword.value.value, bool)
                        and keyword.value.value in HTTP_STATUS_RANGE):
                    report(keyword.value.lineno, "PS105",
                           f"bare HTTP status {keyword.value.value} passed as "
                           f"'{keyword.arg}' — use http.HTTPStatus")
                    reported.add(id(keyword.value))
    return reported


def check_unlabeled_literals(tree: ast.Module, labeled: set, reported: set,
                             report):
    """PS106: a bare literal inside a function body must get a name first."""
    seen = set()
    for func in ast.walk(tree):
        if not isinstance(func, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        for stmt in func.body:
            for node in ast.walk(stmt):
                if not isinstance(node, ast.Constant):
                    continue
                ident = id(node)
                if (ident in seen or ident in labeled or ident in reported
                        or is_sentinel(node.value)):
                    continue
                seen.add(ident)
                report(node.lineno, "PS106",
                       f"unlabeled literal {short_repr(node.value)} in "
                       "function body — assign it to a named variable or "
                       "constant first")


def check_repeated_literals(tree: ast.Module, uncounted: set, report):
    """PS107: the same literal appearing twice in a file becomes a constant."""
    groups = {}
    for node in ast.walk(tree):
        if (isinstance(node, ast.Constant) and id(node) not in uncounted
                and not is_sentinel(node.value)):
            key = (type(node.value).__name__, repr(node.value))
            groups.setdefault(key, []).append(node.lineno)
    for (_, value_repr), lines in sorted(groups.items(),
                                         key=lambda item: item[1][0]):
        if len(lines) >= 2:
            lines_text = ", ".join(str(line) for line in lines)
            report(lines[0], "PS107",
                   f"literal {value_repr} used {len(lines)}x (lines "
                   f"{lines_text}) — define it once as a constant")


def check_exception_handlers(tree: ast.Module, report):
    """PS108: every handler surfaces the caught error — logs it or re-raises."""
    for node in ast.walk(tree):
        if not isinstance(node, ast.ExceptHandler):
            continue
        meaningful = [stmt for stmt in node.body
                      if not isinstance(stmt, ast.Pass)
                      and not (isinstance(stmt, ast.Expr)
                               and isinstance(stmt.value, ast.Constant))]
        if not meaningful:
            report(node.lineno, "PS108",
                   "exception silently swallowed — log the caught error "
                   "for the user or re-raise")
            continue
        subtree = [n for stmt in node.body for n in ast.walk(stmt)]
        has_raise = any(isinstance(n, ast.Raise) for n in subtree)
        exc_passed_to_call = False
        if node.name is not None:
            for call in subtree:
                if not isinstance(call, ast.Call):
                    continue
                call_args = list(call.args) + [kw.value for kw in call.keywords]
                for arg in call_args:
                    if any(isinstance(n, ast.Name) and n.id == node.name
                           for n in ast.walk(arg)):
                        exc_passed_to_call = True
                        break
                if exc_passed_to_call:
                    break
        if has_raise or exc_passed_to_call:
            continue
        if node.name is None:
            report(node.lineno, "PS108",
                   "caught exception is not shown to the user — bind it "
                   "(except ... as exc) and log it, or re-raise")
        else:
            report(node.lineno, "PS108",
                   f"caught exception '{node.name}' is never used — log it "
                   "for the user or re-raise")


def check_print_calls(tree: ast.Module, report):
    """PS109: output goes through the unified logger, not print()."""
    for node in ast.walk(tree):
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Name)
                and node.func.id == "print"):
            report(node.lineno, "PS109",
                   "print() call — route output through the unified logger "
                   "(logging.getLogger(__name__))")


def check_stacktrace_policy(tree: ast.Module, report):
    """PS110: users see 'message: {exc}' at normal levels; the full stack
    trace appears only when DEBUG is enabled."""
    for node in ast.walk(tree):
        if not (isinstance(node, ast.Call)
                and isinstance(node.func, ast.Attribute)):
            continue
        attr = node.func.attr
        if attr == "exception":
            report(node.lineno, "PS110",
                   "logger.exception() always prints a stack trace — use "
                   "log_error() (or exc_info=logger.isEnabledFor("
                   "logging.DEBUG)) so the trace shows only at DEBUG")
            continue
        if attr in NON_DEBUG_LOGGER_METHODS:
            for keyword in node.keywords:
                if (keyword.arg == "exc_info"
                        and isinstance(keyword.value, ast.Constant)
                        and keyword.value.value is True):
                    report(keyword.value.lineno, "PS110",
                           f"exc_info=True on logger.{attr}() prints the "
                           "stack trace at every level — gate it with "
                           "exc_info=logger.isEnabledFor(logging.DEBUG)")


def check_function_size(tree: ast.Module, report):
    """PS111: keep functions small and single-responsibility (<= 60 lines)."""
    for node in ast.walk(tree):
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        end = getattr(node, "end_lineno", None)
        if not end or not node.body:
            continue
        body = node.body
        first_is_doc = (
            isinstance(body[0], ast.Expr)
            and isinstance(body[0].value, ast.Constant)
            and isinstance(body[0].value.value, str)
        )
        if first_is_doc:
            if len(body) < 2:
                continue
            start = body[1].lineno
        else:
            start = body[0].lineno
        span = end - start + 1
        if span > MAX_FUNC_LINES:
            report(node.lineno, "PS111",
                   f"function '{node.name}' spans {span} lines "
                   f"(max {MAX_FUNC_LINES}) — split into smaller functions")


def check_subprocess_safety(tree: ast.Module, report):
    """PS112: disallow shell=True, os.system, and missing timeout= on sync subprocess calls."""
    imported_sub = set()
    imported_os_system = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom) and node.module == "subprocess":
            for alias in node.names:
                if alias.name in SUBPROCESS_ALL:
                    imported_sub.add(alias.asname or alias.name)
        elif isinstance(node, ast.ImportFrom) and node.module == "os":
            for alias in node.names:
                if alias.name == "system":
                    imported_os_system.add(alias.asname or alias.name)
    for node in ast.walk(tree):
        if not isinstance(node, ast.Call):
            continue
        if (
            (isinstance(node.func, ast.Attribute)
             and isinstance(node.func.value, ast.Name)
             and node.func.value.id == "os"
             and node.func.attr == "system")
            or (isinstance(node.func, ast.Name) and node.func.id in imported_os_system)
        ):
            report(node.lineno, "PS112",
                   "os.system() invokes a shell — use subprocess.run([...], timeout=...)")
            continue
        fn_name = None
        if (isinstance(node.func, ast.Attribute)
                and isinstance(node.func.value, ast.Name)
                and node.func.value.id == "subprocess"
                and node.func.attr in SUBPROCESS_ALL):
            fn_name = node.func.attr
        elif isinstance(node.func, ast.Name) and node.func.id in imported_sub:
            fn_name = node.func.id
        if not fn_name:
            continue
        has_timeout = False
        for kw in node.keywords:
            if (kw.arg == "shell"
                    and isinstance(kw.value, ast.Constant)
                    and kw.value.value is True):
                report(kw.value.lineno, "PS112",
                       f"subprocess.{fn_name}() with shell=True — pass an argv "
                       "list with shell=False")
            if kw.arg == "timeout":
                has_timeout = True
        if fn_name in SUBPROCESS_SYNC and not has_timeout:
            report(node.lineno, "PS112",
                   f"subprocess.{fn_name}() missing explicit timeout= — always "
                   "bound external command execution")


def _has_safe_yaml_loader(node: ast.Call) -> bool:
    for kw in node.keywords:
        if kw.arg == "Loader":
            val = kw.value
            lname = val.id if isinstance(val, ast.Name) else (
                val.attr if isinstance(val, ast.Attribute) else ""
            )
            if lname in SAFE_YAML_LOADERS:
                return True
    return False


def check_unsafe_apis(tree: ast.Module, report):
    """PS113: flag insecure temp/deserialization APIs (mktemp, pickle, yaml.load)."""
    imported_mktemp = set()
    imported_pickle: dict[str, str] = {}
    imported_yaml_load = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom):
            if node.module == "tempfile":
                for alias in node.names:
                    if alias.name == "mktemp":
                        imported_mktemp.add(alias.asname or alias.name)
            elif node.module == "pickle":
                for alias in node.names:
                    if alias.name in {"load", "loads"}:
                        imported_pickle[alias.asname or alias.name] = alias.name
            elif node.module == "yaml":
                for alias in node.names:
                    if alias.name == "load":
                        imported_yaml_load.add(alias.asname or alias.name)
    for node in ast.walk(tree):
        if not isinstance(node, ast.Call):
            continue
        func = node.func
        if isinstance(func, ast.Name):
            if func.id in imported_mktemp:
                report(node.lineno, "PS113",
                       "unsafe tempfile.mktemp() — use mkstemp() or NamedTemporaryFile()")
            elif func.id in imported_pickle:
                orig = imported_pickle[func.id]
                report(node.lineno, "PS113",
                       f"unsafe pickle.{orig}() — use JSON or a safe schema format")
            elif func.id in imported_yaml_load and not _has_safe_yaml_loader(node):
                report(node.lineno, "PS113",
                       "unsafe yaml.load() without SafeLoader — use yaml.safe_load()")
        elif isinstance(func, ast.Attribute) and isinstance(func.value, ast.Name):
            mod, attr = func.value.id, func.attr
            if mod == "tempfile" and attr == "mktemp":
                report(node.lineno, "PS113",
                       "unsafe tempfile.mktemp() — use mkstemp() or NamedTemporaryFile()")
            elif mod == "pickle" and attr in {"load", "loads"}:
                report(node.lineno, "PS113",
                       f"unsafe pickle.{attr}() — use JSON or a safe schema format")
            elif mod == "yaml" and attr == "load":
                if not _has_safe_yaml_loader(node):
                    report(node.lineno, "PS113",
                           "unsafe yaml.load() without SafeLoader — use yaml.safe_load()")


def _decorator_name(node: ast.AST) -> str:
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute):
        return node.attr
    if isinstance(node, ast.Call):
        return _decorator_name(node.func)
    return ""


def _base_name(node: ast.AST) -> str:
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute):
        return node.attr
    if isinstance(node, ast.Subscript):
        return _base_name(node.value)
    return ""


def _effective_body(body: list) -> list:
    if (body
            and isinstance(body[0], ast.Expr)
            and isinstance(body[0].value, ast.Constant)
            and isinstance(body[0].value.value, str)):
        return body[1:]
    return body


def _is_ellipsis_stmt(stmt: ast.AST) -> bool:
    return (isinstance(stmt, ast.Expr)
            and isinstance(stmt.value, ast.Constant)
            and stmt.value.value is Ellipsis)


def _is_not_implemented_raise(stmt: ast.AST) -> bool:
    if not isinstance(stmt, ast.Raise) or stmt.exc is None:
        return False
    exc = stmt.exc
    if isinstance(exc, ast.Name):
        return exc.id == "NotImplementedError"
    if isinstance(exc, ast.Call):
        return _decorator_name(exc.func) == "NotImplementedError"
    return False


def _has_noop_marker(lines: list[str], start_line: int, end_line: int) -> bool:
    lo = max(0, start_line - 1)
    hi = min(len(lines), end_line)
    for line in lines[lo:hi]:
        low = line.lower()
        if any(marker in low for marker in STUB_IGNORE_MARKERS):
            return True
    return False


ASSERTION_CALL_NAMES = {"raises", "fail", "warns", "deprecated_call"}
ASSERTION_CALL_PREFIXES = ("assert", "expect", "check", "verify")


def _is_assertion_call(call: ast.Call) -> bool:
    name = ""
    if isinstance(call.func, ast.Name):
        name = call.func.id
    elif isinstance(call.func, ast.Attribute):
        name = call.func.attr
    low = name.lower()
    return low in ASSERTION_CALL_NAMES or low.startswith(ASSERTION_CALL_PREFIXES)


def _check_test_completeness(tree: ast.Module, lines: list[str], report):
    for node in ast.walk(tree):
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        if not node.name.startswith("test_"):
            continue
        end_ln = getattr(node, "end_lineno", node.lineno) or node.lineno
        if _has_noop_marker(lines, node.lineno, end_ln):
            continue
        stmts = _effective_body(node.body)
        if not stmts or (len(stmts) == 1
                         and (isinstance(stmts[0], ast.Pass)
                              or _is_ellipsis_stmt(stmts[0]))):
            report(node.lineno, "PS114",
                   f"vacuous test '{node.name}' has no assertions — "
                   "write a real behavioral test")
            continue
        has_assertion = False
        for sub in ast.walk(node):
            if isinstance(sub, ast.Assert):
                has_assertion = True
                if isinstance(sub.test, ast.Constant) and sub.test.value is True:
                    report(sub.lineno, "PS114",
                           f"vacuous 'assert True' in '{node.name}' — "
                           "assert observable behavior instead")
            elif isinstance(sub, ast.Call) and _is_assertion_call(sub):
                has_assertion = True
        if not has_assertion:
            report(node.lineno, "PS114",
                   f"vacuous test '{node.name}' has no assertions — "
                   "write a real behavioral test")


def _check_prod_stubs(body: list, lines: list[str], in_protocol: bool, report):
    for node in body:
        if isinstance(node, ast.ClassDef):
            cls_proto = in_protocol or any(
                _base_name(b) == "Protocol" for b in node.bases
            )
            _check_prod_stubs(node.body, lines, cls_proto, report)
            continue
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        if node.name.startswith("test_"):
            continue
        if in_protocol or any(
            _decorator_name(d) in STUB_EXEMPT_DECORATORS
            for d in node.decorator_list
        ):
            continue
        stmts = _effective_body(node.body)
        end_ln = getattr(node, "end_lineno", node.lineno) or node.lineno
        if len(stmts) == 0:
            if not _has_noop_marker(lines, node.lineno, end_ln):
                report(node.lineno, "PS114",
                       f"stub function '{node.name}' (docstring-only) — implement "
                       "permanently or annotate '# noop' for intentional hooks")
        elif len(stmts) == 1:
            only = stmts[0]
            if _is_ellipsis_stmt(only):
                report(node.lineno, "PS114",
                       f"stub function '{node.name}' (...) — implement "
                       "permanently or mark @abstractmethod/@overload")
            elif _is_not_implemented_raise(only):
                report(node.lineno, "PS114",
                       f"stub function '{node.name}' raises NotImplementedError — "
                       "implement permanently or mark @abstractmethod")
            elif (isinstance(only, ast.Pass)
                  and not _has_noop_marker(lines, node.lineno, only.lineno)):
                report(node.lineno, "PS114",
                       f"stub function '{node.name}' (pass) — implement "
                       "permanently or annotate '# noop' for intentional hooks")


def check_completeness_stubs(tree: ast.Module, rel: Path, lines: list[str], report):
    """PS114: reject unimplemented production stubs and vacuous tests."""
    if within_tests(rel):
        _check_test_completeness(tree, lines, report)
    else:
        _check_prod_stubs(tree.body, lines, False, report)


def _has_line_marker(
    lines: list[str], start_line: int, end_line: int, markers: tuple[str, ...]
) -> bool:
    lo = max(0, start_line - 1)
    hi = min(len(lines), end_line)
    for line in lines[lo:hi]:
        low = line.lower()
        if any(marker in low for marker in markers):
            return True
    return False


def _is_none_constant(node: ast.AST) -> bool:
    return isinstance(node, ast.Constant) and node.value is None


def check_unbounded_caches(tree: ast.Module, lines: list[str], report):
    """PS115: flag unbounded functools.cache and lru_cache(maxsize=None)."""
    functools_aliases = {"functools"}
    imported_cache: set[str] = set()
    imported_lru: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                if alias.name == "functools":
                    functools_aliases.add(alias.asname or alias.name)
        elif isinstance(node, ast.ImportFrom) and node.module == "functools":
            for alias in node.names:
                if alias.name == "cache":
                    imported_cache.add(alias.asname or alias.name)
                elif alias.name == "lru_cache":
                    imported_lru.add(alias.asname or alias.name)

    reported_lines: set[int] = set()

    def _is_cache_ref(expr: ast.AST) -> bool:
        if isinstance(expr, ast.Name) and expr.id in imported_cache:
            return True
        return (
            isinstance(expr, ast.Attribute)
            and isinstance(expr.value, ast.Name)
            and expr.value.id in functools_aliases
            and expr.attr == "cache"
        )

    def _is_lru_ref(expr: ast.AST) -> bool:
        if isinstance(expr, ast.Name) and expr.id in imported_lru:
            return True
        return (
            isinstance(expr, ast.Attribute)
            and isinstance(expr.value, ast.Name)
            and expr.value.id in functools_aliases
            and expr.attr == "lru_cache"
        )

    def _inspect_expr(expr: ast.AST, lineno: int, end_line: int) -> None:
        if lineno in reported_lines:
            return
        if _has_line_marker(lines, lineno, end_line, CACHE_IGNORE_MARKERS):
            return
        if _is_cache_ref(expr) or (isinstance(expr, ast.Call) and _is_cache_ref(expr.func)):
            reported_lines.add(lineno)
            report(
                lineno,
                "PS115",
                "unbounded @functools.cache — use @functools.lru_cache("
                "maxsize=MAX_CACHE_ENTRIES) with a finite integer bound",
            )
            return
        if isinstance(expr, ast.Call) and _is_lru_ref(expr.func):
            unbounded = False
            if expr.args and _is_none_constant(expr.args[0]):
                unbounded = True
            for kw in expr.keywords:
                if kw.arg == "maxsize" and _is_none_constant(kw.value):
                    unbounded = True
            if unbounded:
                reported_lines.add(lineno)
                report(
                    lineno,
                    "PS115",
                    "unbounded lru_cache(maxsize=None) — pass a finite integer "
                    "maxsize constant to prevent OOM",
                )

    for node in ast.walk(tree):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            for dec in node.decorator_list:
                _inspect_expr(dec, dec.lineno, node.lineno)
        elif isinstance(node, ast.Call):
            end_ln = getattr(node, "end_lineno", node.lineno) or node.lineno
            _inspect_expr(node, node.lineno, end_ln)


def check_file(path: Path, rel: Path, violations: list):
    def report(lineno: int, code: str, message: str):
        violations.append(f"{rel}:{lineno}: {code} {message}")

    try:
        source = path.read_text(encoding="utf-8")
        tree = ast.parse(source)
    except (SyntaxError, UnicodeDecodeError) as exc:
        report(getattr(exc, "lineno", 1) or 1, "PS100", f"cannot parse: {exc}")
        return
    source_lines = source.splitlines()

    if not within_tests(rel):
        check_single_class(tree, report)
    if rel.name == "__init__.py":
        check_init_empty(tree, report)
    check_test_placement(rel, tree, report)
    check_completeness_stubs(tree, rel, source_lines, report)
    if not within_tests(rel):
        labeled, uncounted = collect_exemptions(tree)
        reported = check_comparisons(tree, report)
        check_unlabeled_literals(tree, labeled, reported, report)
        check_repeated_literals(tree, uncounted, report)
        check_exception_handlers(tree, report)
        check_print_calls(tree, report)
        check_stacktrace_policy(tree, report)
        check_function_size(tree, report)
        check_subprocess_safety(tree, report)
        check_unsafe_apis(tree, report)
        check_unbounded_caches(tree, source_lines, report)


def main() -> int:
    include_research = False
    target_arg = "."
    for arg in sys.argv[1:]:
        if arg == "--include-research":
            include_research = True
        elif arg in {"-h", "--help"}:
            print("Usage: check-python-standards.py [--include-research] [DIR]")
            return 0
        elif arg.startswith("-"):
            print(f"check-python-standards: unknown option: {arg}", file=sys.stderr)
            return 2
        else:
            target_arg = arg

    root = Path(target_arg).resolve()
    if not root.is_dir():
        print(f"check-python-standards: not a directory: {root}", file=sys.stderr)
        return 2

    violations: list = []
    checked = 0
    for path, rel in iter_python_files(root, include_research=include_research):
        checked += 1
        check_file(path, rel, violations)

    for line in violations:
        print(line)
    print(f"check-python-standards: {checked} files checked, "
          f"{len(violations)} violations")
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
