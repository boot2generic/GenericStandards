# Safe Change Checklist

Keep these in mind for every `project-update`. They keep changes small, reviewable, and
non-destructive.

## Before writing code
- [ ] The change has a clear **acceptance criterion** (test or observable behavior).
- [ ] You found the **analogous existing pattern** and will mirror it — not invent a new one.
- [ ] You know which files and **public interfaces** the change touches.
- [ ] The change is **one coherent thing**; if it's several, split it.

## While writing code
- [ ] Functions are **small and decoupled**, one responsibility each.
- [ ] Names are **descriptive, 2–3 words**, with **language-correct casing**.
- [ ] Following the **project's existing conventions** over personal preference.
- [ ] **Boil the lake, flag the ocean** — 100% of the requested task is complete (permanent solution, zero `TODO`/`FIXME`/`HACK` `RS105`, zero stubs `PS114`), while unrelated platform rewrites are flagged separately rather than bundled.
- [ ] **No-cheat & intent integrity** — no hardcoded test outputs, no silently downgraded requirements, no blanket linter/type suppressions (`RS106`), no weakened gate configs, and no collateral breakage outside scope.
- [ ] **All impacted callers and edge/error cases** verified via search (`Grep`) and handled.
- [ ] **No unrelated edits** or drive-by refactors bundled into the change.
- [ ] Existing **public interfaces preserved** (or the break is explicit and called out).

## Tests
- [ ] New behavior (happy path + edge/error paths) is **covered by real behavioral tests** asserting the acceptance criterion (no vacuous `assert True` / `pass` tests, `PS114`).
- [ ] Existing tests are **untouched** — edited only for an intentional behavior change
      the user explicitly approved (see the Testing & regression policy).
- [ ] `tests/` structure **mirrors** `src/`.

## Validation & cleanup
- [ ] Validated by **invoking project-maintain** (not hand-rolled commands).
- [ ] Gate reports **PASS** — looped until green.
- [ ] No generated artifacts left behind; built artifacts are in **`build/`** with the
      **version in the filename** (`<name>-<version>`).

## Docs
- [ ] User-facing behavior changes reflected in **`docs/user-guide.md`**; structural or
      internal changes in **`docs/developer-guide.md`**.
- [ ] **`CHANGELOG.md`** entry added for any user-visible change.
- [ ] New/changed public functions have **Google-style docstrings**; comments explain
      *why*; no commented-out code or untracked TODOs left behind.

## Wrap-up
- [ ] `PLAN.md` task checked off and progress log updated (if a plan exists).
- [ ] Changes summarized for the user.
- [ ] **No git commands run** — version control left to the user.
