# Maintenance Health Checks

Commands for the **maintenance-health check** — surfacing what's needed to keep the app
alive and secure over time. These are *reporting* commands; applying any update is a code
change that goes through `project-update`/`project-build` and must re-pass the full gate.

Many of these tools are optional add-ons. If a tool isn't installed, report that step as
`unavailable` (skip-and-warn) — don't guess. Use the stack(s) from `project-context.md`.

## Dependency updates (what's outdated)

| Stack | Outdated check |
|---|---|
| python-uv | `uv pip list --outdated` |
| python-poetry | `poetry show --outdated` |
| python-pip | `pip list --outdated` |
| javascript | `<pm> outdated` (npm/pnpm/yarn/bun) |
| go | `go list -u -m all` |
| rust | `cargo outdated` (needs `cargo-outdated`) |

## Security advisories / vulnerable dependencies

| Stack | Vulnerability audit |
|---|---|
| python | `pip-audit` (needs `pip-audit`) |
| javascript | `<pm> audit` |
| go | `govulncheck ./...` (needs `golang.org/x/vuln`) |
| rust | `cargo audit` (needs `cargo-audit`) |

## Runtime / toolchain updates
- Compare the project's declared language/runtime version (`requires-python`, `engines`,
  `go` directive in `go.mod`, `edition`/`rust-version`) against current stable releases.
- Note end-of-life runtimes and pinned toolchains that are now behind.

## Coding-practice / deprecation updates
- Run the linter/type-checker in their most informative mode and collect **deprecation
  warnings** and rules that newer tool versions would flag.
- Note deprecated APIs/patterns the codebase still uses, and lint/formatter config that
  lags current recommended defaults.

## Reporting
Summarize findings by urgency. Security advisories and EOL runtimes are **high**; routine
minor dependency bumps are **low**. For each, name the package/area, current vs. available,
and the recommended action. Do **not** apply updates here — recommend, and let the user run
them through `project-update`/`project-build` so the gate proves nothing broke.
