<p align="center"><img src="docs/icon.svg" width="88" height="88" alt="bharness icon"></p>

<p align="center"><img src="docs/banner.svg" alt="bharness" width="100%"></p>

<p align="center"><img src="docs/badge-blood.svg" alt="Blood 0.0.28"> <img src="docs/badge-version.svg" alt="version 0.1.0"> <img src="docs/badge-license.svg" alt="MIT"> <img src="docs/badge-deps.svg" alt="pkg/toml"> <img src="docs/badge-tests.svg" alt="tests green"></p>

# bharness

**TOML scenario test runner for [tadd](https://github.com/kostyk348/tadd) terminal sessions, written in Blood.**

`bharness` runs a list of shell commands inside a real terminal pane, reads the result from tadd's OSC 133 command-block journal (exit code, output, duration) and checks each step against expectations. One binary (Blood 0.0.28), one dependency (`pkg/toml`), zero Python.

## Demo

<p align="center"><img src="docs/demo.svg" alt="bharness terminal demo" width="100%"></p>

<p align="center"><img src="docs/flow.svg" alt="bharness pipeline" width="100%"></p>

## Scenario format

```toml
name = "basic"
session = "bharness-smoke"   # tadd session name (recreated per run)
cols = 100
rows = 30
timeout_ms = 15000

[[step]]
name = "echo prints"
cmd = "echo bharness-hello"
exit = 0                      # expected exit code (optional)
contains = "bharness-hello"   # string or array: must appear in the block output
not_contains = ["boom"]       # string or array: must not appear
timeout_ms = 5000             # per-step budget (optional)
```

## Build and run

```sh
blood check .
blood test
blood build bharness.main -o target/bharness

bharness run examples/basic.toml [--sock PATH] [--tadd-bash PATH] [--json] [--keep]
bharness check examples/basic.toml
bharness help | --version
```

Needs a running tadd daemon (`--sock`, default `$TADD_SOCK` or the standard tadd paths) and the shell integration file (`--tadd-bash`, default `$TADD_BASH` or `~/.local/opt/tadd/tadd.bash`). `bharness` writes a temporary rcfile (`source <tadd.bash>`), creates a fresh session with `argv = [/bin/bash --noprofile --rcfile <rc> -i]`, waits for the OSC 133 prompt block, runs every step, then kills the session (unless `--keep`).

### Real output

```sh
$ bharness check examples/basic.toml
ok: scenario 'basic', 4 steps, session 'bharness-smoke' (100x30), timeout 15000 ms
  0. echo prints: echo bharness-hello
  1. false exits 1: false
  2. exit code 7 is preserved: sh -c 'exit 7'
  3. working directory and env: pwd; echo step-$((6*7))

$ bharness run examples/basic.toml
bharness: basic
ok   echo prints (2 ms)
ok   false exits 1 (1 ms)
ok   exit code 7 is preserved (1 ms)
ok   working directory and env (2 ms)
4/4 steps passed

$ bharness run examples/failing.toml; echo "exit=$?"
bharness: failing
FAIL wrong exit code (exit 0, 1 ms)
       exit code 0, expected 1
FAIL missing text (exit 0, 2 ms)
       output does not contain "expected-text"
0/2 steps passed
exit=1

$ bharness run examples/basic.toml --json
{"scenario":"basic","passed":4,"total":4,"steps":[{"name":"echo prints","ok":true,"exit_code":0,"duration_ms":2,"failures":[]}, ...]}
```

## How it works

```
bharness (one binary)
  ├─ scenario.blood  pkg/toml → Scenario/Step; check_step (exit, contains, not_contains);
  │                  render_report (text) + render_json
  ├─ tadd.blood      Unix-socket JSON-RPC (typed params/payloads): session.new/kill, blocks.list,
  │                  block.get, input; wait_prompt, run_step (prompt block → send → wait close)
  └─ main.blood      run | check | help; text or JSON report; exit 0 / 1 / 2
```

A step is checked against the **command block** of the command that was typed: the block is identified before sending (the waiting prompt block: `running == true`, empty `cmd`), then `block.get` is polled until the block closes. Output is the captured block output (not the raw screen), the exit code comes from OSC 133;D, and `duration_ms` is measured by the daemon from the command start.

## Limits and boundaries

- Requires a shell with OSC 133 integration (tadd's `shell/tadd.bash`); without it the run fails with an explanation (`no OSC 133 prompt`).
- One pane per session (pane 0); scenarios are sequential (no parallel steps inside a scenario).
- No regex matching: `contains` / `not_contains` are plain substrings (UTF-8, case-sensitive).
- `--sock` must point at a tadd daemon; `bharness` does not start one (the smoke test starts a private daemon).
- The session named in the scenario is **killed and recreated** on every run — don't name a session you want to keep.
- 7 unit tests (`blood test`) + `scripts/smoke.sh` (private daemon: 4 steps pass, 2 steps fail as expected, JSON report, error messages).

## Provenance

Built for the tadd terminal daemon (`kostyk348/tadd`) and the Blood toolbox of this workspace: a scenario runner that tests terminal workflows through the same OSC 133 journal an agent uses, instead of driving a PTY from a Python test harness.

## License

MIT — see [LICENSE](LICENSE).
