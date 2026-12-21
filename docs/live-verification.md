# Live Visible Verification

This guide explains how to run tests, scripts, TUIs, servers, and validation gates in a visible PTY using `shared/live-runner.sh` without stealing keyboard focus.

Parent: [README.md](../README.md)

## Supported Surfaces

`shared/live-runner.sh detect` selects the best available display surface in priority order (unless overridden with `--surface` or `LIVE_RUNNER_SURFACE`).

| Priority | Surface | Detection Method | Behavior |
|---|---|---|---|
| 1 | `herdr-app` | `herdr-app status` succeeds | Opens a local Herdr GUI tab or side split pane. |
| 2 | `tmux` | `$TMUX` set, attached client, or `--tmux-socket` active | Reuses a background `live:<slug>` window or opens a split pane without focusing it. |
| 3 | `hc` | `hc ls` succeeds | Runs inside a Herdr core terminal session. |
| 4 | `headless` | No attached display found | Runs inline and returns captured output and exit code directly. |

## Subcommands

| Subcommand | Syntax | Purpose |
|---|---|---|
| `detect` | `live-runner.sh detect [--surface MODE] [--tmux-socket NAME]` | Print `SURFACE=<mode>` and session details. |
| `run` | `live-runner.sh run [options] -- <cmd...>` | Run a finite command in a visible PTY, capture output, and exit with its exact code. |
| `start` | `live-runner.sh start [options] [--wait-pattern RE] [--wait-timeout SEC] -- <cmd...>` | Start an interactive TUI or long-running server in a named PTY session. |
| `keys` | `live-runner.sh keys [--name SLUG] [--tmux-socket NAME] <key...>` | Send keystrokes to a running `start` session. |
| `wait-for` | `live-runner.sh wait-for [--name SLUG] [--timeout SEC] [--tmux-socket NAME] <REGEX>` | Poll the rendered screen buffer until it matches extended regex `REGEX`. |
| `snapshot` | `live-runner.sh snapshot [--name SLUG] [--lines N] [--tmux-socket NAME]` | Capture the current visible terminal buffer text. |
| `stop` | `live-runner.sh stop [--name SLUG] [--keep] [--tmux-socket NAME]` | Stop the running process inside the named session. |
| `close` | `live-runner.sh close [--name SLUG] [--tmux-socket NAME]` | Close the reusable `live:<slug>` tab or pane. |

## Common Options (`run` and `start`)

| Option | Default | Description |
|---|---|---|
| `--name SLUG` | `verify` | Short identifier for the reusable tab or pane (`live:<slug>`). |
| `--mode tab\|pane` | `tab` | Open a reusable background tab (`tab`) or temporary side split (`pane`). |
| `--surface MODE` | `auto` | Force `auto`, `herdr-app`, `tmux`, `hc`, or `headless`. |
| `--cwd DIR` | `$PWD` | Set the working directory for the executed command. |
| `--hold SEC` | `2` | Hold a temporary split pane open for `SEC` seconds on pass. |
| `--hold-on-fail SEC` | `10` | Hold a temporary split pane open for `SEC` seconds on failure. |
| `--keep` | off | Keep the split pane or window open after command exit or `stop`. |
| `--focus` | off | Transfer keyboard focus to the new tab or pane (default stays unfocused). |
| `--wait-pattern RE` | none | (`start`) Wait until the terminal screen matches extended regex `RE`. |
| `--wait-timeout SEC` | `10` | (`start`) Maximum seconds to wait for `--wait-pattern`. |
| `--tmux-socket NAME` | default | Target an isolated tmux server (`tmux -L NAME`) for testing. |

## Workflows

### One-Shot Command or Validation Gate

1. Check the detected terminal surface:
   ```sh
   .standards/shared/live-runner.sh detect
   ```
2. Run a test command in a reusable background tab (or `--mode pane` for a side split):
   ```sh
   .standards/shared/live-runner.sh run --name verify --mode tab -- pytest -v
   ```
3. Run the full quality gate live:
   ```sh
   .standards/shared/run-gate.sh --live tab .
   ```
4. Close the reusable tab when verification finishes:
   ```sh
   .standards/shared/live-runner.sh close --name gate
   ```

### Interactive TUI or Server Walkthrough

1. Launch the interactive process and wait for its ready prompt:
   ```sh
   .standards/shared/live-runner.sh start --name app --wait-pattern "Ready" -- ./run-tui
   ```
2. Send input keys and wait for the expected screen transition:
   ```sh
   .standards/shared/live-runner.sh keys --name app Down Enter
   .standards/shared/live-runner.sh wait-for --name app --timeout 10 "Saved"
   ```
3. Capture the rendered screen output for verification:
   ```sh
   .standards/shared/live-runner.sh snapshot --name app --lines 40
   ```
4. Stop the process and close the session:
   ```sh
   .standards/shared/live-runner.sh stop --name app
   .standards/shared/live-runner.sh close --name app
   ```
