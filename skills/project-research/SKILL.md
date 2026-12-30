---
name: project-research
description: >-
  Structured spike, benchmark, prototype, or reverse-engineering investigation stored
  under research/<topic-slug>/. Triggers: "spike", "research", "benchmark A vs B",
  "investigate how X works", "prototype / PoC", "compare libraries", "reverse-engineer".
  Keeps exploratory code strictly out of src/, runs benchmarks reproducibly (visibly via
  live-runner.sh when helpful), and writes mandatory Question/Method/Results/Recommendation
  findings.md verified by check-repo-standards.py.
allowed-tools: Bash, Read, Write, Edit, Glob, Grep
---

# Project Research

Run a bounded technical investigation, benchmark, library comparison, or reverse-engineering
spike while keeping production `src/` clean and making every finding reproducible.

## Rules

1. **Isolation is mandatory:** Never write exploratory code inside `src/` or import from
   `research/` into `src/` (enforced by `check-repo-standards.py` `RS103`).
2. **One folder per investigation:**
   ```
   research/<topic-slug>/
   ├── findings.md      # mandatory structured report
   └── artifacts/       # scripts, sample inputs, traces, raw benchmark logs
   ```
3. **Evidence over opinions (scientific honesty):** Capture concrete numbers, timings,
   versions, or exact protocol/binary observations in `artifacts/` and summarize them in
   `findings.md`. In security or vulnerability research, creative assumption-breaking and
   adversarial PoCs against the local target are encouraged — always separate **observed**
   results from **theoretical** hypotheses and never fabricate evidence.

## Procedure

1. Define the concrete **Question** being answered and pick a clean kebab-case
   `<topic-slug>` (e.g. `research/async-queue-benchmark/`).
2. Place throwaway scripts, sample data, and PoCs inside
   `research/<topic-slug>/artifacts/`.
3. Execute benchmarks or live probes reproducibly — use
   `.standards/shared/live-runner.sh run --name spike -- <cmd>` when watching live output or
   progress in Herdr/tmux helps the user validate the experiment.
4. Write `research/<topic-slug>/findings.md` with **all four required headings**:
   - `## Question` — what we needed to learn and why it matters.
   - `## Method` — exact environment, tool versions, inputs, and commands run.
   - `## Results` — measured data, comparison table, or verified observations (referencing
     files in `artifacts/`).
   - `## Recommendation` — clear decision for the project, trade-offs, and how to promote
     it into `src/` (via `project-plan` / `project-update` with full tests).
5. Verify structure with `python3 .standards/shared/check-repo-standards.py .` and
   `python3 .standards/shared/check-hygiene.py .` (ensuring no secrets or personal paths
   leaked into `artifacts/`). Never run mutating git commands.

## Output contract (mandatory final block)

Keep the final reply concise (do not paste the entire `findings.md` back into chat):

```
STATUS: COMPLETE | INCONCLUSIVE
SPIKE PATH: research/<topic-slug>/findings.md
QUESTION: <one-line question investigated>
KEY RESULTS: <measured numbers or decisive observations>
RECOMMENDATION: <chosen option and why>
HYGIENE & REPO CHECK: <check-hygiene.py + check-repo-standards.py verdict>
NEXT STEP: <e.g. promote via project-update / tick spike task in PLAN.md>
```
