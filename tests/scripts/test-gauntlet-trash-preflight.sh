#!/usr/bin/env bash
# test-gauntlet-trash-preflight.sh — run-gauntlet.sh must stop before any test when shfmt, which
# tests/scripts/test-pipefail-grep-q-lint.sh needs to parse the shell files, is missing, or when its
# tree is one the scanner cannot read (Ubuntu 24.04's apt 3.8.0 passed a version check). The trash
# preflight is gone: tests delete their own temp with rm -rf (2026-11-30).
set -uo pipefail
HERE="$(cd -P "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
. "$ROOT/scripts/_lib/tmp-delete.sh"
GAUNTLET="$ROOT/scripts/run-gauntlet.sh"
BASH_BIN="$(command -v bash)"
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }
safe_tmp_delete() { [ -n "${1:-}" ] && tmp_delete "$1"; return 0; }

echo "=== gauntlet refuses to run without a usable shfmt ==="

STUB="$(mktemp -d)"
[ -n "$STUB" ] && [ -d "$STUB" ] || { echo "mktemp -d failed" >&2; exit 1; }
# PATH holds only dirname (the script's first external), python3 (the shfmt check runs the
# scanner) and, for the control, a failing mktemp: the control stops at the log
# dir, right after the preflight.
ln -s "$(command -v dirname)" "$STUB/dirname"
ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$STUB/python3"  # not a pyenv/asdf shim

printf '#!/bin/sh\nexit 1\n' > "$STUB/mktemp"
chmod +x "$STUB/mktemp"
err=$(PATH="$STUB" "$BASH_BIN" "$GAUNTLET" 2>&1 >/dev/null); rc=$?
if [ "$rc" -eq 2 ] && /usr/bin/grep -q 'shfmt' <<<"$err"; then
  ok "no shfmt on PATH: exit 2 naming shfmt, before any test"
else
  bad "no shfmt on PATH: expected exit 2 + 'shfmt not found', got rc=$rc: $err"
fi

# A shfmt that runs but gives no tree the scanner reads (here: no output at all).
printf '#!/bin/sh\nexit 0\n' > "$STUB/shfmt"
chmod +x "$STUB/shfmt"
err=$(PATH="$STUB" "$BASH_BIN" "$GAUNTLET" 2>&1 >/dev/null); rc=$?
if [ "$rc" -eq 2 ] && /usr/bin/grep -q 'no usable shfmt' <<<"$err" && /usr/bin/grep -q 'cannot read' <<<"$err"; then
  ok "an unusable shfmt on PATH: exit 2 with the scanner's reason, before any test"
else
  bad "unusable shfmt: expected exit 2 + 'no usable shfmt', got rc=$rc: $err"
fi

# The control: a shfmt that prints the canary's tree as upstream shfmt does (trimmed to what the
# scanner reads).
cat > "$STUB/canary.json" <<'JSON'
{"Type":"File","Stmts":[{"Cmd":{"Type":"BinaryCmd","Op":"|","X":{"Cmd":{"Type":"CallExpr","Args":[{"Parts":[{"Type":"Lit","Value":"x"}]}]}},"Y":{"Cmd":{"Type":"CallExpr","Pos":{"Line":1},"Args":[{"Parts":[{"Type":"Lit","Value":"grep"}]},{"Parts":[{"Type":"Lit","Value":"-q"}]},{"Parts":[{"Type":"Lit","Value":"y"}]}]}}}}]}
JSON
printf '#!/bin/sh\n"%s" "%s"\n' "$(command -v cat)" "$STUB/canary.json" > "$STUB/shfmt"
err=$(PATH="$STUB" "$BASH_BIN" "$GAUNTLET" 2>&1 >/dev/null); rc=$?
if [ "$rc" -eq 1 ] && /usr/bin/grep -q 'mktemp -d failed' <<<"$err" && ! /usr/bin/grep -qE 'shfmt not found|no usable shfmt' <<<"$err"; then
  ok "a usable shfmt on PATH: preflight passes (control stops at the stubbed mktemp)"
else
  bad "a usable shfmt on PATH: expected the preflight to pass and mktemp to stop the run, got rc=$rc: $err"
fi

safe_tmp_delete "$STUB"
echo "shfmt preflight: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
