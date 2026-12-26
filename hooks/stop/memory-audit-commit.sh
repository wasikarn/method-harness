#!/usr/bin/env bash
# Stop: commit any dirty changes in the current project's memory store to its
# own git history. Restores a real audit trail / rollback path for the
# memory store, which previously had zero version control — see
# docs/research/agent-memory-engineering-2026-08-07.md proposal A4 (verified
# 2026-08-07: `git rev-parse --is-inside-work-tree` failed against the live
# store, confirmed, not assumed).
#
# Fires on Stop (per-turn, not once-per-session) — deliberately more
# frequent than a true "session boundary". `git add`+`commit` is cheap and a
# no-op when the tree is clean, so the extra granularity is a feature (finer
# rollback resolution), not a cost worth avoiding. Mirrors
# hooks/stop/cost-tracker.sh's own async:true wiring so a slow or failing
# git call never blocks turn completion.
#
# Requires the memory dir to ALREADY be a git repo (one-time, user-run
# `git init`) — this hook never runs `git init` itself. Initializing version
# control on a directory outside this repo is a decision the user makes
# once, not something a Stop hook does silently on their real data.
#
# Cross-session locking (2026-09-28, worktree-per-session support): the
# memory store is now reachable identically from every worktree of a repo
# (scripts/_lib/memory-dir.py), so two sessions ending at the same instant
# race for real -- `.git/index.lock` contention, or one session's marker
# overwritten by another's. Serialized via an atomic mkdir lock directory
# (portable; `flock` is not reliably available on macOS). The protocol and its
# rationale are in the comments from LOCKDIR to the acquire loop below.
set -uo pipefail

# Unset/relative HOME: skip silently, same guard as hooks/stop/cost-tracker.sh
# (M8) -- under set -u an unset HOME used to crash this hook on the line below.
if [ -z "${HOME:-}" ] || [[ "$HOME" != /* ]]; then
  exit 0
fi

command -v python3 >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0

_MEMDIR_RESOLVER="${CLAUDE_PLUGIN_ROOT:-}/scripts/_lib/memory-dir.py"
[ -r "$_MEMDIR_RESOLVER" ] || exit 0
# One python launch for memory dir, enc and ACQUIRE_TS (was three): NUL-separated,
# loaded by path under -I like hooks/session/memory-health-nudge.sh.
# Sub-second ACQUIRE_TS matters: two events (a retry after a quick failure, a
# genuinely concurrent waiter and holder) can land in the same wall-clock
# second under `date +%s`, which would break the "strictly older" ordering
# the marker sweep below depends on (BSD `date` has no %N).
MEMDIR="" ENC="" ACQUIRE_TS=""
{
  IFS= read -r -d '' MEMDIR
  IFS= read -r -d '' ENC
  IFS= read -r -d '' ACQUIRE_TS
} < <(python3 -I -c '
import importlib.util, sys, time
spec = importlib.util.spec_from_file_location("memory_dir", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.stdout.write(m.resolve_memory_dir() + "\0" + m.resolve_enc() + "\0" + repr(time.time()) + "\0")
' "$_MEMDIR_RESOLVER" 2>/dev/null)
[ -n "$MEMDIR" ] || exit 0

[ -d "$MEMDIR/.git" ] || exit 0   # not opted in — nothing to do

[ -n "$ENC" ] || exit 0
[ -n "$ACQUIRE_TS" ] || ACQUIRE_TS="$(date +%s)"

mkdir -p "$HOME/.claude/state" 2>/dev/null

# Per-attempt marker (PID-suffixed, not one shared $FAILMARKER): a single
# shared marker let one session's own successful cleanup silently erase a
# DIFFERENT, still-in-flight session's diagnostic. Line 1 is a machine-read
# "acquisition_ts=<epoch>" record (see the success-path sweep below); the
# rest is the human-readable diagnostic. $$ is a fresh PID on every
# invocation, so nothing but the timestamp-ordering sweep below can ever
# reliably retire an old one.
MYMARKER="$HOME/.claude/state/memory-audit-commit-fail-$ENC-$$"
write_marker() {
  { printf 'acquisition_ts=%s\n' "$ACQUIRE_TS"; printf '%s\n' "$1"; } > "$MYMARKER" 2>/dev/null
}

LOCKDIR="$HOME/.claude/state/memory-audit-commit-lock-$ENC"
LOCK_WAIT_MAX="${MH_MEMORY_LOCK_WAIT_MAX:-10}"                  # seconds, bounded wait before giving up
LOCK_POLL_INTERVAL="${MH_MEMORY_LOCK_POLL_INTERVAL:-0.2}"
LOCK_STALE_METADATA_SEC="${MH_MEMORY_LOCK_STALE_METADATA_SEC:-300}"  # age limit for a lock without a usable pid and for an orphaned reclaim guard

# Read this process's own start time once, for the lock-ownership record.
# `ps -o lstart=` is available on both macOS and Linux; used to detect PID
# reuse below (a bare PID can be recycled by the OS after its owner exits).
# Fixed zone and locale: ps prints local time, so two sessions with different
# TZ would read the same live holder as two processes. The file is named
# start-utc because hooks before 1.2.34 wrote "start", mostly in local time:
# here a lock of theirs has an unknown start, so it is kept while a
# process old enough to have written it has its pid. They judge ours by its age: see the touch at the acquire below.
_my_start="$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $$ 2>/dev/null)"

_holder_is_alive() {
  # $1 = PID recorded in the lock, $2 = start-time recorded in the lock.
  # Returns 1 (gone, reclaim) only when no process has that PID, or when it
  # was reused by an unrelated process: both start times are known and differ,
  # or the recorded one is unknown and the process is younger than the pid file. A sandbox denies ps and signals to other sessions: "not
  # permitted" still means the process exists, and an empty start time on
  # either side means identity unknown, so the lock is otherwise kept.
  local pid="$1" recorded_start="$2" current_start err started age
  if ! err="$(LC_ALL=C kill -0 "$pid" 2>&1)"; then
    [[ "$err" == *"not permitted"* ]] || return 1
  fi
  current_start="$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$pid" 2>/dev/null)"
  [ -n "$current_start" ] || return 0
  if [ -z "$recorded_start" ]; then
    started="$(LC_ALL=C TZ=UTC0 date -j -f '%a %b %e %T %Y' "$current_start" +%s 2>/dev/null \
      || LC_ALL=C TZ=UTC0 date -d "$current_start" +%s 2>/dev/null)"
    [[ "$started" =~ ^[0-9]+$ ]] && age="$(_dir_age "$LOCKDIR/pid")" || return 0
    [ $(( $(date +%s) - started + 60 )) -ge "$age" ]; return   # 60 s: slack for clock steps
  fi
  [ "$current_start" = "$recorded_start" ]
}

# $1 = lock directory or a file in it; prints its age in seconds, fails when it cannot be read
# (its owner may have just released it, so "unknown" must not count as old).
_dir_age() {
  local mtime
  mtime="$(stat -f%m "$1" 2>/dev/null || stat -c%Y "$1" 2>/dev/null)"
  [[ "$mtime" =~ ^[0-9]+$ ]] || return 1
  echo $(( $(date +%s) - mtime ))
}

# One waiter at a time may judge and delete a stale lock: with two, the slower
# one deleted the lock the faster one had just reclaimed and taken.
RECLAIMDIR="$LOCKDIR.reclaim"
# Past 222 characters of ENC that name exceeds the 255-byte limit while the lock's still fits, and no stale lock
# could be reclaimed. The usual name stays for the rest: hooks since 1.2.33 share it.
[ "${#ENC}" -le 222 ] || RECLAIMDIR="$HOME/.claude/state/mh-reclaim-$ENC"
RECLAIM_HELD=0
_try_reclaim_stale_lock() {
  # No lock to reclaim: mkdir failed for another reason (unwritable dir, full disk).
  [ -d "$LOCKDIR" ] || return 1
  if ! mkdir "$RECLAIMDIR" 2>/dev/null; then
    # shortcut: a guard orphaned by a kill is expired by age, so two waiters expiring it in the same
    # instant could both get in; use a kernel lock if that is ever seen.
    local guard_age
    guard_age="$(_dir_age "$RECLAIMDIR")" && [ "$guard_age" -ge "$LOCK_STALE_METADATA_SEC" ] \
      && rmdir "$RECLAIMDIR" 2>/dev/null
    return 1
  fi
  RECLAIM_HELD=1
  local rc=0
  _reclaim_if_stale || rc=1
  _release_reclaim
  return "$rc"
}

_release_reclaim() {
  if [ "$RECLAIM_HELD" -eq 1 ]; then
    rmdir "$RECLAIMDIR" 2>/dev/null
    RECLAIM_HELD=0
  fi
}

_reclaim_if_stale() {
  # Reclaim only on a POSITIVE confirmation the original owner is gone:
  # no usable PID past a conservative age (corrupted lock), or a PID that's
  # dead or was reused. Never reclaims a live
  # holder just because it's been running a while -- a real git
  # commit can legitimately take longer than any fixed threshold on a large
  # repo or a loaded disk.
  local pidfile="$LOCKDIR/pid" pid start
  pid="$(cat "$pidfile" 2>/dev/null)"
  if ! [[ "$pid" =~ ^[1-9][0-9]*$ ]]; then
    # Corrupted/incomplete lock metadata -- only reclaim once it's old
    # enough that a normal acquire-then-populate race is implausible.
    local age
    age="$(_dir_age "$LOCKDIR")" || return 1
    if [ "$age" -ge "$LOCK_STALE_METADATA_SEC" ]; then
      rmdir "$LOCKDIR" 2>/dev/null || rm -rf "$LOCKDIR" 2>/dev/null
      [ ! -d "$LOCKDIR" ]; return
    fi
    return 1
  fi
  # Missing (an older hook's lock, or a failed write) reads as empty: unknown, never "old enough".
  start="$(cat "$LOCKDIR/start-utc" 2>/dev/null)"
  if _holder_is_alive "$pid" "$start"; then
    return 1   # live, identity-confirmed holder -- never reclaim
  fi
  # The owner may have released the lock and exited after its pid was read, and
  # another session taken it: delete only the lock that was judged.
  [ "$(cat "$pidfile" 2>/dev/null)" = "$pid" ] || return 1
  rm -rf "$LOCKDIR" 2>/dev/null
  [ ! -d "$LOCKDIR" ]
}

LOCK_HELD=0
_release_lock() {
  if [ "$LOCK_HELD" -eq 1 ]; then
    # Ours, or our pid was never written: a lock another session took over is not ours to delete.
    case "$(cat "$LOCKDIR/pid" 2>/dev/null)" in "$$" | "") rm -rf "$LOCKDIR" 2>/dev/null ;; esac
    LOCK_HELD=0
  fi
}
trap '_release_reclaim; _release_lock' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

SECONDS=0   # real elapsed time: a zero or invalid poll interval must still reach the bound
while true; do
  if mkdir "$LOCKDIR" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCKDIR/pid" 2>/dev/null
    printf '%s\n' "$_my_start" > "$LOCKDIR/start-utc" 2>/dev/null
    LOCK_HELD=1
    # A hook before 1.2.34 finds no "start" here and takes the lock once the folder's mtime is
    # LOCK_STALE_METADATA_SEC old, live holder or not. A future mtime holds it off past the 600 s after which
    # Claude Code kills a hook; the cost is that it needs 20 min, not 5, to reclaim the lock of a killed one.
    TZ=UTC0 touch -c -t "$(TZ=UTC0 date -v+15M +%Y%m%d%H%M 2>/dev/null || TZ=UTC0 date -d '+15 min' +%Y%m%d%H%M 2>/dev/null)" "$LOCKDIR" 2>/dev/null
    break
  fi
  _try_reclaim_stale_lock && continue
  awk -v w="$SECONDS" -v m="$LOCK_WAIT_MAX" 'BEGIN{exit !(w>=m+0)}' && {
    _pid="$(cat "$LOCKDIR/pid" 2>/dev/null)"
    write_marker "lock wait timed out after ${LOCK_WAIT_MAX}s (could not take $LOCKDIR, recorded pid ${_pid:-none}; if no session is using it, delete that folder) -- this session's memory changes were not committed this turn; will retry next Stop."
    exit 0
  }
  sleep "$LOCK_POLL_INTERVAL" 2>/dev/null || sleep 0.2
done

# --- Everything below runs with the lock held; _release_lock (trap) frees
# it on any exit path, normal or signaled. ---

# Dirty check first (cheap) — skip the add/commit round-trip when clean.
# One `git status --porcelain` covers unstaged, staged, and untracked in a
# single call (same three states the old diff/diff-cached/ls-files trio
# checked separately). -unormal pins untracked-file reporting on regardless
# of any status.showUntrackedFiles=no set globally or in this repo — the old
# `ls-files --others` path always reported untracked files, so silently
# deferring to that config here would turn this hook into a no-op for new
# memory files on a machine with that setting.
#
# Scoped to '*.md' rather than '.' (repo convention is "stage by explicit
# name, never -A") — this directory's entire designed content is memory .md
# files the assistant writes, so the glob covers everything the hook is
# meant to commit (verified: git's glob pathspec recurses into subdirs like
# _archive/, and also stages deletions of tracked .md files, not just adds).
# A non-.md file dropped here by hand for the user's own reference is never
# swept in.
_dirty=1
if [ -z "$(git -C "$MEMDIR" status --porcelain -unormal -- '*.md' 2>/dev/null)" ]; then
  _dirty=0
fi

if [ "$_dirty" -eq 1 ]; then
  # H6 (harness gap-audit, 2026-09-20): both git calls used to redirect
  # stderr and never check an exit code -- any commit precondition failing
  # (missing user.name, GPG signing unavailable) silently stopped
  # versioning the memory store forever, with no signal until someone
  # happened to check by hand. Now writes a per-attempt marker
  # memory-health-nudge.sh surfaces at next SessionStart.
  ADD_ERR=$(git -C "$MEMDIR" add -- '*.md' 2>&1)
  ADD_RC=$?
  if [ "$ADD_RC" -ne 0 ]; then
    write_marker "git add failed (exit $ADD_RC): $ADD_ERR"
    exit 0
  fi

  COMMIT_ERR=$(git -C "$MEMDIR" commit -m "auto-snapshot $(date -u +%Y-%m-%dT%H:%M:%SZ)" --quiet 2>&1)
  COMMIT_RC=$?
  if [ "$COMMIT_RC" -ne 0 ]; then
    write_marker "git commit failed (exit $COMMIT_RC): $COMMIT_ERR"
    exit 0
  fi
fi

# Success (clean tree, or a commit just landed): sweep every marker
# strictly older than THIS attempt's own acquisition time -- a
# provably-superseded failure from before this attempt even started. Never
# touches a marker timestamped at or after this attempt's own acquisition,
# which is exactly what protects a concurrent waiter's still-in-flight
# diagnostic (it falls inside or after this attempt's held-lock window) --
# ordering alone does it, with no separate identity check needed. Never
# touches this attempt's own $MYMARKER by name (there isn't one on the
# success path, since it's only written on a failure/timeout above).
shopt -s nullglob
for _m in "$HOME"/.claude/state/memory-audit-commit-fail-"$ENC"-*; do
  # The glob also matches a longer ENC's markers (proj vs proj-v2); only a
  # pure-digit tail (the pid) is this store's. Same acceptance as the nudge.
  [[ "${_m##*/memory-audit-commit-fail-"$ENC"-}" =~ ^[0-9]+$ ]] || continue
  _ts_line="$(head -1 "$_m" 2>/dev/null)"
  _ts="${_ts_line#acquisition_ts=}"
  if [[ "$_ts" =~ ^[0-9]+(\.[0-9]+)?$ ]] \
     && awk -v a="$_ts" -v b="$ACQUIRE_TS" 'BEGIN{exit !(a<b)}'; then
    rm -f "$_m" 2>/dev/null
  fi
done
shopt -u nullglob

exit 0
