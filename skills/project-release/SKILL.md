---
name: project-release
description: >-
  Pre-push and release readiness verification without ever executing git commits or pushes.
  Triggers: "ready to push", "prepare release", "cut version X.Y.Z", "pre-commit check",
  "verify everything before pushing". Runs full run-gate.sh (hygiene + repo-std + tests +
  build + cleanup), verifies manifest version == build/<name>-<version> == CHANGELOG.md ==
  docs currency, inspects read-only git status, and prints copy-pasteable human-only git
  commands with zero AI attribution.
allowed-tools: Bash, Read, Glob, Grep
---

# Project Release

Verify that a project is 100% ready to commit, tag, or push — while strictly honoring the
**"never run mutating git"** and **"human is the only contributor"** rules.

## Procedure

1. **Run the full quality gate & CI-pipeline parity** (visibly in Herdr/tmux when an attached surface exists):
   ```sh
   .standards/shared/run-gate.sh --live auto
   ```
   Every applicable step — `hygiene` (`check-hygiene.py`), `repo-std`
   (`check-repo-standards.py`), `ci-parity` (`check-ci-parity.py`), `format`, `lint`,
   `type-check`, **full test suite**, `build`, and `cleanup` — must exit `0`.
   Never mark `RELEASE READINESS: READY` if a tool required by `.github/workflows/*.yml`
   (such as `shellcheck`, `pytest`, `bats`, `ruff`, or `eslint`) was skipped locally.
2. **Verify Version & Artifact Parity:**
   - Read the declared version from the project manifest (`pyproject.toml`, `package.json`,
     `Cargo.toml`, `internal/version/version.go`, `CMakeLists.txt`).
   - If `build/` contains packaged/compiled outputs, confirm every artifact carries that
     exact version (`build/<name>-<version>...`) and no stale unversioned binaries remain.
3. **Verify Documentation & Changelog Currency:**
   - Check `CHANGELOG.md` has accurate entries under `## [Unreleased]` (or the target
     release heading `## [X.Y.Z] - YYYY-MM-DD`).
   - Confirm `docs/user-guide.md`, `docs/developer-guide.md`, and `README.md` match the
     shipped behavior.
4. **Read-Only Working Tree Check (NO mutating git commands!):**
   - Run `git status --short` (read-only) to confirm no AI tooling files (`.standards/`,
     `.claude/`, `.agents/`, `AGENTS.md`), `.env`, caches, or scratch logs are untracked or staged.
   - Check `git log -n 5 --format='%H %an <%ae> %s %b'` (read-only) to verify no unpushed
     AI attribution trailers exist; if any are found on unpushed commits, flag them so the
     user can strip them.
5. **Emit Copy-Pasteable Human Git Commands:**
   - Provide clean `git add` / `git commit -m "..."` / `git tag` / `git push` commands
     for the user to run themselves — **never** include `Co-Authored-By:` or
     `Generated with ...` lines.

## Output contract (mandatory final block)

```
RELEASE READINESS: READY | BLOCKED (<reason>)
GATE & HYGIENE: <run-gate.sh verdict + live view tab/pane>
VERSION & ARTIFACT PARITY: manifest=<ver> · build/=<matching|na> · changelog=<ok|missing>
DOCS CURRENCY: user-guide=<ok|stale> · developer-guide=<ok|stale> · readme=<ok|stale>
WORKING TREE: <clean / N modified / stray files flagged>
COPY-PASTE GIT COMMANDS (human-authored, zero AI attribution):
  git add ...
  git commit -m "<concise imperative summary>"
  git push
```
