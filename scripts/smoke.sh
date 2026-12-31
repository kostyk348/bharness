#!/bin/sh
# smoke.sh — end-to-end check of bharness against a private tadd daemon.
#   BIN=./target/bharness TADD_BIN=tadd TADD_DIR=~/.local/opt/tadd scripts/smoke.sh
set -eu

BIN="${BIN:-./target/bharness}"
TADD_BIN="${TADD_BIN:-$(command -v tadd || true)}"
TADD_DIR="${TADD_DIR:-$HOME/.local/opt/tadd}"
SHELL_BIN="${SHELL_BIN:-/bin/bash}"

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }

[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build bharness.main -o target/bharness)"
[ -n "$TADD_BIN" ] && [ -x "$TADD_BIN" ] || fail "no tadd binary (set TADD_BIN)"
[ -f "$TADD_DIR/tadd.bash" ] || fail "no shell integration at $TADD_DIR/tadd.bash (set TADD_DIR)"

TMP="${TMPDIR:-/tmp}/bharness-smoke.$$"
mkdir -p "$TMP"
SOCK="$TMP/tadd.sock"
DAEMON_PID=""
cleanup() {
  if [ -n "$DAEMON_PID" ] && kill -0 "$DAEMON_PID" 2>/dev/null; then
    kill "$DAEMON_PID" 2>/dev/null || true
    wait "$DAEMON_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "[1] start a private tadd daemon"
"$TADD_BIN" --socket "$SOCK" --state "$TMP/world.json" --shell "$SHELL_BIN" --cols 100 --rows 30 \
  > "$TMP/daemon.out" 2> "$TMP/daemon.err" &
DAEMON_PID=$!
i=0
while [ $i -lt 100 ]; do [ -S "$SOCK" ] && break; i=$((i + 1)); sleep 0.05; done
[ -S "$SOCK" ] || fail "daemon socket did not appear: $(cat "$TMP/daemon.err" 2>/dev/null)"

echo "[2] check: scenario parses"
"$BIN" check examples/basic.toml > "$TMP/check.txt" || fail "check failed"
grep -q "^ok: scenario 'basic', 4 steps" "$TMP/check.txt" || fail "check output: $(cat "$TMP/check.txt")"

echo "[3] run: passing scenario (text report)"
"$BIN" run examples/basic.toml --sock "$SOCK" --tadd-bash "$TADD_DIR/tadd.bash" > "$TMP/run.txt" || fail "basic scenario failed: $(cat "$TMP/run.txt")"
grep -q '^ok   echo prints' "$TMP/run.txt" || fail "missing ok line: $(cat "$TMP/run.txt")"
grep -q '^ok   false exits 1' "$TMP/run.txt" || fail "false step: $(cat "$TMP/run.txt")"
grep -q '^ok   exit code 7 is preserved' "$TMP/run.txt" || fail "exit 7 step: $(cat "$TMP/run.txt")"
grep -q '^ok   working directory and env' "$TMP/run.txt" || fail "pwd step: $(cat "$TMP/run.txt")"
grep -q '^4/4 steps passed' "$TMP/run.txt" || fail "summary: $(cat "$TMP/run.txt")"

echo "[4] run: failing scenario exits 1 and names the failures"
RC=0
"$BIN" run examples/failing.toml --sock "$SOCK" --tadd-bash "$TADD_DIR/tadd.bash" > "$TMP/fail.txt" 2>&1 || RC=$?
[ "$RC" -eq 1 ] || fail "failing scenario exit code $RC, want 1"
grep -q '^FAIL wrong exit code' "$TMP/fail.txt" || fail "no FAIL line: $(cat "$TMP/fail.txt")"
grep -q 'exit code 0, expected 1' "$TMP/fail.txt" || fail "no exit mismatch: $(cat "$TMP/fail.txt")"
grep -q 'output does not contain "expected-text"' "$TMP/fail.txt" || fail "no contains mismatch: $(cat "$TMP/fail.txt")"
grep -q '^0/2 steps passed' "$TMP/fail.txt" || fail "fail summary: $(cat "$TMP/fail.txt")"

echo "[5] run --json: machine-readable report"
"$BIN" run examples/basic.toml --sock "$SOCK" --tadd-bash "$TADD_DIR/tadd.bash" --json > "$TMP/run.json" || fail "basic --json failed"
grep -q '"scenario":"basic"' "$TMP/run.json" || fail "json scenario: $(cat "$TMP/run.json")"
grep -q '"passed":4,"total":4' "$TMP/run.json" || fail "json counts: $(cat "$TMP/run.json")"
grep -q '"name":"echo prints","ok":true' "$TMP/run.json" || fail "json step: $(cat "$TMP/run.json")"

echo "[6] errors are explained"
if "$BIN" run "$TMP/missing.toml" --sock "$SOCK" > /dev/null 2> "$TMP/err"; then fail "missing file must fail"; fi
grep -q 'bharness: cannot read' "$TMP/err" || fail "missing file message: $(cat "$TMP/err")"
if "$BIN" run examples/basic.toml --sock "$TMP/nope.sock" > /dev/null 2> "$TMP/err2"; then fail "bad socket must fail"; fi
grep -q 'cannot connect to tadd' "$TMP/err2" || fail "bad socket message: $(cat "$TMP/err2")"

echo "SMOKE OK (bharness against a private tadd daemon: 4 steps pass, 2 steps fail as expected, JSON report)"
