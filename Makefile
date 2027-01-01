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
	bash tests/test-ci-parity.sh
	bash tests/test-telemetry-only.sh
	bash tests/test-resource-safety.sh

lint:
	bash -n install.sh shared/*.sh tests/*.sh
	python3 shared/check-hygiene.py .
	python3 shared/check-repo-standards.py .
	python3 shared/check-ci-parity.py .
	@SC="$$(command -v shellcheck 2>/dev/null || ([ -x "$$HOME/.nix-profile/bin/shellcheck" ] && echo "$$HOME/.nix-profile/bin/shellcheck") || find /nix/store -maxdepth 3 -path '*-shellcheck-*/bin/shellcheck' 2>/dev/null | head -n 1)"; \
	  if [ -z "$$SC" ]; then \
	    echo "ERROR: shellcheck is required for make lint (install via apt or nix profile install nixpkgs#shellcheck)" >&2; \
	    exit 1; \
	  fi; \
	  "$$SC" -S warning install.sh shared/*.sh tests/test-audit-regressions.sh tests/test-ci-parity.sh tests/test-telemetry-only.sh tests/test-resource-safety.sh && \
	  "$$SC" -S error tests/*.sh
