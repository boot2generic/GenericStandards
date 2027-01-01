---
name: project-audit
description: >-
  Standalone read-only adversarial security, architecture, and PII audit for any project.
  Triggers: "security audit", "audit before push", "check for PII and secrets", "review
  for bugs and architecture flaws", "what is security theater vs real security", "red-team
  this repo". Runs deterministic hygiene/standards/vulnerability checks plus a 6-vector
  adversarial code sweep with exact file:line citations and a READY/BLOCKED push verdict.
allowed-tools: Bash, Read, Glob, Grep
---

# Project Audit

Perform a rigorous, read-only security, architecture, and hygiene audit of **this
project's own codebase** before a push, release, or milestone review. Do not modify files
unless the user later asks to remediate specific findings.

## Before you start

1. Read `.standards/shared/standards-digest.md` and `.standards/shared/project-context.md`.
2. Run `.standards/shared/detect-stack.sh` to see every detected stack and subtree.

## Phase 1 — Automated Mechanical Scans (run first)

Execute all applicable deterministic checks and record exact counts:

1. `python3 .standards/shared/check-hygiene.py .` (secrets `HG101`, personal `/home/<user>/`
   paths `HG102`, AI attribution leaks `HG103`, unignored `.env` `HG104`).
2. `python3 .standards/shared/check-repo-standards.py .` (`RS101`–`RS104`).
3. For Python repos: `python3 .standards/shared/check-python-standards.py .` (including
   `PS112` subprocess safety, `PS113` unsafe deserialization/temp APIs, and `PS115`
   unbounded in-memory caches).
4. Dependency vulnerability audit per stack (`pip-audit`, `<pm> audit`, `govulncheck`,
   `cargo audit` — report `unavailable` if not installed).

## Phase 2 — 6-Vector Adversarial & Architecture Sweep

Inspect the actual code (not just docs) across every applicable vector:

1. **Privilege & Trust Boundaries:** sudoers/polkit/SUID helpers, privilege escalation,
   unsanitized arguments crossed from untrusted user space to privileged helpers, TOCTOU
   file races (`/tmp`, symlinks, `mktemp`).
2. **Input, Injection & Subprocess Surfaces:** SQL/shell/command/template injection,
   `eval`, `shell=True`, path traversal, unvalidated external input.
3. **Crypto, Auth, Secrets & PII:** hardcoded credentials, tokens, private keys, weak
   KDF/hashing, missing signature verification, host/LAN/personal-path PII leaks.
4. **Concurrency, State & Failure Modes:** silent error swallowing, partial-write
   corruption, unbounded loops/caches (`PS115`)/memory/disk growth, uncapped worker pools
   (`Pool()`, `make -j`), detached orphan jobs (`nohup`/`disown`), and missing timeouts
   (verify heavy scripts/probes use `safe-run.sh`).
5. **Architecture & Maintainability Flaws:** tight coupling, broken invariants, config
   drift, dead/unwired controls.
6. **Real Security Control vs. Security Theater:** Explicitly distinguish controls that
   hold even when an attacker has full source code ("security by design") from checks an
   attacker can trivially bypass ("security by obscurity / theater").

## Evidence & Non-Fluff Rules

- Every finding **must** cite exact `file:line`, a concrete abuse/failure scenario,
  impact, classification (`Security` | `Theater` | `Architecture` | `Bug` | `Hygiene/PII`),
  severity (`CRITICAL` | `HIGH` | `MEDIUM` | `LOW`), and a non-breaking remediation.
- **Creative adversarial analysis with strict honesty:** Think creatively like an attacker
  to subvert naive assumptions and uncover real bypasses, while never padding the report
  with fabricated PoCs or speculative findings you cannot tie to actual code.
- Never run mutating git commands and never attack external/third-party hosts.

## Output contract (mandatory final block)

Always end your response with this exact structured summary:

```
PUSH READINESS: READY | BLOCKED (<N> critical/high blockers)
AUTOMATED SCANS: hygiene=<pass/fail> · repo-std=<pass/fail> · python-std=<pass/fail/na> · dep-audit=<summary>
REAL CONTROLS: <bullet list of verified security-by-design controls>
SECURITY THEATER / WEAK CHECKS: <bypassable or obscurity-only checks, or "none">
FINDINGS:
  - [<CRITICAL|HIGH|MEDIUM|LOW>] [<Category>] <title> (<file:line>)
      SCENARIO: <concrete trigger/exploit or failure path>
      FIX: <remediation preserving intended functionality>
NEXT STEP: <remediate blockers via project-update/project-debug, or proceed to project-release>
```
