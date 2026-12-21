---
name: project-setup
description: >-
  Initialize a brand-new project from scratch, language-agnostic. Triggers: "start/scaffold
  a new project", "set up a new repo", "bootstrap a codebase", "create the project
  structure", "set up tooling for a new project". Asks which language(s) to use, then
  creates the standard layout (src, tests, docs, build, research), a short README+quickstart,
  .gitignore, license, and linter/formatter/type-checker/test config, and gives install
  instructions for the lint/test tools. NOT for adding features to an existing project
  (use project-update) or routine lint/test runs (use project-maintain).
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Setup

Initialize a new project in a standardized, language-agnostic way. Scaffold the layout,
configure tooling, and make sure the linter and test libraries are actually installed so
the project is validatable from the very first commit.

## Before you start

1. Read `.standards/shared/standards-digest.md` — the condensed rules (layout, code style,
   hygiene, validation). Consult the full `.standards/shared/project-standards.md` only if
   you need detail on a specific rule.
2. Run `.standards/shared/detect-stack.sh` in the target directory. For a fresh project this
   usually reports `STACK=none`; that's expected — you're about to create the stack.
3. Read `references/layouts.md` (this skill) for the chosen language's concrete layout,
   `.gitignore`, and tooling config once the language is known.

## Phase 1 — Choose the language(s)

**Always ask the user which language to use** — do not assume. Present the supported
options and explicitly offer a combination when it fits the goal better:

> "What language should this project use? Options: Python, JavaScript/TypeScript, Go,
> Rust, or another. If the project naturally spans more than one (e.g. a Go backend with
> a TypeScript frontend, or a Python service with a TS dashboard), say so and I'll set up
> each part with its own tooling."

Also confirm: project **name**, whether it's an **application or a library**, and the
**license** (MIT/Apache-2.0/proprietary/none). Batch these into one question set.

## Phase 2 — Propose the layout and tooling (get approval before writing)

Show the user a tree of exactly what you'll create, drawn from `references/layouts.md`
for the chosen stack(s), following the standard layout:

```
src/   tests/   docs/{user-guide.md, developer-guide.md}   build/ (compiled langs)
README.md   LICENSE   .gitignore   <stack config>
```

State which **linter, formatter, type-checker, and test runner** you'll configure (per
`stack-detection.md`), and the config files you'll add. Get a thumbs-up before writing.

## Phase 3 — Create the scaffold

Prefer the deterministic scaffolder once the user approves the proposed layout, then
customize descriptions/domain details as needed:

```sh
python3 .standards/shared/scaffold-project.py \
  --stack <python-uv|typescript|go|rust|shell|cpp-cmake> \
  --name <project-name> --type <app|lib> --license <MIT|Apache-2.0|none>
```

For custom or polyglot layouts, run `scaffold-project.py` per subtree or create files
matching `references/layouts.md`:

- **Directory layout**: `src/`, `tests/` (mirroring `src/`), `docs/user-guide.md`,
  `docs/developer-guide.md`, and `build/` for compiled languages (`research/` is created
  on first use, not scaffolded empty). For polyglot projects,
  give each language its own subtree per the layouts reference.
- **README.md**: a one-paragraph description, then a **quickstart** — dependencies to
  install (with commands), how to run, and (compiled languages) how to build and that the
  artifact lands in `build/` (versioned filename). Keep deeper docs in `docs/`, not the
  README.
- **docs/**: stub `user-guide.md` (how to use it) and `developer-guide.md`
  (architecture, how to develop/contribute) with section headings.
- **CHANGELOG.md**: at the project root next to the README, linked from it, seeded with
  an `[Unreleased]` section (skeleton in `references/layouts.md`).
- **.gitignore**: stack-appropriate; must ignore generated artifacts (`__pycache__/`,
  `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `node_modules/`,
  `target/`, coverage files, etc.) — track `build/` outputs only if the user wants
  artifacts committed (default: ignore `build/`). **Every `.gitignore` also ignores the
  AI-tooling & local secrets block** (`.standards/`, `.claude/`, `CLAUDE.md`,
  `CLAUDE.local.md`, `.agent/`, `.agents/`, `AGENTS.md`, `AGENTS.local.md`, `GEMINI.md`,
  `.herdr/`, `.cursor/`, `.aider*`, `.env`, `.env.*`, `!.env.example`) so no assistant
  files or local secrets are ever pushed — see *Keep the project free of AI tooling* below
  and `references/layouts.md`.
- **LICENSE**: the chosen license, or skip if none.
- **Tooling config**: linter/formatter/type-checker/test-runner config for the stack
  (e.g. `pyproject.toml` `[tool.ruff]`/`[tool.mypy]`, `eslint`/`prettier`/`tsconfig`,
  `.golangci.yml`, `Cargo.toml` dev-deps). Use the templates in `references/layouts.md`.
- **A placeholder test** in `tests/` so the test runner has something green to run.
- Apply the **code style** standards (modular decoupled functions; descriptive 2–3 word
  names; language-correct casing) to any starter code you write.

## Phase 4 — Install the linter and test libraries (ask the user)

The project is only validatable if the tools are installed. After scaffolding, give the
user **copy-paste install instructions** for the chosen stack and ask them to run them
(or confirm they're already installed). Examples:

- **Python (uv)**: `uv add --dev ruff mypy pytest`
- **Python (pip)**: `pip install ruff mypy pytest`
- **JS/TS**: `<pm> add -D eslint prettier typescript vitest` (pick the detected pm)
- **Go**: `go install github.com/golangci/golangci-lint/cmd/golangci-lint@latest` (built-in `go test`/`go vet` need nothing)
- **Rust**: `rustup component add clippy rustfmt` (test runner is built in)

If the user runs a different toolchain, adapt — but make sure a linter, a type-checker
(where the language has one), and a test runner are present before declaring setup done.

## Phase 5 — Verify the empty scaffold is green

**Invoke the `project-maintain` skill** to run the full gate against the fresh scaffold.
Do not hand-roll the commands — maintain owns the validation sequence and the cleanup
step. A clean scaffold with a placeholder test should report **PASS** (steps with no
installed tool report `unavailable`, which is a warning, not a failure).

**Never run git.** Do not `git init`, commit, or run any git command. All version
control is managed by the user. You may create a `.gitignore` file (it's just a file),
but never invoke git unless the user explicitly asks.

**Keep the project free of AI tooling.** The scaffolded project must never carry assistant
files or attribution into its git history:
- **No AI as a contributor — ever.** Do not add `Co-Authored-By:` or "Generated with …"
  assistant credit lines for any LLM or assistant in any repo. The person committing is
  the sole author. This is a standing rule enforced by `install.sh` (`.standards/settings.json`
  + `guard-command.py`) and `check-hygiene.py`; see *Git attribution* in
  `.standards/shared/project-standards.md`.
- **No AI tooling files pushed.** The `.gitignore` ignores `.standards/`, `.claude/`,
  `CLAUDE*.md`, `.agent/`, `.agents/`, `AGENTS*.md`, `GEMINI.md`, `.herdr/`, `.cursor/`,
  and `.aider*`, so local tooling stays out of the remote. (This project is the *product*;
  the suite's own files are tooling.)

## Handoff

When the scaffold is green, tell the user: **"Next, run the `project-plan` skill to design
what to build step by step."** Then features get implemented with `project-update` or
`project-build`, each validated by `project-maintain`.

## Output contract (mandatory final block)

```
STATUS: SCAFFOLDED | BLOCKED
STACK & LAYOUT: <stack(s) + root directories created>
FILES CREATED: <count + key config/entrypoint files>
GATE & HYGIENE: <run-gate.sh verdict>
INSTALL COMMANDS FOR USER: <toolchain install command, or "already installed">
NEXT STEP: Run project-plan to write PLAN.md.
```
