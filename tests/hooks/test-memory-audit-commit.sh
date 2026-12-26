#!/usr/bin/env bash
# memory-audit-commit unit tests. Isolates a fake $HOME and a fake project
# cwd (not a git repo, so scripts/_lib/memory-dir.py's git-derivation falls
# through to its non-git cwd fallback, same physical path `pwd -P` would give)
# so real ~/.claude/projects state is never touched.
# Run standalone: bash tests/hooks/test-memory-audit-commit.sh
set -uo pipefail
# Hermetic: the shell that runs this may export CLAUDE_CONFIG_DIR (Orca does); the code under test would then
# read the operator's real profile instead of this test's fixture. A case that needs it sets it inline.
unset CLAUDE_CONFIG_DIR
# A git hook exports GIT_DIR; the sandbox git init/config would then target the real repo
# (GH #234, tests/scripts/test-git-env-unset-lint.sh). run-gauntlet.sh does the same unset.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOOK="$ROOT/hooks/stop/memory-audit-commit.sh"

source "$ROOT/tests/_lib/harness.sh"
trap _cleanup_trash EXIT
# A missing TMPDIR makes mktemp print "" and `trash ""` trashes the cwd: stop before FAKE_HOME and the
# rest are built on "", and let _cleanup_trash (which drops empties) do the trashing.
TMP=$(mktemp -d "${TMPDIR:-/tmp}/kbg-memory-audit-commit-test.XXXXXX") || exit 1
track_trash "$TMP"

pass=0
fail=0

PROJECT_DIR="$TMP/project"
FAKE_HOME="$TMP/home"
mkdir -p "$PROJECT_DIR" "$FAKE_HOME/.claude/state"

PHYSPWD=$(cd "$PROJECT_DIR" && pwd -P)
ENC=$(printf '%s' "$PHYSPWD" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')
MEMDIR="$FAKE_HOME/.claude/projects/$ENC/memory"
LOCKDIR="$FAKE_HOME/.claude/state/memory-audit-commit-lock-$ENC"
MARKER_GLOB="$FAKE_HOME/.claude/state/memory-audit-commit-fail-$ENC-"

init_memdir() {
  tmp_delete "$MEMDIR"
  mkdir -p "$MEMDIR"
  ( cd "$MEMDIR" && git init -q && git config user.email "t@example.com" && git config user.name "t" )
}

clear_state() {
  rm -rf "$LOCKDIR" "$LOCKDIR.reclaim" 2>/dev/null
  shopt -s nullglob
  rm -f "$MARKER_GLOB"* 2>/dev/null
  shopt -u nullglob
}

markers() {
  shopt -s nullglob
  local m=("$MARKER_GLOB"*)
  shopt -u nullglob
  printf '%s\n' "${m[@]}"
}

marker_count() {
  shopt -s nullglob
  local m=("$MARKER_GLOB"*)
  shopt -u nullglob
  echo "${#m[@]}"
}

run_hook() {
  ( cd "$PROJECT_DIR" && HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" bash "$HOOK" )
}

run_hook_env() {
  # $@ = extra NAME=value pairs to export for this invocation only.
  ( cd "$PROJECT_DIR" && HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" env "$@" bash "$HOOK" )
}

check() {
  local desc="$1" ok="$2"
  if [ "$ok" -eq 0 ]; then
    echo "  ✅ $desc"
    pass=$((pass + 1))
  else
    echo "  ❌ $desc" >&2
    fail=$((fail + 1))
  fi
}

echo "=== memory-audit-commit hook (Stop) ==="
echo ""

echo "--- baseline: clean commit succeeds, no marker ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/topic.md"
run_hook
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "dirty .md file gets committed" "$ok"
ok=1; [ "$(marker_count)" -eq 0 ] && ok=0
check "no failure marker on a successful commit" "$ok"
ok=1; [ ! -d "$LOCKDIR" ] && ok=0
check "lock dir removed after a normal run" "$ok"

echo ""
echo "--- H6 (2026-09-20): a failed git add/commit now writes a per-attempt marker ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/topic2.md"
# A stale index.lock deterministically makes git add fail, regardless of
# git version or global config on the host running this test.
touch "$MEMDIR/.git/index.lock"
run_hook
ok=1; [ "$(marker_count)" -eq 1 ] && ok=0
check "git add failure writes exactly one marker" "$ok"
ok=1; command grep -qi "index.lock" "$MARKER_GLOB"* 2>/dev/null && ok=0
check "marker captures the real git stderr" "$ok"
ok=1; command grep -qE '^acquisition_ts=[0-9]+(\.[0-9]+)?$' "$MARKER_GLOB"* 2>/dev/null && ok=0
check "marker embeds its own acquisition timestamp" "$ok"
ok=1; [ -n "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "the .md file is still uncommitted after the failure" "$ok"

echo ""
echo "--- marker clears on the next successful commit ---"
rm -f "$MEMDIR/.git/index.lock"
run_hook
ok=1; [ "$(marker_count)" -eq 0 ] && ok=0
check "marker is cleared once the commit succeeds" "$ok"
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "the previously-stuck file is now committed" "$ok"

echo ""
echo "--- untouched behavior: not opted in / clean tree still no-op silently ---"
tmp_delete "$MEMDIR"
clear_state
OUT=$(run_hook)
ok=1; [ -z "$OUT" ] && ok=0
check "no memory dir at all -> silent no-op" "$ok"
ok=1; [ "$(marker_count)" -eq 0 ] && ok=0
check "no marker written when not opted in" "$ok"

init_memdir
OUT=$(run_hook)
ok=1; [ -z "$OUT" ] && ok=0
check "clean tree (nothing to commit) -> silent no-op" "$ok"

echo ""
echo "--- GH #379: the resolver is loaded once per Stop, opted in or not ---"
# A logging stub stands in for the resolver: it records each load, then exposes the real one's functions.
STUB_ROOT="$TMP/stub-root"
RESOLVER_LOG="$TMP/resolver-calls.log"
mkdir -p "$STUB_ROOT/scripts/_lib"
cat > "$STUB_ROOT/scripts/_lib/memory-dir.py" <<EOF
import runpy, sys
with open("$RESOLVER_LOG", "a") as f:
    f.write("call\n")
globals().update(runpy.run_path("$ROOT/scripts/_lib/memory-dir.py"))
EOF
run_hook_stub() {
  : > "$RESOLVER_LOG"
  ( cd "$PROJECT_DIR" && HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$STUB_ROOT" bash "$HOOK" )
}
tmp_delete "$MEMDIR/.git"
clear_state
run_hook_stub
ok=1; [ "$(cat "$RESOLVER_LOG")" = "call" ] && ok=0
check "store without .git: one resolver load (log: $(tr '\n' '|' < "$RESOLVER_LOG"))" "$ok"
init_memdir
echo "n/a" > "$MEMDIR/stub-case.md"
run_hook_stub
ok=1; [ "$(cat "$RESOLVER_LOG")" = "call" ] \
  && [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "opted-in store: one resolver load for dir and enc, and the commit lands" "$ok"

echo ""
echo "--- a fabricated OLD marker is swept by a later successful invocation ---"
init_memdir
clear_state
OLD_TS=$(( $(date +%s) - 1000 ))
printf 'acquisition_ts=%s\nold stale failure\n' "$OLD_TS" > "${MARKER_GLOB}99991"
run_hook   # clean tree -> still a "success" path, sweep runs
ok=1; [ ! -f "${MARKER_GLOB}99991" ] && ok=0
check "a marker older than this run's acquisition time is swept" "$ok"

echo ""
echo "--- a fabricated marker timestamped AFTER this run's start is NOT swept (protects a concurrent waiter) ---"
init_memdir
clear_state
FUTURE_TS=$(( $(date +%s) + 1000 ))
printf 'acquisition_ts=%s\nconcurrent waiter, still in flight\n' "$FUTURE_TS" > "${MARKER_GLOB}99992"
run_hook   # clean tree -> success path; this run's own ACQUIRE_TS is well before FUTURE_TS
ok=1; [ -f "${MARKER_GLOB}99992" ] && ok=0
check "a marker at/after this run's own acquisition time survives (ordering, not identity, protects it)" "$ok"
rm -f "${MARKER_GLOB}99992"

echo ""
echo "--- the sweep never deletes a marker of a project whose ENC extends this one (proj vs proj-v2) ---"
init_memdir
clear_state
OLD_TS=$(( $(date +%s) - 1000 ))
OTHER_MARKER="${MARKER_GLOB}v2-99993"   # = memory-audit-commit-fail-<ENC>-v2-<pid>, another store's marker
printf 'acquisition_ts=%s\nother project failure\n' "$OLD_TS" > "$OTHER_MARKER"
run_hook   # clean tree -> success path, sweep runs
ok=1; [ -f "$OTHER_MARKER" ] && ok=0
check "an older marker of ENC-v2 survives this ENC's sweep" "$ok"
rm -f "$OTHER_MARKER"

echo ""
echo "--- real concurrent invocations: lock serializes, both changes land, no residue ---"
init_memdir
clear_state
echo "a" > "$MEMDIR/concurrent-a.md"
echo "b" > "$MEMDIR/concurrent-b.md"
run_hook & p1=$!
run_hook & p2=$!
wait "$p1"; wait "$p2"
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "both concurrent invocations' changes end up committed" "$ok"
ok=1; [ "$(marker_count)" -eq 0 ] && ok=0
check "no marker left behind after a clean concurrent pair" "$ok"
ok=1; [ ! -d "$LOCKDIR" ] && ok=0
check "no orphaned lock dir after a clean concurrent pair" "$ok"

echo ""
echo "--- lock-timeout: a genuinely held lock makes the waiter give up and write its own marker ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/timeout-case.md"
sleep 30 & HOLDER_PID=$!
mkdir -p "$LOCKDIR"
printf '%s\n' "$HOLDER_PID" > "$LOCKDIR/pid"
LC_ALL=C TZ=UTC0 ps -o lstart= -p "$HOLDER_PID" > "$LOCKDIR/start-utc"
START_T=$(date +%s)
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1 MH_MEMORY_LOCK_POLL_INTERVAL=0.2
END_T=$(date +%s)
kill "$HOLDER_PID" 2>/dev/null; wait "$HOLDER_PID" 2>/dev/null
ok=1; [ $((END_T - START_T)) -le 4 ] && ok=0
check "waiter gives up within the bounded wait, does not hang (took $((END_T - START_T))s)" "$ok"
ok=1; [ "$(marker_count)" -eq 1 ] && ok=0
check "waiter writes exactly one timeout marker" "$ok"
ok=1; command grep -qi "lock wait timed out" "$MARKER_GLOB"* 2>/dev/null && ok=0
check "timeout marker names the cause" "$ok"
ok=1; [ -n "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "the dirty file was never committed while the lock was held elsewhere" "$ok"
rm -rf "$LOCKDIR" 2>/dev/null
clear_state

echo ""
echo "--- stale-lock reclaim: a dead PID's lock is reclaimed, not waited out ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/stale-case.md"
bash -c 'exit 0' & DEAD_PID=$!
wait "$DEAD_PID" 2>/dev/null   # now guaranteed not running
mkdir -p "$LOCKDIR"
printf '%s\n' "$DEAD_PID" > "$LOCKDIR/pid"
printf 'stale-start-marker\n' > "$LOCKDIR/start-utc"
START_T=$(date +%s)
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=5 MH_MEMORY_LOCK_POLL_INTERVAL=0.2
END_T=$(date +%s)
ok=1; [ $((END_T - START_T)) -le 3 ] && ok=0
check "a dead-PID lock is reclaimed quickly, not waited out to the bound (took $((END_T - START_T))s)" "$ok"
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "the file committed after reclaiming the dead holder's lock" "$ok"
ok=1; [ "$(marker_count)" -eq 0 ] && ok=0
check "no timeout marker written when the stale lock was reclaimed" "$ok"

echo ""
echo "--- live-holder-not-reclaimed: a real running PID with an aged lock mtime is never stolen ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/live-holder-case.md"
sleep 30 & HOLDER_PID=$!
mkdir -p "$LOCKDIR"
printf '%s\n' "$HOLDER_PID" > "$LOCKDIR/pid"
LC_ALL=C TZ=UTC0 ps -o lstart= -p "$HOLDER_PID" > "$LOCKDIR/start-utc"
# Age the lock dir's own mtime far past the stale-metadata threshold, to
# prove age alone (with valid, live, identity-matching metadata) never
# triggers reclaim.
touch -t 202001010000 "$LOCKDIR" 2>/dev/null || touch -d "2020-01-01" "$LOCKDIR" 2>/dev/null
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1 MH_MEMORY_LOCK_POLL_INTERVAL=0.2
ok=1; [ -d "$LOCKDIR" ] && [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$HOLDER_PID" ] && ok=0
check "the live holder's lock dir is untouched despite its aged mtime" "$ok"
ok=1; [ -n "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "the file was not committed (lock correctly not reclaimed)" "$ok"
kill "$HOLDER_PID" 2>/dev/null; wait "$HOLDER_PID" 2>/dev/null
rm -rf "$LOCKDIR" 2>/dev/null
clear_state

echo ""
echo "--- identity-unknown: a denied ps or signal never makes a live holder look dead ---"
# Fake ps on PATH, so these run the same in and out of a sandbox (which denies the real one).
START="Fri Dec 25 10:00:00 2026"
mkdir -p "$TMP/ps-ok" "$TMP/ps-denied"
printf '#!/bin/sh\necho "%s"\n' "$START" > "$TMP/ps-ok/ps"
printf '#!/bin/sh\nexit 1\n' > "$TMP/ps-denied/ps"
chmod +x "$TMP/ps-ok/ps" "$TMP/ps-denied/ps"
identity_case() { # $1 = description, $2 = the waiter's ps, $3 = holder pid, $4 = recorded start, $5 = kept|reclaimed
  init_memdir
  clear_state
  echo "n/a" > "$MEMDIR/identity-case.md"
  mkdir -p "$LOCKDIR"
  printf '%s\n' "$3" > "$LOCKDIR/pid"
  printf '%s\n' "$4" > "$LOCKDIR/start-utc"
  run_hook_env PATH="$TMP/$2:$PATH" MH_MEMORY_LOCK_WAIT_MAX=1 MH_MEMORY_LOCK_POLL_INTERVAL=0.2
  local got=reclaimed ok=1
  [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$3" ] && got=kept
  [ "$got" = "$5" ] && ok=0
  check "$1 ($got)" "$ok"
}
sleep 30 & HOLDER_PID=$!
identity_case "waiter cannot run ps: lock kept" ps-denied "$HOLDER_PID" "$START" kept
identity_case "holder could not record its start: lock kept" ps-ok "$HOLDER_PID" "" kept
identity_case "holder exists but may not be signalled (pid 1): lock kept" ps-ok 1 "$START" kept
identity_case "both starts known and different (reused pid): lock reclaimed" ps-ok "$HOLDER_PID" "Mon Jan  1 00:00:00 2024" reclaimed
# A ps that renders one instant in the caller's zone, as the real one does; the holder ran in another zone.
mkdir -p "$TMP/ps-tz"
printf '#!/bin/sh\n[ "$TZ" = UTC0 ] && [ "$LC_ALL" = C ] && echo "%s" || echo "rendered in $TZ"\n' "$START" > "$TMP/ps-tz/ps"
chmod +x "$TMP/ps-tz/ps"
export TZ=Asia/Tokyo
identity_case "waiter in another time zone than the holder: lock kept" ps-tz "$HOLDER_PID" "$START" kept
unset TZ
# Before 1.2.34 the hook wrote "start", not "start-utc"; a session still on it may hold the lock during an upgrade.
# The lock is aged: a holder past the stale-metadata limit (a commit waiting on a signing prompt) is still alive.
init_memdir
clear_state
echo "n/a" > "$MEMDIR/upgrade-case.md"
mkdir -p "$LOCKDIR"
echo "$HOLDER_PID" > "$LOCKDIR/pid"
echo "Fri Dec 25 17:00:00 2026" > "$LOCKDIR/start"
touch -t 202001010000 "$LOCKDIR"
run_hook_env PATH="$TMP/ps-ok:$PATH" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$HOLDER_PID" ] && ok=0
check "live holder on an older hook, lock older than the stale limit: lock kept" "$ok"
echo "n/a" > "$MEMDIR/upgrade-reused.md"
touch -t 202001010000 "$LOCKDIR/pid"   # the pid was recorded years before the process that has it now started
run_hook_env PATH="$TMP/ps-ok:$PATH" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "lock with no known start whose pid now belongs to a younger process: reclaimed" "$ok"
( : ) & OLD_DEAD=$!
wait "$OLD_DEAD" 2>/dev/null
clear_state
echo "n/a" > "$MEMDIR/upgrade-dead.md"
mkdir -p "$LOCKDIR"; echo "$OLD_DEAD" > "$LOCKDIR/pid"; echo "Fri Dec 25 17:00:00 2026" > "$LOCKDIR/start"
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "dead holder on an older hook: its fresh lock is reclaimed at once" "$ok"
# The other direction rests on what the hook writes: no "start" file, so an older waiter cannot misread it, and a
# folder mtime far enough ahead that the older waiter, which then goes by age (300 s), waits out a 600 s hook.
mkdir -p "$TMP/git-ls"
cat > "$TMP/git-ls/git" <<SHIM
#!/bin/sh
if [ "\$3" = status ]; then
  ls "$LOCKDIR" > "$TMP/held"; cat "$LOCKDIR/start-utc" > "$TMP/held-start"
  { stat -f%m "$LOCKDIR" 2>/dev/null || stat -c%Y "$LOCKDIR"; } > "$TMP/held-mtime"
fi
exec "$(command -v git)" "\$@"
SHIM
chmod +x "$TMP/git-ls/git"
clear_state
run_hook_env TZ=Asia/Tokyo PATH="$TMP/git-ls:$TMP/ps-tz:$PATH"
ok=1; [ "$(tr '\n' ' ' < "$TMP/held")" = "pid start-utc " ] && ok=0
check "a held lock records pid and start-utc, never start" "$ok"
ok=1; [ "$(cat "$TMP/held-start")" = "$START" ] && ok=0
check "the holder records its start in the fixed zone and locale" "$ok"
ok=1; [ $(( $(cat "$TMP/held-mtime") - $(date +%s) )) -ge 600 ] && ok=0
check "an older waiter's age test cannot expire a held lock within a hook's 600 s" "$ok"
identity_case "signal and ps both denied, no recorded start (a real sandbox): lock kept" ps-denied 1 "" kept
ok=1; [ "$(marker_count)" -eq 1 ] && ok=0
check "a waiter that keeps the lock leaves its timeout marker" "$ok"
identity_case "waiter cannot run ps, holder still alive: lock kept" ps-denied "$HOLDER_PID" "" kept
kill "$HOLDER_PID" 2>/dev/null; wait "$HOLDER_PID" 2>/dev/null
run_hook_env PATH="$TMP/ps-denied:$PATH" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && [ ! -d "$LOCKDIR" ] && ok=0
check "once that holder dies, the next run reclaims the lock and commits" "$ok"
clear_state

echo ""
echo "--- empty pid file: reclaimed once old, like a missing one ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/empty-pid.md"
mkdir -p "$LOCKDIR"; : > "$LOCKDIR/pid"; : > "$LOCKDIR/start-utc"
touch -t 202001010000 "$LOCKDIR"
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "an old lock with an empty pid file is reclaimed and the file committed" "$ok"
echo "n/a" > "$MEMDIR/blank-pid.md"
mkdir -p "$LOCKDIR"; echo > "$LOCKDIR/pid"; : > "$LOCKDIR/start-utc"
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; command grep -q "recorded pid none" "$MARKER_GLOB"* 2>/dev/null && ok=0
check "a fresh lock with a blank pid is kept, and the marker says pid none" "$ok"
touch -t 202001010000 "$LOCKDIR"
run_hook_env MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "an old lock whose pid file holds only a newline is reclaimed" "$ok"

echo ""
echo "--- release and signals: only our own lock is freed, and a signalled hook stops ---"
sleep 60 & OTHER_PID=$!
mkdir -p "$TMP/git-swap" "$TMP/git-term"
printf '#!/bin/sh\n[ "$3" = status ] && echo %s > "%s/pid"\nexec "%s" "$@"\n' "$OTHER_PID" "$LOCKDIR" "$(command -v git)" > "$TMP/git-swap/git"
printf '#!/bin/sh\n[ "$3" = status ] && kill -TERM "$(cat "%s/pid")"\nexec "%s" "$@"\n' "$LOCKDIR" "$(command -v git)" > "$TMP/git-term/git"
chmod +x "$TMP/git-swap/git" "$TMP/git-term/git"
clear_state
run_hook_env PATH="$TMP/git-swap:$PATH"
ok=1; [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$OTHER_PID" ] && ok=0
check "a holder that lost its lock leaves the new holder's lock in place" "$ok"
kill "$OTHER_PID" 2>/dev/null; wait "$OTHER_PID" 2>/dev/null
clear_state
printf '#!/bin/sh\n[ "$3" = status ] && : > "%s/pid"\nexec "%s" "$@"\n' "$LOCKDIR" "$(command -v git)" > "$TMP/git-swap/git"
run_hook_env PATH="$TMP/git-swap:$PATH"
ok=1; [ ! -d "$LOCKDIR" ] && ok=0
check "a holder whose pid never reached the disk still frees its lock" "$ok"
mkdir -p "$TMP/date-gone"
printf '#!/bin/sh\ncase "$*" in *15*) rm -rf "%s" ;; esac\nexec "%s" "$@"\n' "$LOCKDIR" "$(command -v date)" > "$TMP/date-gone/date"
printf '#!/bin/sh\n[ "$3" = status ] && { [ -e "%s" ] && echo file || echo none; } > "%s"\nexec "%s" "$@"\n' "$LOCKDIR" "$TMP/gone" "$(command -v git)" > "$TMP/date-gone/git"
chmod +x "$TMP/date-gone/date" "$TMP/date-gone/git"
run_hook_env PATH="$TMP/date-gone:$PATH"
ok=1; [ "$(cat "$TMP/gone")" = none ] && ok=0
check "a lock folder deleted during the acquire is not replaced by a plain file" "$ok"
clear_state
echo "n/a" > "$MEMDIR/term.md"
run_hook_env PATH="$TMP/git-term:$PATH"; rc=$?
ok=1; [ "$rc" -eq 143 ] && [ ! -d "$LOCKDIR" ] && [ -n "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "SIGTERM while holding the lock: lock freed and no commit without it (rc=$rc)" "$ok"

echo ""
echo "--- a zero or invalid wait setting still ends the wait ---"
sleep 60 & KNOB_PID=$!
knob_case() { # $1 = NAME=value under test; the holder is alive, so only the bound can end the wait
  clear_state
  mkdir -p "$LOCKDIR"; echo "$KNOB_PID" > "$LOCKDIR/pid"; : > "$LOCKDIR/start-utc"
  ( cd "$PROJECT_DIR" && exec env HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" MH_MEMORY_LOCK_WAIT_MAX=1 "$1" bash "$HOOK" 2>/dev/null ) & local p=$! ok=0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
  kill -0 "$p" 2>/dev/null && { ok=1; kill -9 "$p"; }
  wait "$p" 2>/dev/null
  [ "$(marker_count)" -eq 1 ] || ok=1
  check "$1: gives up and leaves its marker" "$ok"
}
knob_case MH_MEMORY_LOCK_POLL_INTERVAL=0
knob_case MH_MEMORY_LOCK_POLL_INTERVAL=abc
knob_case MH_MEMORY_LOCK_WAIT_MAX=abc
kill "$KNOB_PID" 2>/dev/null; wait "$KNOB_PID" 2>/dev/null
clear_state

echo ""
echo "--- reclaim races: a waiter never deletes a lock that changed hands after it judged the old one ---"
RACE="$TMP/race"; mkdir -p "$RACE/rm" "$RACE/git" "$RACE/cat" "$RACE/stat"
REAL_RM="$(command -v rm)"; REAL_GIT="$(command -v git)"; REAL_CAT="$(command -v cat)"
( : ) & RACE_DEAD=$!
wait "$RACE_DEAD" 2>/dev/null
sleep 60 & RACE_LIVE=$!
dead_lock() { mkdir -p "$LOCKDIR"; echo "$RACE_DEAD" > "$LOCKDIR/pid"; echo "Mon Jan  1 00:00:00 2024" > "$LOCKDIR/start-utc"; }
race_hook() { # $1 = PATH prefix, rest = env
  local path="$1"; shift
  ( cd "$PROJECT_DIR" && env HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" MH_MEMORY_LOCK_WAIT_MAX=15 "$@" PATH="$path:$PATH" bash "$HOOK" )
}
# The first waiter stops just before its first rm of the lock, long enough for the second to reclaim and hold it.
cat > "$RACE/rm/rm" <<SHIM
#!/bin/bash
if [ "\${!#}" = "$LOCKDIR" ] && mkdir "$RACE/paused" 2>/dev/null; then
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -e "$RACE/inside" ] && break; sleep 0.1; done
fi
exec "$REAL_RM" "\$@"
SHIM
# git status runs only while the lock is held: two at once means two holders.
cat > "$RACE/git/git" <<SHIM
#!/bin/bash
if [ "\$3" = status ]; then
  mkdir "$RACE/inside" 2>/dev/null || : > "$RACE/overlap"
  sleep 1
  rmdir "$RACE/inside" 2>/dev/null
fi
exec "$REAL_GIT" "\$@"
SHIM
chmod +x "$RACE/rm/rm" "$RACE/git/git"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/race.md"
dead_lock
race_hook "$RACE/rm:$RACE/git" & RACE_A=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -d "$RACE/paused" ] && break; sleep 0.1; done
ok=1; [ -d "$RACE/paused" ] && ok=0
check "fixture: the first waiter reached its rm" "$ok"
race_hook "$RACE/git" & RACE_B=$!
wait "$RACE_A" "$RACE_B"
ok=1; [ ! -e "$RACE/overlap" ] && [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && [ ! -d "$LOCKDIR" ] && [ ! -d "$LOCKDIR.reclaim" ] && ok=0
check "two waiters reclaiming one dead lock never hold it together, and leave nothing behind" "$ok"

# The recorded owner releases and exits right after its pid was read; a live process takes the lock.
cat > "$RACE/cat/cat" <<SHIM
#!/bin/bash
"$REAL_CAT" "\$@"; rc=\$?
if [ "\$1" = "$LOCKDIR/pid" ] && mkdir "$RACE/swapped" 2>/dev/null; then
  echo "$RACE_LIVE" > "$LOCKDIR/pid"; : > "$LOCKDIR/start-utc"
fi
exit \$rc
SHIM
chmod +x "$RACE/cat/cat"
clear_state
echo "n/a" > "$MEMDIR/race2.md"
dead_lock
race_hook "$RACE/cat" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -d "$RACE/swapped" ] && [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$RACE_LIVE" ] && ok=0
check "a lock taken over while its old pid was being judged is kept" "$ok"

# stat finds no lock (its owner just released it): unknown age, not an infinitely old lock.
printf '#!/bin/sh\nexit 1\n' > "$RACE/stat/stat"; chmod +x "$RACE/stat/stat"
clear_state
mkdir -p "$LOCKDIR"
race_hook "$RACE/stat" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -d "$LOCKDIR" ] && ok=0
check "a lock whose age cannot be read is kept" "$ok"

clear_state
dead_lock; mkdir "$LOCKDIR.reclaim"
race_hook "$RACE/none" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -d "$LOCKDIR" ] && [ -d "$LOCKDIR.reclaim" ] && ok=0
check "while another waiter is reclaiming, the dead lock is left to it" "$ok"
touch -t 202001010000 "$LOCKDIR.reclaim"
race_hook "$RACE/none" MH_MEMORY_LOCK_WAIT_MAX=1
ok=1; [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && [ ! -d "$LOCKDIR.reclaim" ] && ok=0
check "a reclaim guard left by a killed waiter expires, and the file is committed" "$ok"
kill "$RACE_LIVE" 2>/dev/null; wait "$RACE_LIVE" 2>/dev/null
clear_state

# The guard's name is longer than the lock's: at 223 to 230 characters of ENC only the lock's fits in 255.
LONG_DIR="$PHYSPWD/$(printf '%*s' $(( 222 - ${#PHYSPWD} )) '' | tr ' ' x)"   # ENC is as long as the path: 223
LONG_ENC="$(printf '%s' "$LONG_DIR" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"
LONG_MEMDIR="$FAKE_HOME/.claude/projects/$LONG_ENC/memory"
LONG_LOCK="$FAKE_HOME/.claude/state/memory-audit-commit-lock-$LONG_ENC"
mkdir -p "$LONG_DIR" "$LONG_MEMDIR" "$LONG_LOCK"
( cd "$LONG_MEMDIR" && git init -q && git config user.email "t@example.com" && git config user.name "t" )
echo "n/a" > "$LONG_MEMDIR/long.md"
echo "$RACE_DEAD" > "$LONG_LOCK/pid"
( cd "$LONG_DIR" && HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" MH_MEMORY_LOCK_WAIT_MAX=1 bash "$HOOK" )
ok=1; [ "${#LONG_ENC}" -eq 223 ] && [ -z "$(git -C "$LONG_MEMDIR" status --porcelain)" ] && [ ! -d "$LONG_LOCK" ] && ok=0
check "a dead lock is reclaimed when the project path leaves no room for the guard's longer name" "$ok"
tmp_delete "$LONG_DIR" "$FAKE_HOME/.claude/projects/$LONG_ENC"
rm -f "$FAKE_HOME/.claude/state/memory-audit-commit-fail-$LONG_ENC-"*

echo ""
echo "--- unwritable state dir: gives up within the bounded wait, never spins ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/unwritable.md"
chmod 555 "$FAKE_HOME/.claude/state"
# exec: SPIN_PID is the hook itself, so a failing run can kill it and leaves no looping process behind.
( cd "$PROJECT_DIR" && exec env HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" MH_MEMORY_LOCK_WAIT_MAX=1 bash "$HOOK" ) & SPIN_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do kill -0 "$SPIN_PID" 2>/dev/null || break; sleep 0.5; done
ok=0; kill -0 "$SPIN_PID" 2>/dev/null && ok=1
check "the hook exits on its own when the lock dir cannot be created" "$ok"
[ "$ok" -eq 0 ] || kill -9 "$SPIN_PID" 2>/dev/null
wait "$SPIN_PID" 2>/dev/null
chmod 755 "$FAKE_HOME/.claude/state"
clear_state

echo ""
echo "--- (2026-09-21) unset / relative HOME: skip silently, never crash under set -u or write into cwd ---"
init_memdir
clear_state
echo "n/a" > "$MEMDIR/topic3.md"
before=$(ls -A "$PROJECT_DIR" | wc -l | tr -d ' ')
OUT=$( cd "$PROJECT_DIR" && env -u HOME CLAUDE_PLUGIN_ROOT="$ROOT" bash "$HOOK" </dev/null 2>&1 ); rc=$?
after=$(ls -A "$PROJECT_DIR" | wc -l | tr -d ' ')
ok=1; [ "$rc" -eq 0 ] && [ -z "$OUT" ] && [ "$before" = "$after" ] && ok=0
check "unset HOME -> rc 0, silent, nothing written into cwd (rc=$rc out=<$OUT>)" "$ok"
# Discriminating relative-HOME case: plant a dirty store where HOME=rel WOULD
# resolve (cwd/rel/...). An unguarded hook commits it and mkdirs
# rel/.claude/state inside the project cwd; the guard must do neither.
REL_MEMDIR="$PROJECT_DIR/rel/.claude/projects/$ENC/memory"
mkdir -p "$REL_MEMDIR"
( cd "$REL_MEMDIR" && git init -q && git config user.email "t@example.com" && git config user.name "t" )
echo "n/a" > "$REL_MEMDIR/topic.md"
OUT=$( cd "$PROJECT_DIR" && HOME=rel CLAUDE_PLUGIN_ROOT="$ROOT" bash "$HOOK" </dev/null 2>&1 ); rc=$?
ok=1; [ "$rc" -eq 0 ] && [ -z "$OUT" ] && [ ! -d "$PROJECT_DIR/rel/.claude/state" ] \
  && [ -n "$(git -C "$REL_MEMDIR" status --porcelain)" ] && ok=0
check "relative HOME -> rc 0, silent, no rel/.claude/state in cwd, planted store left uncommitted (rc=$rc out=<$OUT>)" "$ok"
tmp_delete "$PROJECT_DIR/rel"

echo ""
echo "--- linked worktree resolves to the SAME memory store as the main tree ---"
GITREPO="$TMP/gitrepo"
mkdir -p "$GITREPO"
( cd "$GITREPO" && git init -q && git config user.email "t@example.com" && git config user.name "t" \
  && echo "x" > f.txt && git add f.txt && git commit -q -m init )
WT="$TMP/gitrepo-wt"
( cd "$GITREPO" && git worktree add -q -b test-wt "$WT" >/dev/null 2>&1 )
# Physical path, not the raw (possibly symlinked, e.g. macOS TMPDIR under
# /var -> /private/var) $GITREPO string -- git itself resolves symlinks when
# deriving --git-common-dir, so the hook's own ENC would otherwise never
# match one computed from the logical path.
MAIN_ENC="$(cd "$GITREPO" && pwd -P | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"
MAIN_MEMDIR="$FAKE_HOME/.claude/projects/$MAIN_ENC/memory"
mkdir -p "$MAIN_MEMDIR"
( cd "$MAIN_MEMDIR" && git init -q && git config user.email "t@example.com" && git config user.name "t" )
echo "from-worktree" > "$MAIN_MEMDIR/from-worktree.md"
( cd "$WT" && HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" bash "$HOOK" )
ok=1; [ -z "$(git -C "$MAIN_MEMDIR" status --porcelain)" ] && ok=0
check "a Stop hook run from inside a linked worktree commits to the MAIN tree's memory store" "$ok"
git -C "$GITREPO" worktree remove -f "$WT" 2>/dev/null || true
tmp_delete "$GITREPO" "$MAIN_MEMDIR"

# One python launch per Stop for an opted-in store: memory dir, enc and the
# acquisition timestamp come from one call (was 3 launches, 2026-10-22).
clear_state
init_memdir
echo "py-count" > "$MEMDIR/py-count.md"
PY_SHIM="$TMP/pyshim"; mkdir -p "$PY_SHIM"
printf '#!/bin/sh\necho spawn >> "%s/py.log"\nexec "%s" "$@"\n' "$TMP" "$(command -v python3)" > "$PY_SHIM/python3"
chmod +x "$PY_SHIM/python3"
: > "$TMP/py.log"
( cd "$PROJECT_DIR" && PATH="$PY_SHIM:$PATH" HOME="$FAKE_HOME" CLAUDE_PLUGIN_ROOT="$ROOT" bash "$HOOK" )
spawns=$(wc -l < "$TMP/py.log" | tr -d ' ')
ok=1; [ "$spawns" = "1" ] && [ -z "$(git -C "$MEMDIR" status --porcelain)" ] && ok=0
check "an opted-in store costs exactly one python launch per Stop and still commits (got $spawns)" "$ok"

echo ""
total=$((pass + fail))
echo "=== $pass/$total passed ==="
[[ "$fail" -eq 0 ]] && exit 0 || exit 1
