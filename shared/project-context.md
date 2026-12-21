# Project Context

A living digest of what the build team has learned about *this* project, so agents read
it instead of re-exploring the codebase every chunk. **Maintained by `project-build`**
(and updatable by `project-update`): keep it short, factual, and current. Replace the
placeholders below as the project takes shape.

## Stack & commands
<!-- Filled from detect-stack.sh once at build start; re-run only if manifests change. -->
- Stack(s): _<e.g. python-uv>_
- Install: _<cmd>_   Lint: _<cmd>_   Type-check: _<cmd>_   Format: _<cmd>_   Test: _<cmd>_   Build: _<cmd>_

## Conventions in use
<!-- The project's actual patterns the coder must mirror. -->
- _<e.g. handlers live in src/api/, one file per resource; tests mirror in tests/api/>_

## Key locations
<!-- Where important things are, so agents don't re-grep for them. -->
- _<e.g. entrypoint: src/main.py; config: src/config.py; shared utils: src/lib/>_

## Notes
<!-- Decisions, gotchas, or constraints discovered during the build. -->
- _<e.g. uses async throughout; external API X is rate-limited>_
