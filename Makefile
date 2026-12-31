# Quality gate for the skill-suite repo itself (picked up by detect-stack.sh
# as the generic-make stack, so project-maintain / run-gate.sh can validate this repo too).

SHELL := bash

.PHONY: test lint

test:
	bash tests/test-detect-stack.sh
	bash tests/test-install.sh
	bash tests/test-python-standards.sh
	bash tests/test-hygiene.sh
	bash tests/test-live-and-gate.sh
	bash tests/test-guard-and-scaffold.sh
	bash tests/test-audit-regressions.sh

lint:
	bash -n install.sh shared/*.sh tests/*.sh
	python3 shared/check-hygiene.py .
	python3 shared/check-repo-standards.py .
	@command -v shellcheck >/dev/null 2>&1 \
	  && shellcheck install.sh shared/*.sh tests/*.sh \
	  || echo "shellcheck not installed — skipping (install it for shell linting)"
