#!/usr/bin/env bash
# test-merge-pr.sh — GH #450: scripts/merge-pr.sh brings a develop PR up to date, cuts its version and
# merges it pinned with --match-head-commit. PRs no longer bump the version (2026-10-25: every peer merge
# re-conflicted every open PR on the two manifest lines): the script merges origin/develop into the PR
# branch, writes develop's version + 1, runs the full gauntlet on that exact tree (GH #735: before the push,
# which now only lints) and pushes it from the caller's checkout, all under a per-user merge lock. It also needs a last "Fresh-context
# review: MERGE @ <sha>" comment whose <sha> is the head or an ancestor followed only by develop merges
# and manifest-only commits (#569-#576 and #611 merged with FIX FIRST reviews open).
# Real git: each case builds a bare origin, a seed clone that plays the peers, and a work clone on the
# PR branch whose pre-push hook and committed scripts/run-gauntlet.sh are recorders. Only gh and uptime
# are stubbed; never touches GitHub.
set -uo pipefail
unset GAUNTLET_PROGRESS  # a value exported by the caller would change what the rows below see
HERE="$(cd -P "$(dirname "$0")" && pwd)"
. "$HERE/../../scripts/_lib/tmp-delete.sh"
SCRIPT="$HERE/../../scripts/merge-pr.sh"
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }
safe_tmp_delete() { [ -n "${1:-}" ] && tmp_delete "$1"; return 0; }

# The fixture's git must not read the operator's config (hooks, signing) or a caller's lock state.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset GAUNTLET_LOCK_DIR MH_GAUNTLET_LOCK_OWNER GIT_SSH_COMMAND
# run() reads these as overrides; an ambient empty one would send rows to the real logs in ~/.cache/mh.
unset TIME_LOG MISS_LOG LOCK_DIR
# `git -c` from an outer push (git -c core.sshCommand=... push) reaches the fixture through these.
unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
# A git hook exports GIT_DIR; the fixture's git commits and pushes would then target the real repo.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE

echo "=== merge-pr.sh syncs, cuts the version, pushes and merges (GH #450) ==="

T=$(mktemp -d)
if [ -z "$T" ]; then echo "mktemp -d failed" >&2; exit 1; fi
STUB="$T/stub"
mkdir -p "$STUB/hooks"

# gh: the PR is #451 on feat/x; its head is whatever origin's feat/x holds (STUB_ORIGIN), like GitHub.
#   `pr view --json headRefOid,baseRefName,headRefName` prints "<head> STUB_BASE feat/x" (nothing when
#   STUB_EMPTY is set); `--json baseRefName` prints STUB_BASE2, else STUB_BASE, else develop (the re-read
#   just before the merge); `pr merge` refuses unless --match-head-commit equals origin's feat/x, or when
#   STUB_MERGE_REFUSE is set; `api --paginate .../comments` applies the script's own --jq to
#   STUB_COMMENTS_JSON (STUB_COMMENTS_JSON2 from the second read on; STUB_API_FAIL fails it).
#   `api --method POST .../statuses/<sha>` (the mh/gauntlet status, GH #742) fails when STUB_STATUS_FAIL is
#   set, and with a 422 when origin lacks <sha> (GitHub's answer to a status posted before the push).
cat >"$STUB/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG"
tip() { git --git-dir="$STUB_ORIGIN" rev-parse refs/heads/feat/x; }
case "$*" in
  *"pr comment"*)  # GH #891: the --skip-replay reason, posted before the merge
    [ -z "${STUB_COMMENT_FAIL:-}" ] || { echo "HTTP 502" >&2; exit 1; }
    prev=""; for a in "$@"; do [ "$prev" = "--body" ] && printf '%s\n' "$a" >>"$STUB_DIR/comment.posted"; prev="$a"; done ;;
  *"issue create"*)  # GH #891: the follow-up issue to run the replay on develop
    [ -z "${STUB_ISSUE_FAIL:-}" ] || { echo "HTTP 502" >&2; exit 1; }
    prev=""; for a in "$@"; do [ "$prev" = "--body" ] && printf '%s\n' "$a" >>"$STUB_DIR/issue.posted"; prev="$a"; done
    echo "https://github.com/o/r/issues/999" ;;
  *"pr merge"*)
    want=""; prev=""
    for a in "$@"; do [ "$prev" = "--match-head-commit" ] && want="$a"; prev="$a"; done
    [ -z "${STUB_MERGE_REFUSE:-}" ] && [ "$want" = "$(tip)" ] || { echo "head branch was modified" >&2; exit 1; }
    exit 0 ;;
  *headRefOid,baseRefName,headRefName*) [ -n "${STUB_EMPTY:-}" ] || echo "$(tip) ${STUB_BASE:-develop} feat/x ${STUB_CROSS-false}" ;;
  *"--json headRefOid "*) tip ;;
  *baseRefName*) echo "${STUB_BASE2:-${STUB_BASE:-develop}}" ;;
  *mergeCommit*) echo "mergesha000" ;;
  *"api --paginate"*comments*)
    [ -z "${STUB_API_FAIL:-}" ] || { echo "HTTP 502" >&2; exit 1; }
    n=0; [ ! -f "$STUB_DIR/api" ] || n=$(cat "$STUB_DIR/api"); n=$((n + 1)); echo "$n" >"$STUB_DIR/api"
    json="$STUB_COMMENTS_JSON"; if [ "$n" -gt 1 ]; then json="${STUB_COMMENTS_JSON2-$STUB_COMMENTS_JSON}"; fi
    q=""; prev=""; for a in "$@"; do [ "$prev" = "--jq" ] && q="$a"; prev="$a"; done
    printf '%s' "$json" | jq -r "$q" ;;
  *"/statuses/"*)
    [ -z "${STUB_STATUS_FAIL:-}" ] || { echo "HTTP 403" >&2; exit 1; }
    for a in "$@"; do case "$a" in */statuses/*) sha=${a##*/} ;; esac; done
    git --git-dir="$STUB_ORIGIN" cat-file -e "$sha^{commit}" 2>/dev/null ||
      { echo "HTTP 422: No commit found for SHA: $sha" >&2; exit 1; } ;;
  *) exit 2 ;;
esac
EOF
# uptime runs in the work clone after the lock is taken; STUB_DIRTY_DURING has it leave a stray file
# there, as a caller still editing the checkout during the wait would.
cat >"$STUB/uptime" <<'EOF'
#!/usr/bin/env bash
[ -z "${STUB_DIRTY_DURING:-}" ] || echo stray >stray.txt
[ -z "${STUB_UPTIME_SLEEP:-}" ] || sleep "$STUB_UPTIME_SLEEP"  # a slow uptime: time passes in the load wait
echo "10:00  up 1 day, 2 users, load averages: $STUB_LOAD 2.00 2.00"
EOF
# A pre-commit hook that fails when STUB_PRECOMMIT_FAIL is set (a red lint on the sync or bump commit).
# With STUB_PRECOMMIT_PEER set, its first call lands a peer merge on origin's develop and fetches it, as
# another worktree's `git fetch` moves the shared origin/develop ref while the script runs (2026-10-26).
cat >"$STUB/hooks/pre-commit" <<'EOF'
#!/usr/bin/env bash
[ -z "${STUB_PRECOMMIT_FAIL:-}" ] || { echo "pre-commit: red" >&2; exit 1; }
if [ -n "${STUB_PRECOMMIT_PEER:-}" ] && [ ! -f "$STUB_DIR/precommit-peer.done" ]; then
  : >"$STUB_DIR/precommit-peer.done"
  (unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; bash "$STUB_PEER")
  git fetch -q origin
fi
exit 0
EOF
# The work clone's pre-push hook stands in for the fast lint: it counts pushes, records the SSH command,
# and fails when STUB_PREPUSH_FAIL is set.
cat >"$STUB/hooks/pre-push" <<'EOF'
#!/usr/bin/env bash
n=0; [ ! -f "$STUB_DIR/prepush.n" ] || n=$(cat "$STUB_DIR/prepush.n"); n=$((n + 1)); echo "$n" >"$STUB_DIR/prepush.n"
echo "ssh=${GIT_SSH_COMMAND-}" >>"$STUB_DIR/prepush.log"
[ -z "${STUB_PREPUSH_FAIL:-}" ] || { echo "lint: red" >&2; exit 1; }
exit 0
EOF
# The fixture's committed scripts/run-gauntlet.sh stands in for the full gauntlet, which merge-pr.sh runs
# from the checkout it merges: it records the tree it ran on, what origin's feat/x held then (the push
# must come after it), and the locks it ran under; fails when STUB_GAUNTLET_FAIL is set; edits the tree
# with STUB_GAUNTLET_DIRTY; commits during the run with STUB_GAUNTLET_COMMIT; and on its first call with STUB_GAUNTLET_PEER set lands a peer merge on
# origin's develop (develop moving while the gauntlet runs).
cat >"$STUB/run-gauntlet.sh" <<'EOF'
#!/usr/bin/env bash
n=0; [ ! -f "$STUB_DIR/gauntlet.n" ] || n=$(cat "$STUB_DIR/gauntlet.n"); n=$((n + 1)); echo "$n" >"$STUB_DIR/gauntlet.n"
{
  echo "head=$(git rev-parse HEAD)"
  echo "dirty=$(git status --porcelain | tr '\n' ' ')"
  echo "origin=$(git ls-remote origin refs/heads/feat/x | cut -f1)"
  echo "lockdir=${GAUNTLET_LOCK_DIR-} lockpid=$(cat "${GAUNTLET_LOCK_DIR-}/pid" 2>/dev/null)"
  if [ -d "$MERGE_PR_LOCK_DIR" ]; then echo "mergelock=held"; else echo "mergelock=free"; fi
  echo "shard=${GAUNTLET_SHARD-}"
  echo "progress=${GAUNTLET_PROGRESS-unset}"
  echo "failfile=${GAUNTLET_FAILING_FILE-}"
} >>"$STUB_DIR/gauntlet.log"
if [ -n "${STUB_GAUNTLET_FAIL:-}" ]; then
  echo "gauntlet: red" >&2
  # STUB_BIG: ~1.3 MB of failing output first, more than one argv string may carry (GH #749).
  [ -z "${STUB_BIG:-}" ] || { head -c 1300000 /dev/zero | tr '\0' x | fold -w 100; echo; } >&2
  [ -z "${STUB_FAILING:-}" ] || echo "failing: $STUB_FAILING" >&2
  # The real run-gauntlet.sh also writes that line to GAUNTLET_FAILING_FILE (GH #158); the stub keeps the contract.
  { [ -z "${STUB_FAILING:-}" ] || [ -z "${GAUNTLET_FAILING_FILE:-}" ]; } || echo "failing: $STUB_FAILING" >"$GAUNTLET_FAILING_FILE"
  exit 1
fi
# STUB_STALE: a green run that still leaves a failing: line in the file (a stale one); the row must ignore it.
{ [ -z "${STUB_STALE:-}" ] || [ -z "${GAUNTLET_FAILING_FILE:-}" ]; } || echo "failing: tests/stale.sh" >"$GAUNTLET_FAILING_FILE"
[ -z "${STUB_GAUNTLET_DIRTY:-}" ] || echo edit >>b.txt
[ -z "${STUB_GAUNTLET_COMMIT:-}" ] || git commit -q --allow-empty -m "made during the gauntlet"
if [ -n "${STUB_GAUNTLET_PEER:-}" ] && [ "$n" -eq 1 ]; then
  (unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; bash "$STUB_PEER")
fi
exit 0
EOF
# The peer that lands during the gauntlet (STUB_PREPUSH_PEER): one develop commit with the next version,
# made in the seed clone (STUB_SEED).
cat >"$STUB/peer.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$STUB_SEED"
git checkout -q develop
git pull -q origin develop
v=$(awk -F'"' '/"version"/ && !s { print $4; s = 1 }' .claude-plugin/plugin.json)
n=$(echo "$v" | awk -F. '{ print $1 "." $2 "." $3 + 1 }')
for f in .claude-plugin/plugin.json .claude-plugin/marketplace.json; do
  new=$(awk -v v="$v" -v n="$n" '{ i = index($0, "\"version\": \"" v "\""); if (i) $0 = substr($0, 1, i - 1) "\"version\": \"" n "\"" substr($0, i + 13 + length(v)) } { print }' "$f")
  printf '%s\n' "$new" >"$f"
done
echo peer >>c.txt
git commit -qam peer-during-gauntlet
git push -q origin develop
EOF
chmod +x "$STUB/gh" "$STUB/uptime" "$STUB/hooks/pre-push" "$STUB/hooks/pre-commit"
# NOGH: $STUB and PATH without any gh, for --verify in a session that has none (a cloud session).
NOGH="$T/nogh"; mkdir -p "$NOGH"
IFS=: read -r -a path_dirs <<<"$STUB:$PATH"
for d in "${path_dirs[@]}"; do
  for f in "$d"/*; do
    b=${f##*/}
    [ "$b" != gh ] && [ -x "$f" ] && [ ! -e "$NOGH/$b" ] && ln -s "$f" "$NOGH/$b"
  done
done

PLUGIN=.claude-plugin/plugin.json
MARKET=.claude-plugin/marketplace.json
# write_manifests <dir> <plugin version> <marketplace version> <marketplace description>; the
# description sits on the line after the version, so a version conflict takes it into the same hunk.
# With NOMH set, marketplace.json is the repo's real one since PR #1065: no mh entry, no version
# anywhere in it (the <marketplace version> is ignored), only another plugin's entry with the description.
write_manifests() {
  mkdir -p "$1/.claude-plugin"
  printf '{\n  "name": "mh",\n  "version": "%s"\n}\n' "$2" >"$1/$PLUGIN"
  if [ -n "${NOMH:-}" ]; then
    printf '{\n  "name": "wasikarn",\n  "plugins": [\n    {\n      "name": "jira-acli",\n      "description": "%s"\n    }\n  ]\n}\n' "$4" >"$1/$MARKET"
    return
  fi
  printf '{\n  "name": "wasikarn",\n  "plugins": [\n    {\n      "name": "mh",\n      "version": "%s",\n      "description": "%s"\n    }\n  ]\n}\n' "$3" "$4" >"$1/$MARKET"
}
ver_of() { awk -F'"' '/"version"/ && !seen { print $4; seen = 1 }' "$1"; }
desc_of() { awk -F'"' '/"description"/ { print $4 }' "$1"; }

# setup [base version]: a fresh origin whose develop holds both manifests and a.txt b.txt c.txt, and a
# feat/x branch with one feature commit ($FEATURE). Sets F, the case's fixture dir.
setup() {
  local v="${1:-1.1.1}"
  F=$(mktemp -d "$T/case.XXXXXX")
  git init -q --bare -b develop "$F/origin.git"
  git clone -q "$F/origin.git" "$F/seed" 2>/dev/null
  git -C "$F/seed" checkout -q -b develop
  write_manifests "$F/seed" "$v" "$v" "base desc"
  printf 'a\n' >"$F/seed/a.txt"; printf 'b\n' >"$F/seed/b.txt"; printf 'c\n' >"$F/seed/c.txt"
  mkdir -p "$F/seed/scripts"; cp "$STUB/run-gauntlet.sh" "$F/seed/scripts/run-gauntlet.sh"
  git -C "$F/seed" add -- "$PLUGIN" "$MARKET" a.txt b.txt c.txt scripts/run-gauntlet.sh
  git -C "$F/seed" commit -qm base
  git -C "$F/seed" push -q origin develop
  git -C "$F/seed" checkout -q -b feat/x
  printf 'feature\n' >>"$F/seed/b.txt"
  git -C "$F/seed" commit -qam feature
  git -C "$F/seed" push -q origin feat/x
  FEATURE=$(git -C "$F/seed" rev-parse HEAD)
  git -C "$F/seed" checkout -q develop
}
# on <branch> <message> <command...>: run a change in the seed clone on <branch>, commit it, push it.
on() {
  local b=$1 m=$2; shift 2
  git -C "$F/seed" checkout -q "$b"
  (cd "$F/seed" && "$@")
  git -C "$F/seed" commit -qam "$m"
  git -C "$F/seed" push -q origin "$b"
  git -C "$F/seed" checkout -q develop
}
set_ver() { write_manifests . "$1" "${2:-$1}" "$(desc_of "$MARKET")"; }
set_desc() { write_manifests . "$(ver_of "$PLUGIN")" "$(ver_of "$MARKET")" "$1"; }
append() { printf '%s\n' "$2" >>"$1"; }
# add_hooks: give plugin.json an inline "hooks" entry, an edit to what runs that only a version-only
# exemption would wave through.
add_hooks() { printf '{\n  "name": "mh",\n  "version": "%s",\n  "hooks": "./evil.json"\n}\n' "$(ver_of "$PLUGIN")" >"$PLUGIN"; }
# work: the PR's own checkout, on feat/x, with the recording pre-push hook.
work() {
  git clone -q -b feat/x "$F/origin.git" "$F/work"
  git -C "$F/work" config core.hooksPath "$STUB/hooks"
}
remote_tip() { git --git-dir="$F/origin.git" rev-parse "refs/heads/$1"; }
# verdict <text>: one PR comment whose body carries the line "## Fresh-context review: <text>".
verdict() { jq -nc --arg v "$1" '[{created_at: "2026-10-25T00:00:00Z", author_association: "OWNER", body: ("Some text.\n## Fresh-context review: " + $v + "\nmore")}]'; }
comments() { jq -sc 'add' <<<"$*"; }

# run: merge-pr.sh 451 from the work clone; sets out, rc. The default review is MERGE @ origin's feat/x.
# Extra stub env (STUB_BASE, STUB_BASE2, STUB_EMPTY, STUB_LOAD, STUB_COMMENTS_JSON2, STUB_API_FAIL,
# STUB_MERGE_REFUSE, STUB_PREPUSH_FAIL, STUB_GAUNTLET_FAIL, STUB_GAUNTLET_DIRTY, STUB_GAUNTLET_PEER) comes
# from the caller's environment. The gauntlet lock and the pass cache live in the case dir; PASS_CACHE
# sets GAUNTLET_PASS_CACHE (default 1: the gauntlet's own test layer exports 0).
run() {
  [ -d "$F/work" ] || work
  : >"$F/calls.log"
  out=$(cd "$F/work" && PATH="$STUB:$PATH" STUB_LOG="$F/calls.log" STUB_DIR="$F" \
    STUB_ORIGIN="$F/origin.git" STUB_PEER="$STUB/peer.sh" STUB_SEED="$F/seed" STUB_LOAD="${STUB_LOAD:-1.50}" \
    STUB_COMMENTS_JSON="${STUB_COMMENTS_JSON-$(verdict "MERGE @ $(remote_tip feat/x)")}" \
    MERGE_PR_LOAD_WAIT_SECS=0 MERGE_PR_LOAD_MAX="${LOAD_MAX-4}" MERGE_PR_LOCK_DIR="${LOCK_DIR-$F/merge.lock}" MERGE_PR_LOCK_WAIT_SECS=0 \
    GAUNTLET_LOCK_DIR="$F/gauntlet.lock" GAUNTLET_PASS_DIR="$F/pass" GAUNTLET_PASS_CACHE="${PASS_CACHE-1}" \
    GAUNTLET_MISS_LOG="${MISS_LOG-$F/miss.jsonl}" GAUNTLET_TIME_LOG="${TIME_LOG-$F/time.jsonl}" \
    GAUNTLET_SHARD="${SHARD-}" GATE_REPLAY_RECORD_DIR="$F/replay" \
    bash "$SCRIPT" 451 ${SKIP_REASON+--skip-replay "$SKIP_REASON"} 2>>"${ERRFILE:-/dev/stdout}")
  rc=$?
}
merged() { /usr/bin/grep -q '^gh pr merge' "$F/calls.log"; }
pushes() { if [ -f "$F/prepush.n" ]; then cat "$F/prepush.n"; else echo 0; fi; }
gauntlets() { if [ -f "$F/gauntlet.n" ]; then cat "$F/gauntlet.n"; else echo 0; fi; }
w() { git -C "$F/work" "$@"; }

# merges <label>: the last run() exited 0, merged pinned to origin's feat/x, which is the local HEAD,
# printed the merge sha last, freed the lock, and left the checkout clean with no open merge.
merges() {
  local tip; tip=$(remote_tip feat/x)
  if [ "$rc" -eq 0 ]; then ok "$1 exits 0"; else bad "$1 rc=$rc: $out"; fi
  if /usr/bin/grep -q "^gh pr merge 451 --merge --match-head-commit $tip\$" "$F/calls.log"; then
    ok "$1 merges pinned to origin's head"
  else bad "$1 merge not pinned to $tip: $(cat "$F/calls.log")"; fi
  if [ "$(w rev-parse HEAD)" = "$tip" ]; then ok "$1 pushed the local HEAD"; else bad "$1 local HEAD is not origin's feat/x"; fi
  if [ "$(printf '%s\n' "$out" | tail -n 1)" = "mergesha000" ]; then ok "$1 prints the merge sha last"; else bad "$1 last line: <$out>"; fi
  if [ ! -d "$F/merge.lock" ]; then ok "$1 frees the merge lock"; else bad "$1 left the merge lock behind"; fi
  if [ -z "$(w status --porcelain)" ] && ! w rev-parse -q --verify MERGE_HEAD >/dev/null; then
    ok "$1 leaves the checkout clean"
  else bad "$1 left the checkout dirty: $(w status --porcelain)"; fi
}
# refuses <label> <message-pattern>: the last run() exited non-zero, never reached gh pr merge, said why,
# freed the lock, and left no open merge or edited manifest behind.
refuses() {
  if [ "$rc" -ne 0 ]; then ok "$1 exits non-zero (rc=$rc)"; else bad "$1 exited 0"; fi
  if merged; then bad "$1 still reached gh pr merge"; else ok "$1 never calls gh pr merge"; fi
  if /usr/bin/grep -q -- "$2" <<<"$out"; then ok "$1 message matches '$2'"; else bad "$1: no '$2' in: $out"; fi
  if [ ! -d "$F/merge.lock" ]; then ok "$1 frees the merge lock"; else bad "$1 left the merge lock behind"; fi
  if [ -z "$(w status --porcelain)" ] && ! w rev-parse -q --verify MERGE_HEAD >/dev/null; then
    ok "$1 leaves the checkout clean"
  else bad "$1 left the checkout dirty: $(w status --porcelain)"; fi
}
# untouched <label>: the refusal wrote nothing: HEAD is still the PR head, and no gauntlet or push ran.
untouched() {
  if [ "$(w rev-parse HEAD)" = "$(remote_tip feat/x)" ] && [ "$(pushes)" = 0 ] && [ "$(gauntlets)" = 0 ]; then
    ok "$1 commits and pushes nothing"
  else bad "$1 changed the branch (HEAD $(w rev-parse HEAD), $(gauntlets) gauntlets, $(pushes) pushes)"; fi
}

# 1. behind develop, PR never touched the version: one merge commit that syncs and bumps develop + 1, the
#    full gauntlet on it under the gauntlet lock before the push, then the push and the merge.
setup; on develop "peer 1.1.2" set_ver 1.1.2
run
merges "behind PR"
# plugin.json is mh's only version since PR #1065; an mh version left in marketplace.json is not written.
if [ "$(ver_of "$F/work/$PLUGIN") $(ver_of "$F/work/$MARKET")" = "1.1.3 1.1.2" ]; then ok "plugin.json cut to develop + 1, marketplace.json left as merged"; else bad "versions: $(ver_of "$F/work/$PLUGIN") $(ver_of "$F/work/$MARKET")"; fi
if [ "$(w log -1 --format=%s)" = "Merge origin/develop into feat/x; bump mh to 1.1.3" ] && [ "$(w rev-list --count --merges "$FEATURE..HEAD")" = 1 ] && [ "$(w rev-list --count "$FEATURE..HEAD")" = 2 ]; then
  ok "sync and bump are one merge commit"
else bad "commit shape: $(w log --oneline "$FEATURE..HEAD")"; fi
if [ "$(gauntlets)" = 1 ] && /usr/bin/grep -qx "head=$(remote_tip feat/x)" "$F/gauntlet.log" && /usr/bin/grep -qx "dirty=" "$F/gauntlet.log"; then
  ok "the full gauntlet ran once, on the clean tree that merges"
else bad "gauntlet saw: $(cat "$F/gauntlet.log" 2>&1)"; fi
if /usr/bin/grep -qx "origin=$FEATURE" "$F/gauntlet.log" && [ "$(pushes)" = 1 ]; then ok "the gauntlet ran before the push"; else bad "gauntlet vs push: $(cat "$F/gauntlet.log" 2>&1)"; fi
if /usr/bin/grep -qE "^lockdir=$F/gauntlet.lock lockpid=[0-9]+\$" "$F/gauntlet.log"; then ok "the gauntlet runs under the gauntlet lock, not the merge lock's dir"; else bad "gauntlet lock: $(cat "$F/gauntlet.log")"; fi
if [ ! -e "$F/gauntlet.lock" ]; then ok "the gauntlet lock is released after the run"; else bad "gauntlet lock left behind"; fi
if /usr/bin/grep -qx "mergelock=held" "$F/gauntlet.log"; then ok "the merge lock is held while the gauntlet runs"; else bad "merge lock during the gauntlet: $(cat "$F/gauntlet.log")"; fi
if /usr/bin/grep -qx "ssh=ssh -o ServerAliveInterval=10 -o ServerAliveCountMax=30" "$F/prepush.log"; then ok "the push keeps its SSH keepalive"; else bad "push ssh: $(cat "$F/prepush.log")"; fi
if [ ! -d "$F/pass" ]; then ok "merge-pr.sh writes no pass cache entry itself (run-gauntlet.sh does)"; else bad "pass dir: $(ls "$F/pass")"; fi
if w merge-base --is-ancestor "$(remote_tip develop)" HEAD; then ok "the merged head contains origin/develop"; else bad "head misses develop"; fi

# 2. up to date with develop, same version: a plain bump commit on the PR head.
setup
run
merges "up-to-date PR"
if [ "$(w log -1 --format=%s)" = "chore: bump mh to 1.1.2" ] && [ "$(w rev-parse HEAD^)" = "$FEATURE" ]; then
  ok "a plain bump commit on the PR head"
else bad "commit shape: $(w log --oneline -3)"; fi

# 3. an older PR already above develop and up to date: no commit and no push, but the script runs the
#    full gauntlet on that head (its author's push only linted it), then merges.
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
before=$(remote_tip feat/x)
run
merges "self-bumped PR"
if [ "$(remote_tip feat/x)" = "$before" ]; then ok "a head above develop is kept (1.1.100 over 1.1.99)"; else bad "self-bumped PR was rewritten"; fi
if [ "$(gauntlets)" = 1 ] && [ "$(pushes)" = 0 ] && /usr/bin/grep -qx "head=$before" "$F/gauntlet.log"; then ok "the gauntlet runs on a head the script did not push"; else bad "no gauntlet on an unpushed head: $(gauntlets) gauntlets, $(pushes) pushes"; fi
# ...and refuses when that gauntlet is red.
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 run
refuses "red gauntlet on an unpushed head" "the gauntlet failed on"
# 3a. GH #735 pass cache: a pass recorded for the head's tree skips the run and says so; the merge goes on.
#     GAUNTLET_PASS_CACHE=0 runs it anyway.
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")"
run
merges "cached pass"
if [ "$(gauntlets)" = 0 ] && /usr/bin/grep -q "already passed on tree" <<<"$out"; then ok "a cached pass for the tree skips the gauntlet and says so"; else bad "cache hit: $(gauntlets) gauntlets: $out"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")"
PASS_CACHE=0 run
merges "cache opted out"
if [ "$(gauntlets)" = 1 ]; then ok "GAUNTLET_PASS_CACHE=0 runs the gauntlet despite a cached pass"; else bad "opt-out: $(gauntlets) gauntlets"; fi
# A pass cached for another tree (the head before the sync commit) does not cover the merged tree.
setup
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$FEATURE^{tree}")"
run
merges "cache for another tree"
if [ "$(gauntlets)" = 1 ]; then ok "a pass for the pre-sync tree does not skip the gauntlet on the merged tree"; else bad "stale cache: $(gauntlets) gauntlets"; fi

# 3b. GH #749: each merge-time gauntlet run appends one miss-log row: the plan scripts/gauntlet-plan.sh
#     gives the change against develop (from the checkout's own rules), the gauntlet's failing: files, and
#     miss = a failing file outside the plan's tests below full. A cached pass ran nothing: no row. A log
#     that cannot be written never stops the merge. GAUNTLET_MISS_LOG keeps every case off ~/.cache/mh.
# rules_on_develop: develop gains a rules file mapping b.txt (the feature's file) to medium + tests/b.sh.
rules_on_develop() {
  git -C "$F/seed" checkout -q develop
  mkdir -p "$F/seed/tests"; echo t >"$F/seed/tests/b.sh"; echo t >"$F/seed/tests/other.sh"
  printf 'b.txt medium tests/b.sh\n.claude-plugin/* medium\n' >"$F/seed/scripts/gauntlet-rules.txt"
  git -C "$F/seed" add scripts/gauntlet-rules.txt tests/b.sh tests/other.sh
  git -C "$F/seed" commit -qm rules
  git -C "$F/seed" push -q origin develop
}
rows() { if [ -f "$F/miss.jsonl" ]; then wc -l <"$F/miss.jsonl" | tr -d ' '; else echo 0; fi; }
row() { jq -c "$1" "$F/miss.jsonl"; }
setup; rules_on_develop
STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/other.sh" run
refuses "red gauntlet, failing outside the plan" "the gauntlet failed on"
if [ "$(rows)" = 1 ] && [ "$(row '[.pr, .head, .level, .selected, .failing, .miss]')" = "[\"451\",\"$(w rev-parse HEAD)\",\"medium\",[\"tests/b.sh\"],[\"tests/other.sh\"],true]" ]; then
  ok "a red run writes one row with miss=true when a failing file is outside the medium plan"
else bad "miss row ($(rows) rows): $(cat "$F/miss.jsonl" 2>&1)"; fi
# A red run's output can pass 1 MB: one argv string that size fails to exec (macOS ARG_MAX is 1 MB in all,
# Linux caps one argument at 128 KB), so the row must not ride in argv.
setup; rules_on_develop
STUB_BIG=1 STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/other.sh" run
if [ "$(rows)" = 1 ] && [ "$(row '[.failing, .miss]')" = '[["tests/other.sh"],true]' ]; then ok "a red run with over 1 MB of output still writes its row"
else bad "big-output row ($(rows) rows): $(printf '%s\n' "$out" | /usr/bin/grep -v '^x*$' | tail -n 5)"; fi
# stderr as a regular file: the copy of the gauntlet's output must append to it, not reopen it truncated
# (`tee /dev/stderr` does on Linux, wiping what merge-pr.sh printed before the gauntlet).
setup; rules_on_develop
echo "before merge-pr" >"$F/err.log"
ERRFILE="$F/err.log" STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/other.sh" run
if [ "$(head -n 1 "$F/err.log")" = "before merge-pr" ] && /usr/bin/grep -q '^merge-pr: running the full gauntlet on' "$F/err.log" \
   && /usr/bin/grep -q '^failing: tests/other.sh' "$F/err.log" && /usr/bin/grep -q 'the gauntlet failed on' "$F/err.log"; then
  ok "a regular-file stderr keeps what was there before, the gauntlet's output and the verdict"
else bad "stderr file: $(head -c 300 "$F/err.log" | od -c | head -n 3)"; fi
setup; rules_on_develop
STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/b.sh" run
if [ "$(rows)" = 1 ] && [ "$(row '[.failing, .miss]')" = '[["tests/b.sh"],false]' ]; then ok "a failing file inside the plan gives miss=false"
else bad "in-plan row: $(cat "$F/miss.jsonl" 2>&1)"; fi
setup; rules_on_develop
run
merges "green run with a miss log"
if [ "$(rows)" = 1 ] && [ "$(row '[.level, .failing, .miss]')" = '["medium",[],false]' ]; then ok "a green run writes one row, nothing failing, no miss"
else bad "green row: $(cat "$F/miss.jsonl" 2>&1)"; fi
setup
STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/other.sh" run
if [ "$(rows)" = 0 ] && /usr/bin/grep -q 'gauntlet-plan.sh failed' <<<"$out" && /usr/bin/grep -q 'the gauntlet failed on' <<<"$out"; then
  ok "no rules file: no row, a note, and the run's own verdict stands"
else bad "no-rules row: $(rows) rows: $out"; fi
setup 1.1.99; rules_on_develop; on feat/x "self-bump" set_ver 1.1.100
git -C "$F/seed" checkout -q feat/x; git -C "$F/seed" pull -q --no-rebase --no-edit origin develop; git -C "$F/seed" push -q origin feat/x; git -C "$F/seed" checkout -q develop
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")"
run
if [ "$(gauntlets)" = 0 ] && [ "$(rows)" = 0 ]; then ok "a cached pass writes no row"; else bad "cached: $(gauntlets) gauntlets, $(rows) rows"; fi
setup; rules_on_develop
MISS_LOG=/dev/null/miss.jsonl run
merges "unwritable miss log"
if /usr/bin/grep -q 'could not append the miss-log row' <<<"$out"; then ok "an unwritable miss log prints a note and the merge goes on"
else bad "unwritable log: $out"; fi
# GH #930: a relative path would land in the checkout the gauntlet just ran on, which then reads as
# changed and refuses the merge; it writes no row and says so instead.
setup; rules_on_develop
MISS_LOG=miss.jsonl run
merges "relative miss log path"
if [ ! -e "$F/work/miss.jsonl" ] && /usr/bin/grep -q 'GAUNTLET_MISS_LOG must be an absolute path' <<<"$out"; then
  ok "a relative miss log path writes nothing into the checkout, prints a note, and the merge goes on"
else bad "relative miss log: $(ls "$F/work"): $out"; fi

# 3b2. timing log: every gauntlet_full call appends one JSON row to GAUNTLET_TIME_LOG with the merge-lock
#      wait, the round's load wait and the round, so a merge's time splits into lock, load and gauntlet.
#      A cached pass writes a row with null run fields; a red run's row carries its rc and the run still
#      refuses; a lock or load timeout (cases 12 and 13) writes a row naming it; an unwritable log never
#      stops the merge.
trows() { if [ -f "$F/time.jsonl" ]; then wc -l <"$F/time.jsonl" | tr -d ' '; else echo 0; fi; }
trow() { jq -c "$1" "$F/time.jsonl"; }
# isint: jq test for a whole number of seconds >= 0.
isint='(type == "number" and . >= 0 and floor == .)'
setup
run
merges "green run with a timing log"
tree=$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")
if [ "$(trows)" = 1 ] && [ "$(trow "[.who, .tree, .cached, .rc, .round, .timeout, (.time | test(\"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z\$\")), (.merge_lock_wait | $isint), (.load_wait | $isint), (.gauntlet_lock_wait | $isint), (.run_secs | $isint)]")" = "[\"merge-pr\",\"$tree\",false,0,1,null,true,true,true,true,true]" ]; then
  ok "a green run writes one timing row: its tree, rc 0, round 1, and whole-second waits"
else bad "green timing row ($(trows) rows): $(cat "$F/time.jsonl" 2>&1)"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 run
refuses "red gauntlet with a timing log" "the gauntlet failed on"
if [ "$(trows)" = 1 ] && [ "$(trow '[.cached, .rc]')" = '[false,1]' ]; then ok "a red run's row carries the gauntlet's rc 1"
else bad "red timing row: $(cat "$F/time.jsonl" 2>&1)"; fi
# GH #158: a red row names the failing test files (names only), so a flake can be told from a regression after
# the merge lane's worktree and log are gone; a green row, a red run with no failing: list, and a list holding
# anything but file-name characters all carry null, and the row stays one valid JSON line.
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/a.sh tests/b.sh" run
refuses "red gauntlet naming its failing files" "the gauntlet failed on"
if [ "$(trow '[.rc, .failing]')" = '[1,"tests/a.sh tests/b.sh"]' ]; then ok "a red row names the failing test files"
else bad "red row failing: $(cat "$F/time.jsonl" 2>&1)"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 run
refuses "red gauntlet with no failing list" "the gauntlet failed on"
if [ "$(trow '[.rc, .failing]')" = '[1,null]' ]; then ok "a red run with no failing: list writes failing null"
else bad "red row without a list: $(cat "$F/time.jsonl" 2>&1)"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING='tests/a"b.sh $(x)' run
refuses "red gauntlet with an odd failing list" "the gauntlet failed on"
if [ "$(trows)" = 1 ] && [ "$(trow '[.rc, .failing]')" = '[1,null]' ]; then ok "a failing list with quotes or shell characters is dropped, not written into the row"
else bad "red row with an odd list: $(cat "$F/time.jsonl" 2>&1)"; fi
setup
STUB_STALE=1 run
merges "green run keeps failing null"
if [ "$(trow '.failing')" = null ]; then ok "a green row has failing null, even when a stale failing: line is in the file"
else bad "green row failing: $(cat "$F/time.jsonl" 2>&1)"; fi
# The cap: 300 characters are written, 301 are dropped.
long300=$(printf 'a%.0s' $(seq 300))
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING="$long300" run
refuses "red gauntlet with a 300-character list" "the gauntlet failed on"
if [ "$(trow '.failing | length')" = 300 ]; then ok "a 300-character failing list is written whole"
else bad "300-character row: $(cat "$F/time.jsonl" 2>&1)"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING="${long300}a" run
refuses "red gauntlet with a 301-character list" "the gauntlet failed on"
if [ "$(trow '.failing | (length <= 300) and endswith(" ...") and startswith("aaaa")')" = true ]; then ok "a failing list over 300 characters is cut to 300 and ends in ' ...', not dropped"
else bad "301-character row: $(cat "$F/time.jsonl" 2>&1)"; fi
# Cut at a name boundary: many 40-character names keep whole names only.
names=$(for i in 1 2 3 4 5 6 7 8 9 10; do printf 'tests/hooks/test-gates-name-%02d-long.sh ' "$i"; done)
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING="${names% }" run
refuses "red gauntlet with many failing files" "the gauntlet failed on"
if [ "$(trow '.failing | (length <= 300) and endswith(".sh ...") and startswith("tests/hooks/test-gates-name-01-long.sh tests/")')" = true ]; then ok "a long list keeps whole names from the front and ends in ' ...'"
else bad "many-files row: $(cat "$F/time.jsonl" 2>&1)"; fi
# A cut that lands exactly after a whole name keeps that name: nine 32-character names fill 296 characters.
n32=$(printf 'a%.0s' $(seq 32)); nine=$(for i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf '%s ' "$n32"; done)
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
STUB_GAUNTLET_FAIL=1 STUB_FAILING="${nine% }" run
refuses "red gauntlet cut right after a name" "the gauntlet failed on"
if [ "$(trow '.failing | (length == 300) and (split(" ") | length == 10) and endswith(" ...")')" = true ]; then ok "a cut that lands right after a whole name keeps all nine names"
else bad "boundary row: $(cat "$F/time.jsonl" 2>&1)"; fi
# GH #158 audit: the temp file the run hands to run-gauntlet.sh is gone after a red run and after a green one
# (these guard the deletion: removing tmp_delete from the EXIT trap fails them; they were not red on the old trap).
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
mkdir -p "$F/tmp"
TMPDIR="$F/tmp" STUB_GAUNTLET_FAIL=1 STUB_FAILING="tests/a.sh" run
refuses "red gauntlet leaving no temp file" "the gauntlet failed on"
# The run handed run-gauntlet.sh a file under TMPDIR (so "none left" below is not vacuous), and it is gone after.
if /usr/bin/grep -q "^failfile=$F/tmp/gauntlet-failing\." "$F/gauntlet.log" && [ "$(find "$F/tmp" -name 'gauntlet-failing.*' | wc -l | tr -d ' ')" = 0 ]; then ok "a red run hands the gauntlet a temp file under TMPDIR and leaves none"
else bad "red run: log $(/usr/bin/grep failfile "$F/gauntlet.log"); left: $(ls -A "$F/tmp")"; fi
setup
mkdir -p "$F/tmp"
TMPDIR="$F/tmp" STUB_STALE=1 run
merges "green run leaving no temp file"
if [ "$(find "$F/tmp" -name 'gauntlet-failing.*' | wc -l | tr -d ' ')" = 0 ]; then ok "a green run leaves no failing-list temp file"
else bad "green run left: $(ls -A "$F/tmp")"; fi
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")"
run
merges "cached pass with a timing log"
if [ "$(gauntlets)" = 0 ] && [ "$(trows)" = 1 ] && [ "$(trow "[.cached, .gauntlet_lock_wait, .run_secs, .rc, .round, (.merge_lock_wait | $isint), (.load_wait | $isint)]")" = '[true,null,null,null,1,true,true]' ]; then
  ok "a cached pass writes a row with cached true, null run fields and the merge waits"
else bad "cached timing row: $(gauntlets) gauntlets: $(cat "$F/time.jsonl" 2>&1)"; fi
setup
STUB_GAUNTLET_PEER=1 run
merges "two rounds with a timing log"
if [ "$(trow '.round' | tr '\n' ' ')" = "1 2 " ]; then ok "a second round writes its own row, round 2"
else bad "round rows: $(cat "$F/time.jsonl" 2>&1)"; fi
setup
TIME_LOG=/dev/null/time.jsonl run
merges "unwritable timing log"
if [ "$(/usr/bin/grep -c 'could not append the timing row to /dev/null/time.jsonl' <<<"$out")" = 1 ]; then ok "an unwritable timing log prints one note and the merge goes on"
else bad "unwritable timing log: $out"; fi
# A relative path would land in the checkout the gauntlet just ran on, which then reads as changed and
# refuses the merge: the log must never change the outcome, so a relative path writes no row and says so.
setup
TIME_LOG=time.jsonl run
merges "relative timing log path"
if [ ! -e "$F/work/time.jsonl" ] && /usr/bin/grep -q 'GAUNTLET_TIME_LOG must be an absolute path' <<<"$out"; then
  ok "a relative timing log path writes nothing into the checkout, prints a note, and the merge goes on"
else bad "relative timing log: $(ls "$F/work"): $out"; fi

# 3c. GH #742: the mh/gauntlet success status goes on the merged head, after the push and before the merge,
#     for a green run and for a cached pass; a red gauntlet posts none; a failed post stops the merge.
# status_then_merge <label>: one success status on origin's head naming its tree, and it comes before the merge.
status_then_merge() {
  local tip tree; tip=$(remote_tip feat/x); tree=$(git --git-dir="$F/origin.git" rev-parse "$tip^{tree}")
  if [ "$(/usr/bin/grep -c '/statuses/' "$F/calls.log")" = 1 ] &&
    /usr/bin/grep -qxF "gh api --method POST repos/{owner}/{repo}/statuses/$tip -f state=success -f context=mh/gauntlet -f description=full gauntlet passed on tree $tree" "$F/calls.log" &&
    [ "$(/usr/bin/grep -nE '/statuses/|^gh pr merge' "$F/calls.log" | cut -d: -f1 | tr '\n' ' ')" = "$(/usr/bin/grep -n '/statuses/' "$F/calls.log" | cut -d: -f1) $(/usr/bin/grep -n '^gh pr merge' "$F/calls.log" | cut -d: -f1) " ]; then
    ok "$1 posts mh/gauntlet success on the merged head, before the merge"
  else bad "$1 status calls: $(cat "$F/calls.log")"; fi
}
setup; on develop "peer 1.1.2" set_ver 1.1.2
run
merges "status after green"
status_then_merge "green gauntlet"
setup 1.1.99; on feat/x "self-bump" set_ver 1.1.100
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$(remote_tip feat/x)^{tree}")"
run
merges "status after cached pass"
status_then_merge "cached pass"
setup; on develop "peer 1.1.2" set_ver 1.1.2
STUB_GAUNTLET_FAIL=1 run
refuses "status after red" "the gauntlet failed on"
if ! /usr/bin/grep -q '/statuses/' "$F/calls.log"; then ok "a red gauntlet posts no status"; else bad "red gauntlet posted: $(cat "$F/calls.log")"; fi
setup; on develop "peer 1.1.2" set_ver 1.1.2
STUB_STATUS_FAIL=1 run
refuses "failed status post" "could not post the mh/gauntlet status"

# 3b. versions order per number: develop at 1.1.99 is cut to 1.1.100, not 1.1.910.
setup 1.1.99; on develop "peer" append c.txt peer
run
merges "1.1.99 develop"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.1.100" ]; then ok "1.1.99 + 1 is 1.1.100"; else bad "cut $(ver_of "$F/work/$PLUGIN")"; fi

# 4. an older PR that bumped itself conflicts with develop on the version line: merged with the PR's
#    other manifest edit (the description, in the same hunk) kept, cut above develop.
setup; on feat/x "self-bump" set_ver 1.1.2; on feat/x "desc" set_desc "PR desc"; on develop "peers" set_ver 1.1.3
run
merges "version-only conflict"
# marketplace.json keeps the PR's own version from the conflict re-merge: only plugin.json is cut now.
if [ "$(ver_of "$F/work/$PLUGIN") $(ver_of "$F/work/$MARKET")" = "1.1.4 1.1.2" ] && [ "$(desc_of "$F/work/$MARKET")" = "PR desc" ]; then
  ok "version conflict resolved, PR's description kept"
else bad "manifests: $(cat "$F/work/$MARKET")"; fi

# 4b. a deliberate minor bump in the PR survives the version conflict: 1.2.0 over develop's 1.1.2.
setup; on feat/x "minor" set_ver 1.2.0; on develop "peer" set_ver 1.1.2
run
merges "deliberate minor bump"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.2.0" ]; then ok "the PR's higher version is kept"; else bad "minor bump became $(ver_of "$F/work/$PLUGIN")"; fi

# 5. a real conflict in another file: refuse, nothing committed or pushed.
setup; on feat/x "pr a" append a.txt pr; on develop "dev a" append a.txt dev
run
refuses "conflict in a.txt" "conflicts in a.txt"
untouched "conflict in a.txt"

# 6. a manifest conflict beyond the version line: refuse.
setup; on feat/x "pr desc" set_desc "PR desc"; on feat/x "bump" set_ver 1.1.2; on develop "dev desc" set_desc "dev desc"; on develop "dev bump" set_ver 1.1.3
run
refuses "manifest conflict beyond the version" "still conflicts"
untouched "manifest conflict beyond the version"

# 7. develop moves while the gauntlet runs (a merge from outside the lock): sync again, push again, merge.
setup
STUB_GAUNTLET_PEER=1 run
merges "develop moved during the gauntlet"
status_then_merge "develop moved during the gauntlet (one status, on the final head)"
if [ "$(pushes)" = 2 ] && [ "$(gauntlets)" = 2 ] && /usr/bin/grep -q "round 2 of 3" <<<"$out"; then ok "a second round synced, ran the gauntlet and pushed again"; else bad "rounds: $(gauntlets) gauntlets, $(pushes) pushes: $out"; fi
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.1.3" ] && w merge-base --is-ancestor "$(remote_tip develop)" HEAD; then
  ok "the second round cut above the peer's 1.1.2"
else bad "after round 2: $(ver_of "$F/work/$PLUGIN")"; fi

# 7b. a peer's fetch moves the shared origin/develop ref while the sync commit is made (the first real
#     merge of #634 hit this: synced to 1.1.400, cut 1.1.401, then compared with a develop already at
#     1.1.401). The script checks against the develop it merged, finds the move after its push, syncs again.
setup; on develop "peer 1.1.2" set_ver 1.1.2
STUB_PRECOMMIT_PEER=1 run
merges "develop moved by a peer's fetch mid-sync"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.1.4" ] && w merge-base --is-ancestor "$(remote_tip develop)" HEAD; then
  ok "the next round cut above the peer's 1.1.3"
else bad "after a peer fetch: $(ver_of "$F/work/$PLUGIN"): $out"; fi

# 8. a red gauntlet: nothing is pushed; refuse and keep the sync commit. A rerun pushes that commit.
setup; on develop "peer 1.1.2" set_ver 1.1.2
STUB_GAUNTLET_FAIL=1 run
if [ "$rc" -ne 0 ] && ! merged && /usr/bin/grep -q "the gauntlet failed on" <<<"$out" && [ "$(pushes)" = 0 ]; then ok "red gauntlet refuses before any push"; else bad "red gauntlet rc=$rc pushes=$(pushes): $out"; fi
synced=$(w rev-parse HEAD)
if [ "$synced" != "$(remote_tip feat/x)" ] && [ -z "$(w status --porcelain)" ]; then ok "the sync commit stays local and the tree clean"; else bad "after a red gauntlet: $(w status --porcelain)"; fi
run
merges "rerun after a red gauntlet"
if [ "$(remote_tip feat/x)" = "$synced" ]; then ok "the rerun pushes the same commit, no second bump"; else bad "rerun made another commit"; fi
# 8b. the push's own lint is red: the push does not land; refuse.
setup; on develop "peer 1.1.2" set_ver 1.1.2
STUB_PREPUSH_FAIL=1 run
if [ "$rc" -ne 0 ] && ! merged && /usr/bin/grep -q "did not land" <<<"$out"; then ok "a red pre-push lint refuses"; else bad "red lint rc=$rc: $out"; fi

# 9. GitHub refuses the merge (a push after the check): fail, print no merge sha.
setup
STUB_MERGE_REFUSE=1 run
if [ "$rc" -ne 0 ] && ! /usr/bin/grep -q mergesha000 <<<"$out"; then ok "a refused merge fails without a merge sha"; else bad "refused merge rc=$rc: $out"; fi

# 10. the checkout is not the PR branch, is dirty, or is behind the PR head: refuse before writing.
setup; work; w checkout -q -b other
run
refuses "wrong branch" "checkout of PR 451's branch feat/x"
setup; work; printf 'x\n' >"$F/work/stray.txt"
run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "untracked" <<<"$out" && ! merged && [ ! -d "$F/merge.lock" ]; then ok "an untracked file refuses"; else bad "untracked rc=$rc: $out"; fi
untouched "untracked file"

# 10b. the caller edits the checkout during the lock or load wait: refuse before syncing or pushing.
setup; on develop "peer" set_ver 1.1.2
STUB_DIRTY_DURING=1 run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "after the lock and load waits" <<<"$out" && ! merged && [ ! -d "$F/merge.lock" ]; then
  ok "an edit during the wait refuses"
else bad "edit during the wait rc=$rc: $out"; fi
untouched "edit during the wait"

# 10c. the checkout changes while the gauntlet runs: its result does not cover the tree, so no merge.
setup
STUB_GAUNTLET_DIRTY=1 run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "changed while the gauntlet ran" <<<"$out" && ! merged && [ ! -d "$F/merge.lock" ] && [ "$(pushes)" = 0 ]; then
  ok "an edit during the gauntlet refuses the push and the merge"
else bad "edit during the gauntlet rc=$rc pushes=$(pushes): $out"; fi
# A rerun on the cleaned tree must run the gauntlet again, not merge on trust.
w restore b.txt
run
merges "rerun after an edit during the gauntlet"
if [ "$(gauntlets)" = 2 ]; then ok "the rerun runs the gauntlet again"; else bad "rerun gauntlets: $(gauntlets)"; fi
# 10c2. a commit made during the gauntlet leaves the status clean but moves HEAD off the tested tree.
setup
STUB_GAUNTLET_COMMIT=1 run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "HEAD moved off" <<<"$out" && ! merged && [ ! -d "$F/merge.lock" ] && [ "$(pushes)" = 0 ]; then
  ok "a commit during the gauntlet refuses the push and the merge"
else bad "commit during the gauntlet rc=$rc pushes=$(pushes): $out"; fi
# 10c3. a leftover GAUNTLET_SHARD in the caller's env must not make the merge-time run a partial one.
setup
SHARD=1/2 run
merges "GAUNTLET_SHARD set by the caller"
if /usr/bin/grep -qx "shard=" "$F/gauntlet.log"; then ok "the merge-time gauntlet runs unsharded"; else bad "gauntlet saw: $(cat "$F/gauntlet.log")"; fi
# GH #814: merge-pr.sh runs in the background with no TTY, so gauntlet_full turns progress on for it.
if /usr/bin/grep -qx "progress=1" "$F/gauntlet.log"; then ok "the merge-time gauntlet runs with GAUNTLET_PROGRESS=1"; else bad "gauntlet saw: $(cat "$F/gauntlet.log")"; fi

# 10d. a red pre-commit hook on the sync or the bump commit: refuse, abort the merge, restore the manifests.
setup; on develop "peer" set_ver 1.1.2
STUB_PRECOMMIT_FAIL=1 run
refuses "red pre-commit on the sync" "git commit of the sync failed"
untouched "red pre-commit on the sync"
setup
STUB_PRECOMMIT_FAIL=1 run
refuses "red pre-commit on the bump" "git commit of the version bump failed"
untouched "red pre-commit on the bump"
setup; work; on feat/x "pushed elsewhere" append b.txt more
run
refuses "local branch behind the PR head" "pull the branch first"

# 11. base checks and an empty gh answer.
setup; STUB_BASE=main run
refuses "non-develop base" "not develop"
setup; STUB_BASE2=main run
refuses "retargeted base" "base changed"
setup; STUB_EMPTY=1 run
refuses "empty gh output" "could not read the head sha"
setup; STUB_CROSS=true run
refuses "fork PR" "comes from a fork"
untouched "fork PR"
setup; STUB_CROSS='' run
refuses "unknown fork status" "isCrossRepository=unknown"

# 12. load stays high: fail with the figure, before writing anything.
setup; on develop "peer" set_ver 1.1.2
STUB_LOAD=7.25 run
refuses "high load" "7.25"
untouched "high load"
if [ "$(trows)" = 1 ] && [ "$(trow "[.who, .timeout, .tree, .cached, .rc, .round, (.load_wait | $isint), (.merge_lock_wait | $isint)]")" = '["merge-pr","load",null,null,null,1,true,true]' ]; then
  ok "a load timeout writes a row naming it, with its waits (3b2)"
else bad "load timeout row: $(cat "$F/time.jsonl" 2>&1)"; fi
# The timeout row's load_wait is the wall time spent in the wait, not just the sleeps counted so far.
setup; STUB_LOAD=7.25 STUB_UPTIME_SLEEP=1 run
if [ "$(trow '.load_wait >= 1')" = true ]; then ok "a load timeout row counts wall time, not only the sleeps"
else bad "load timeout wall time: $(cat "$F/time.jsonl" 2>&1)"; fi
# 12b. no MERGE_PR_LOAD_MAX: the cap is the online core count. A load at it refuses and names it;
#     a load just under it merges, even when that is above the old fixed cap of 4.
cores=$(getconf _NPROCESSORS_ONLN)
setup; STUB_LOAD="$cores.00" LOAD_MAX='' run
refuses "default cap is the core count" ">= $cores after"
setup; STUB_LOAD="$((cores - 1)).50" LOAD_MAX='' run
merges "load under the core count"

# 13. another merge-pr.sh holds the lock past the wait: refuse, leave its lock alone.
setup; mkdir "$F/merge.lock"; echo "$$" >"$F/merge.lock/pid"
run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "could not take the merge lock" <<<"$out" && ! merged && [ "$(cat "$F/merge.lock/pid")" = "$$" ]; then
  ok "a held merge lock refuses and stays with its owner"
else bad "held lock rc=$rc: $out"; fi
if [ "$(trows)" = 1 ] && [ "$(trow "[.timeout, .tree, .load_wait, .round, (.merge_lock_wait | $isint)]")" = '["merge_lock",null,null,null,true]' ]; then
  ok "a merge-lock timeout writes a row naming it, before any load wait (3b2)"
else bad "lock timeout row: $(cat "$F/time.jsonl" 2>&1)"; fi
# A lock dir that cannot be made is not a timeout: its row says merge_lock_error, so a count of lock
# timeouts holds only real waits.
setup
LOCK_DIR=/dev/null/merge.lock run
if [ "$rc" -ne 0 ] && /usr/bin/grep -q "could not take the merge lock" <<<"$out" && ! merged \
  && [ "$(trow '[.timeout, .round]')" = '["merge_lock_error",null]' ]; then
  ok "an unmakeable merge-lock dir refuses and logs merge_lock_error, not a timeout (3b2)"
else bad "lock dir error row: rc=$rc: $(cat "$F/time.jsonl" 2>&1)"; fi
safe_tmp_delete "$F/merge.lock"

# 14. develop's version cannot be ordered, or its manifest is missing: refuse, nothing left behind.
setup 1.1.196-rc1; on develop "peer" append c.txt peer
run
refuses "non-numeric develop version" "not X.Y.Z"
setup 01.1.5
run
refuses "leading-zero version" "not X.Y.Z"
setup; on develop "drop manifest" git rm -q "$PLUGIN"
run
refuses "missing develop manifest" "cannot read"
untouched "missing develop manifest"

# 15. marketplace.json's version is not read (PR #1065 dropped mh's entry): plugin.json's 1.1.5, above
#     develop's 1.1.1, merges as is, whatever marketplace.json says.
setup; on feat/x "mismatch" set_ver 1.1.5 1.1.9
before=$(remote_tip feat/x)
run
merges "manifest mismatch"
if [ "$(ver_of "$F/work/$PLUGIN") $(ver_of "$F/work/$MARKET")" = "1.1.5 1.1.9" ] && [ "$(remote_tip feat/x)" = "$before" ]; then ok "marketplace.json's version is neither read nor written"; else bad "mismatch: $(ver_of "$F/work/$PLUGIN") $(ver_of "$F/work/$MARKET")"; fi

# 16. review verdict (2026-10-25). No verdict comment at all: refuse before the load wait or any write.
setup; STUB_LOAD=7.25 STUB_COMMENTS_JSON='[{"created_at":"2026-10-25T00:00:00Z","author_association":"OWNER","body":"A fresh-context review of this PR is in progress."}]' run
refuses "no review verdict" "no \"Fresh-context review: MERGE @ <sha>\""
if /usr/bin/grep -q 'load' <<<"$out"; then bad "no verdict refused only after the load wait: $out"; else ok "no verdict is refused before the load wait"; fi
untouched "no review verdict"

# 16b. the latest verdict is FIX FIRST, even with an earlier MERGE: refuse and name it.
setup; STUB_COMMENTS_JSON=$(comments "$(verdict "MERGE @ $FEATURE")" "$(verdict 'FIX FIRST')") run
refuses "latest verdict FIX FIRST" "is FIX FIRST, not MERGE"

# 16c. FIX FIRST then a later MERGE on the head (a re-review after the fix): merges.
setup; STUB_COMMENTS_JSON=$(comments "$(verdict 'FIX FIRST')" "$(verdict "MERGE @ $FEATURE")") run
merges "FIX FIRST then MERGE"

# 16d. a substantive commit after the reviewed sha: refuse.
setup; on feat/x "after review" append b.txt late
STUB_COMMENTS_JSON=$(verdict "MERGE @ $FEATURE") run
refuses "a change after the reviewed sha" "touches more than the manifests"

# 16e. a manifest-only commit after the reviewed sha (an older PR's own bump) keeps the review.
setup; on feat/x "self-bump" set_ver 1.1.2
STUB_COMMENTS_JSON=$(verdict "MERGE @ $FEATURE") run
merges "a version bump after the review"

# 16f. a lower-case, bold verdict with a backticked sha and trailing words reads as MERGE; CLOSE refuses.
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"## **Fresh-context review: merge** @ \`${FEATURE:0:7}\` after re-sync\"}]" run
merges "a styled MERGE verdict"
setup; STUB_COMMENTS_JSON=$(verdict 'CLOSE') run
refuses "CLOSE verdict" "is CLOSE"

# 16g. a FIX FIRST posted while the script runs: the re-check before the push refuses.
setup; STUB_COMMENTS_JSON2=$(comments "$(verdict "MERGE @ $FEATURE")" "$(verdict 'FIX FIRST')") run
refuses "FIX FIRST posted during the run" "is FIX FIRST"
if [ "$(pushes)" = 0 ] && [ "$(gauntlets)" = 0 ]; then ok "a late FIX FIRST stops the gauntlet and the push"; else bad "pushed despite a late FIX FIRST"; fi

# 16h. the comments cannot be read: refuse, do not treat it as "no verdict needed".
setup; STUB_API_FAIL=1 run
refuses "unreadable comments" "could not read the comments"

# 16i. a MERGE that names no reviewed commit, or one not in the head's history: refuse.
setup; STUB_COMMENTS_JSON=$(verdict 'MERGE') run
refuses "MERGE without a sha" "names no reviewed commit"
setup; STUB_COMMENTS_JSON=$(verdict 'MERGE @ deadbeef1') run
refuses "reviewed sha not an ancestor" "not in the head's history"

# 16j. a verdict line inside a code fence does not count.
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"\`\`\`\nFresh-context review: MERGE @ $FEATURE\n\`\`\`\n## Fresh-context review: FIX FIRST\"}]" run
refuses "fenced MERGE before a real FIX FIRST" "is FIX FIRST"
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"~~~\nFresh-context review: MERGE @ $FEATURE\n~~~\"}]" run
refuses "only a fenced MERGE" "no \"Fresh-context review"

# 16j2. only the repository owner's verdict counts (found 2026-11-12: on a public repository any
# GitHub account can comment, and an outsider's "MERGE" after the reviewer's "FIX FIRST" was the
# last verdict and merged). The comment's author_association, which GitHub sets, must be OWNER;
# a comment with another value or with none is not a verdict at all.
outsider() { jq -nc --arg v "$1" --arg a "$2" '[{created_at: "2026-10-26T00:00:00Z", body: ("Fresh-context review: " + $v)} + (if $a == "" then {} else {author_association: $a} end)]'; }
setup; STUB_COMMENTS_JSON=$(comments "$(verdict 'FIX FIRST')" "$(outsider "MERGE @ $FEATURE" NONE)") run
refuses "an outsider's MERGE after the owner's FIX FIRST" "is FIX FIRST"
setup; STUB_COMMENTS_JSON=$(outsider "MERGE @ $FEATURE" CONTRIBUTOR) run
refuses "only a contributor's MERGE" "no \"Fresh-context review"
setup; STUB_COMMENTS_JSON=$(outsider "MERGE @ $FEATURE" COLLABORATOR) run
refuses "only a collaborator's MERGE" "no \"Fresh-context review"
setup; STUB_COMMENTS_JSON=$(outsider "MERGE @ $FEATURE" "") run
refuses "a MERGE comment with no author_association" "no \"Fresh-context review"
setup; STUB_COMMENTS_JSON=$(comments "$(verdict "MERGE @ $FEATURE")" "$(outsider 'FIX FIRST' NONE)") run
merges "an outsider's FIX FIRST after the owner's MERGE does not block"

# 16k. GH #629: a merge commit after the reviewed sha must be the plain merge of its parents, manifests aside.
# An edit made inside a develop merge, or a conflict resolved in code there, needs a new review.
setup; on develop "peer" append c.txt peer
git -C "$F/seed" checkout -q feat/x
git -C "$F/seed" merge -q --no-commit origin/develop >/dev/null
printf 'sneaked\n' >>"$F/seed/a.txt"
git -C "$F/seed" add -- a.txt
git -C "$F/seed" commit -qm "Merge develop (with an edit)"
git -C "$F/seed" push -q origin feat/x
git -C "$F/seed" checkout -q develop
STUB_COMMENTS_JSON=$(verdict "MERGE @ $FEATURE") run
refuses "an edit inside a merge after the review" "changes more than merging its parents does"
untouched "an edit inside a merge after the review"
setup; on feat/x "pr a" append a.txt pr; on develop "dev a" append a.txt dev
reviewed=$(remote_tip feat/x)
git -C "$F/seed" checkout -q feat/x
git -C "$F/seed" merge -q origin/develop >/dev/null 2>&1
printf 'a\npr\ndev\n' >"$F/seed/a.txt"
git -C "$F/seed" add -- a.txt
git -C "$F/seed" commit -qm "Merge develop (conflict resolved by hand)"
git -C "$F/seed" push -q origin feat/x
git -C "$F/seed" checkout -q develop
STUB_COMMENTS_JSON=$(verdict "MERGE @ $reviewed") run
refuses "a code conflict resolved in a merge after the review" "resolved a conflict outside the manifests"

# 16m. Only the "version" value may change in a manifest after the review: plugin.json can carry inline
#      hooks and mcpServers, so an edit beyond the version line needs a new review, in a plain commit, in a
#      develop merge, or inside the resolution of a manifest conflict.
setup; on feat/x "hooks" add_hooks
STUB_COMMENTS_JSON=$(verdict "MERGE @ $FEATURE") run
refuses "a manifest edit beyond the version after the review" "beyond its version line"
untouched "a manifest edit beyond the version after the review"
setup; on develop "peer" append c.txt peer
git -C "$F/seed" checkout -q feat/x
git -C "$F/seed" merge -q --no-commit origin/develop >/dev/null
(cd "$F/seed" && add_hooks)
git -C "$F/seed" add -- "$PLUGIN"
git -C "$F/seed" commit -qm "Merge develop (with a hooks entry)"
git -C "$F/seed" push -q origin feat/x
git -C "$F/seed" checkout -q develop
STUB_COMMENTS_JSON=$(verdict "MERGE @ $FEATURE") run
refuses "a manifest edit inside a merge after the review" "beyond the version line"
setup; on feat/x "self-bump" set_ver 1.1.2; on develop "peers" set_ver 1.1.3
reviewed=$(remote_tip feat/x)
git -C "$F/seed" checkout -q feat/x
git -C "$F/seed" merge -q origin/develop >/dev/null 2>&1
(cd "$F/seed" && set_ver 1.1.4 && add_hooks)
git -C "$F/seed" add -- "$PLUGIN" "$MARKET"
git -C "$F/seed" commit -qm "Merge develop (version conflict resolved, hooks added)"
git -C "$F/seed" push -q origin feat/x
git -C "$F/seed" checkout -q develop
STUB_COMMENTS_JSON=$(verdict "MERGE @ $reviewed") run
refuses "a manifest edit inside a version-conflict resolution" "beyond the version line"
# ...while the same merge resolved to the version alone keeps the review (1.1.4 is above develop's 1.1.3,
# so it merges as is).
setup; on feat/x "self-bump" set_ver 1.1.2; on develop "peers" set_ver 1.1.3
reviewed=$(remote_tip feat/x)
git -C "$F/seed" checkout -q feat/x
git -C "$F/seed" merge -q origin/develop >/dev/null 2>&1
(cd "$F/seed" && set_ver 1.1.4)
git -C "$F/seed" add -- "$PLUGIN" "$MARKET"
git -C "$F/seed" commit -qm "Merge develop (version conflict resolved)"
git -C "$F/seed" push -q origin feat/x
git -C "$F/seed" checkout -q develop
STUB_COMMENTS_JSON=$(verdict "MERGE @ $reviewed") run
merges "a version-only conflict resolution after the review"

# 16l. GH #629 fences: a ~~~ fence is not closed by ```, a longer fence not by a shorter one, a closer
# carries no text, and an indented fence (a list item) still hides what it holds.
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"Fresh-context review: MERGE @ ${FEATURE:0:7}\n~~~\n\`\`\`\n~~~\nFresh-context review: FIX FIRST @ ${FEATURE:0:7}\"}]" run
refuses "mixed fences hiding a later FIX FIRST" "is FIX FIRST"
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"## Fresh-context review: FIX FIRST\n\`\`\`\`\n\`\`\`\nFresh-context review: MERGE @ $FEATURE\n\`\`\`\n\`\`\`\`\"}]" run
refuses "a MERGE inside a longer fence" "is FIX FIRST"
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"## Fresh-context review: FIX FIRST\n\`\`\`\n\`\`\` x\nFresh-context review: MERGE @ $FEATURE\n\`\`\`\"}]" run
refuses "a MERGE after a closer with text" "is FIX FIRST"
setup; STUB_COMMENTS_JSON="[{\"created_at\":\"2026-10-25T00:00:00Z\",\"author_association\":\"OWNER\",\"body\":\"## Fresh-context review: FIX FIRST\n- item\n\n      \`\`\`\n      Fresh-context review: MERGE @ $FEATURE\n      \`\`\`\"}]" run
refuses "a MERGE in an indented fence" "is FIX FIRST"

# 18. --verify, for a session without gh: the same checks from what the MCP tools return, never a gh call,
#     load wait, lock, sync, push or merge. vrun <head> <base> <comments file>: sets out (stdout), err, rc.
#     Load reads 9.99 against a max of 4 with no wait, and a live pid (this test's) holds the merge lock,
#     so a load wait or a lock take in verify mode would refuse or touch the lock.
#     GH #735: --verify also needs a full-gauntlet pass cached for the head's tree. vrun seeds one in
#     $F/pass unless NO_PASS is set; PASS_CACHE sets GAUNTLET_PASS_CACHE (default 1).
#     GH #742: vrun runs with no gh on PATH (NOGH) unless GH is set; then the stub gh is there and a pass
#     posts the mh/gauntlet status.
vrun() {
  local t
  [ -d "$F/work" ] || work
  : >"$F/calls.log"
  [ -d "$F/merge.lock" ] || { mkdir "$F/merge.lock"; echo "$$" >"$F/merge.lock/pid"; }
  if [ -z "${NO_PASS:-}" ] && t=$(git --git-dir="$F/origin.git" rev-parse -q --verify "$1^{tree}"); then
    mkdir -p "$F/pass"; date >"$F/pass/$t"
  fi
  local p="$NOGH"; [ -z "${GH:-}" ] || p="$STUB:$PATH"
  out=$(cd "$F/work${RUN_SUB:+/$RUN_SUB}" && PATH="$p" STUB_LOG="$F/calls.log" STUB_DIR="$F" STUB_ORIGIN="$F/origin.git" \
    STUB_LOAD=9.99 MERGE_PR_LOAD_MAX=4 MERGE_PR_LOAD_WAIT_SECS=0 MERGE_PR_LOCK_DIR="$F/merge.lock" MERGE_PR_LOCK_WAIT_SECS=0 \
    GAUNTLET_PASS_DIR="$F/pass" GAUNTLET_PASS_CACHE="${PASS_CACHE-1}" GATE_REPLAY_RECORD_DIR="$F/replay" \
    bash "$SCRIPT" --verify 451 "$1" "$2" "$3" 2>"$F/verify.err")
  rc=$?
  err=$(cat "$F/verify.err")
}
no_side_effects() {
  # A lock take that times out runs on without the lock (fail-open), but says so with gauntlet-lock:.
  if [ ! -s "$F/calls.log" ] && [ "$(pushes)" = 0 ] && [ "$(gauntlets)" = 0 ] && [ "$(cat "$F/merge.lock/pid" 2>/dev/null)" = "$$" ] \
    && ! /usr/bin/grep -q 'gauntlet-lock:' <<<"$err"; then
    ok "$1: no gh call, no push, the held lock untouched and never waited on"
  else bad "$1 had side effects: $(cat "$F/calls.log") pushes=$(pushes) lock=$(cat "$F/merge.lock/pid" 2>&1)"; fi
}
# vrefuses <label> <stderr pattern>: non-zero, says why on stderr, prints nothing on stdout (a caller
# that merges whatever sha stdout holds must get none).
vrefuses() {
  if [ "$rc" -ne 0 ] && [ -z "$out" ] && /usr/bin/grep -q -- "$2" <<<"$err"; then ok "$1"; else bad "$1: rc=$rc out='$out' err=$err"; fi
}
# a synced head (contains develop, version above it) with a MERGE verdict passes and prints the head,
# alone on stdout, even from a checkout on another branch (a cloud session's clone).
setup; on feat/x "bump" set_ver 1.1.2; work; w checkout -q -b elsewhere
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify passes a synced head and prints only it on stdout"; else bad "--verify pass rc=$rc out='$out' err=$err"; fi
no_side_effects "--verify pass"
if /usr/bin/grep -q "no gh, so no mh/gauntlet status was posted on $tip" <<<"$err" && /usr/bin/grep -q "an MCP merge of this head is refused" <<<"$err"; then
  ok "--verify without gh says it posted no status and that a required check refuses an MCP merge"
else bad "--verify no-gh note: $err"; fi
# GH #742: with gh, a pass posts mh/gauntlet success on the head (its tree named), and a failed post exits
# non-zero with nothing on stdout.
GH=1 vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ] && [ "$(cat "$F/calls.log")" = "gh api --method POST repos/{owner}/{repo}/statuses/$tip -f state=success -f context=mh/gauntlet -f description=full gauntlet passed on tree $(git --git-dir="$F/origin.git" rev-parse "$tip^{tree}")" ]; then
  ok "--verify with gh posts mh/gauntlet success on the head, its only gh call"
else bad "--verify with gh: rc=$rc out='$out' calls=$(cat "$F/calls.log") err=$err"; fi
GH=1 STUB_STATUS_FAIL=1 vrun "$tip" develop "$F/comments.json"
vrefuses "--verify with gh: a failed status post exits non-zero, no sha on stdout" "could not post the mh/gauntlet status"
PASS_CACHE=0 GH=1 vrun "$tip" develop "$F/comments.json"
if [ "$rc" -ne 0 ] && [ ! -s "$F/calls.log" ]; then ok "--verify with gh posts nothing without a cached pass"; else bad "--verify no pass posted: $(cat "$F/calls.log")"; fi
# 16j2 on this path: the comments file is an MCP listing, so only the owner's comment is a verdict here too.
setup; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); outsider "MERGE @ $tip" NONE >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify ignores a MERGE from an account that is not the owner" "no \"Fresh-context review"
outsider "MERGE @ $tip" "" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify ignores a MERGE comment with no author_association" "no \"Fresh-context review"
# a version bump commit after the reviewed sha keeps the review.
setup; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); verdict "MERGE @ $FEATURE" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify keeps a review across a later bump commit"; else bad "--verify bump after review rc=$rc out='$out' err=$err"; fi
# GH #735: a synced, reviewed head with no full-gauntlet pass cached for its tree is refused, with the way
# to get one, and nothing on stdout; GAUNTLET_PASS_CACHE=0 means no cache can satisfy it.
setup; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
NO_PASS=1 vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses a head with no cached gauntlet pass" "no full-gauntlet pass is cached for $tip's tree"
if /usr/bin/grep -q 'scripts/sync-pr-head.sh' <<<"$err" && /usr/bin/grep -q 'scripts/run-gauntlet.sh' <<<"$err"; then
  ok "--verify names sync-pr-head.sh and run-gauntlet.sh as the way to get a pass"
else bad "--verify no-pass hint: $err"; fi
no_side_effects "--verify no pass"
mkdir -p "$F/pass"; date >"$F/pass/$(git --git-dir="$F/origin.git" rev-parse "$FEATURE^{tree}")"
NO_PASS=1 vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses when only another tree (the pre-bump head) has a pass" "no full-gauntlet pass is cached"
PASS_CACHE=0 vrun "$tip" develop "$F/comments.json"
vrefuses "--verify with GAUNTLET_PASS_CACHE=0 refuses even with a cached pass" "GAUNTLET_PASS_CACHE=0"
vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify passes once the head's tree has a cached pass"; else bad "--verify with pass rc=$rc out='$out' err=$err"; fi
# a head behind develop, or at develop's version, is refused with the sync command to run. The work
# clone is made before the peer lands, so only the script's own fetch can show the head is behind.
setup; work; on develop "peer" set_ver 1.1.2
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify fetches, then refuses a head behind develop, naming the sync" "does not contain origin/develop; run scripts/sync-pr-head.sh"
no_side_effects "--verify behind"
setup
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses develop's own version, naming the sync" "not above origin/develop's 1.1.1; run scripts/sync-pr-head.sh"
setup; on feat/x "half bump" set_ver 1.1.2 1.1.3
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
# plugin.json alone carries mh's version since PR #1065, so a differing marketplace.json does not refuse.
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify reads the version from plugin.json alone"; else bad "--verify half bump rc=$rc out='$out' err=$err"; fi
# the review gate reads the comments file through the same parser.
setup; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); comments "$(verdict "MERGE @ $tip")" "$(verdict 'FIX FIRST')" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses a FIX FIRST verdict" "is FIX FIRST"
setup; on feat/x "late" append b.txt late; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); verdict "MERGE @ $FEATURE" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses a change after the review" "touches more than the manifests"
vrun "$tip" develop "$F/missing.json"
vrefuses "--verify refuses a missing comments file" "could not read PR 451's comments"
vrun "$tip" main "$F/comments.json"
vrefuses "--verify refuses a non-develop base" "not develop"
if /usr/bin/grep -q 'update_pull_request' <<<"$err" && ! /usr/bin/grep -q 'gh pr edit' <<<"$err"; then
  ok "--verify names the MCP retarget, not gh, for a wrong base"
else bad "--verify wrong-base hint: $err"; fi
vrun "${tip:0:12}" develop "$F/comments.json"
if [ "$rc" -eq 2 ] && [ -z "$out" ] && /usr/bin/grep -q "full 40-character head sha" <<<"$err"; then ok "--verify needs the full sha (exit 2)"; else bad "--verify short sha rc=$rc out='$out' err=$err"; fi
out=$(PATH="$STUB:$PATH" bash "$SCRIPT" --verify 451 2>&1); rc=$?
if [ "$rc" -eq 2 ] && /usr/bin/grep -q -- "--verify <PR number>" <<<"$out"; then ok "--verify without its arguments prints usage (exit 2)"; else bad "--verify usage rc=$rc: $out"; fi

# 19. GH #891: a PR whose merge tree changes a replay-supported gate's closure (its .sh/.py, the shared _*
#     and *.awk files in hooks/gates) needs a full-pool replay record for that closure, after the sync.
#     A record is $GATE_REPLAY_RECORD_DIR/<gate>-<closure>.json; the closure helper is checked on its own
#     in tests/scripts/test-gate-differential.sh, so it names the closure here.
CLOSURE="$HERE/../../scripts/_lib/gate_closure.py"
add_gates() {
  mkdir -p hooks/gates
  printf 'echo sgg\n' >hooks/gates/subagent-git-guard.sh; printf 'from _journal import J\n' >hooks/gates/subagent-git-guard.py
  printf 'echo irr\n' >hooks/gates/irrecoverable.sh; printf 'print(2)\n' >hooks/gates/irrecoverable.py
  printf 'J = 1\n' >hooks/gates/_journal.py
  git add hooks/gates
}
# setup_gates: setup, with the gates on develop and merged into feat/x (the PR does not touch them yet).
setup_gates() {
  setup
  on develop "gates" add_gates
  git -C "$F/seed" checkout -q feat/x
  git -C "$F/seed" merge -q --no-edit develop
  git -C "$F/seed" push -q origin feat/x
  git -C "$F/seed" checkout -q develop
}
closure_at() { (cd "$F/origin.git" && python3 "$CLOSURE" --rev "$1" "$2"); }
# record <gate> <closure> [jq edit]: a record file named for <closure>; the edit spoils its content.
record() { mkdir -p "$F/replay"; jq -nc --arg g "$1" --arg c "$2" '{gate: $g, closure: $c, full: true, shapes: 2, pool: 9, replay: 9, corpus: 9, diffs: 0, slower: 0, cache: false, time: "2026-11-07T00:00:00Z"}'" | ${3:-.}" >"$F/replay/$1-$2.json"; }

setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
run
refuses "a gate PR with no replay record" "subagent-git-guard"
if /usr/bin/grep -q "gate-differential.sh origin/develop subagent-git-guard --replay all" <<<"$out"; then
  ok "the refusal names the replay to run"
else bad "refusal does not name the replay: $out"; fi
if [ "$(gauntlets)" = 0 ] && [ "$(pushes)" = 0 ]; then ok "the replay check refuses before the gauntlet and the push"; else bad "gauntlets=$(gauntlets) pushes=$(pushes)"; fi

setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
record subagent-git-guard "$(closure_at develop subagent-git-guard)"
run
refuses "a gate PR whose record is for another closure (develop's)" "subagent-git-guard"

setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
record subagent-git-guard "$(closure_at feat/x subagent-git-guard)" '.diffs = 3 | .slower = 1'
run
merges "a gate PR with a matching record"
if /usr/bin/grep -q 'replay record for subagent-git-guard (closure .*3 diffs, 1 slower' <<<"$out"; then
  ok "an accepted record's counts are printed for the PR"
else bad "no counts for the accepted record: $out"; fi

# A file with the right name but the wrong content is no record: a sampled run, a cached run, another closure.
for spoil in '.full = false' '.cache = true' '.closure = "0000"' '.gate = "irrecoverable"' 'del(.shapes)' '.shapes = 1'; do
  setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
  record subagent-git-guard "$(closure_at feat/x subagent-git-guard)" "$spoil"
  run
  refuses "a record file whose content says $spoil" "no whole-pool replay record"
done

# develop changes only another gate after the replay: the sync keeps sgg's closure, so the record holds.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
record subagent-git-guard "$(closure_at feat/x subagent-git-guard)"
on develop "peer irr" append hooks/gates/irrecoverable.py 'print(4)'
run
merges "a record still valid after develop changed only another gate"
if w merge-base --is-ancestor "$(remote_tip develop)" HEAD; then ok "that merge synced the peer's gate edit first"; else bad "no sync of develop"; fi

# develop changes a shared module after the replay: the merged combination was never replayed.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
record subagent-git-guard "$(closure_at feat/x subagent-git-guard)"
on develop "peer journal" append hooks/gates/_journal.py 'J = 2'
run
refuses "a record made stale by develop's edit to a shared module" "subagent-git-guard"

# A PR that leaves every gate as develop has it needs no record, even when develop holds gates.
setup_gates; on feat/x "touch b" append b.txt more
run
merges "a non-gate PR next to gates"

# --skip-replay: an empty reason is a usage error before any write; a reason merges, posts the reason on
# the PR before the merge, and opens a follow-up issue to run the replay on develop.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
SKIP_REASON="" run
if [ "$rc" -eq 2 ] && ! merged && /usr/bin/grep -q "skip-replay" <<<"$out"; then ok "--skip-replay with an empty reason is refused (exit 2)"; else bad "empty --skip-replay rc=$rc: $out"; fi
untouched "--skip-replay with an empty reason"
reason='unblocks "every" `Bash` call on $HOME'\''s machine'
SKIP_REASON="$reason" run
merges "--skip-replay with a reason"
if [ -f "$F/comment.posted" ] && /usr/bin/grep -qF -- "$reason" "$F/comment.posted" \
  && awk '/pr comment/ { c = NR } /pr merge/ { m = NR } END { exit !(c && m && c < m) }' "$F/calls.log"; then
  ok "--skip-replay posts its reason on the PR before the merge"
else bad "--skip-replay comment: $(cat "$F/comment.posted" 2>&1); calls: $(cat "$F/calls.log")"; fi
if [ -f "$F/issue.posted" ] && /usr/bin/grep -qF -- "$reason" "$F/issue.posted"; then ok "the reason reaches the issue as written (quotes, a backtick, \$HOME)"; else bad "issue body: $(cat "$F/issue.posted" 2>&1)"; fi
if /usr/bin/grep -q "^gh issue create" "$F/calls.log" && /usr/bin/grep -q "subagent-git-guard --replay all" "$F/issue.posted" 2>/dev/null; then
  ok "--skip-replay opens a follow-up issue naming the replay to run on develop"
else bad "--skip-replay follow-up: $(cat "$F/issue.posted" 2>&1); calls: $(cat "$F/calls.log")"; fi
# A comment that cannot be posted stops the merge; an issue that cannot be opened after it fails the run
# with the merge named, so the operator opens it by hand.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
STUB_COMMENT_FAIL=1 SKIP_REASON="broken machine" run
refuses "--skip-replay whose reason cannot be posted" "could not post the --skip-replay reason"
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
STUB_ISSUE_FAIL=1 SKIP_REASON="broken machine" run
if [ "$rc" -ne 0 ] && merged && /usr/bin/grep -q "merged, but the follow-up issue could not be opened" <<<"$out"; then
  ok "--skip-replay whose follow-up issue fails: merged, exits non-zero, says to open it by hand"
else bad "issue failure rc=$rc merged=$(merged && echo yes): $out"; fi
# A matching record makes --skip-replay a no-op: no comment, no issue.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'
record subagent-git-guard "$(closure_at feat/x subagent-git-guard)"
SKIP_REASON="not needed" run
merges "--skip-replay next to a matching record"
if ! /usr/bin/grep -q -e "^gh pr comment" -e "^gh issue create" "$F/calls.log"; then ok "--skip-replay with a matching record posts nothing"; else bad "posted anyway: $(cat "$F/calls.log")"; fi

# --skip-replay on a PR that changes no gate: nothing to skip, so it says so and posts nothing.
setup_gates; on feat/x "touch b" append b.txt more
SKIP_REASON="habit" run
merges "--skip-replay on a PR that changes no gate"
if ! /usr/bin/grep -q -e "^gh pr comment" -e "^gh issue create" "$F/calls.log" && /usr/bin/grep -q -- '--skip-replay: no gate change here needs a replay' <<<"$out"; then
  ok "--skip-replay with no gate change says its reason is unused and posts nothing"
else bad "no-gate --skip-replay: $out; calls: $(cat "$F/calls.log")"; fi

# --verify (a cloud session has no transcripts, so no record): a gate-changing head is refused.
setup_gates; on feat/x "touch sgg" append hooks/gates/subagent-git-guard.py 'print(3)'; on feat/x "bump" set_ver 1.1.2
work; tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify refuses a gate-changing head with no replay record" "subagent-git-guard --replay all"
mkdir -p "$F/work/sub"
RUN_SUB=sub vrun "$tip" develop "$F/comments.json"
vrefuses "--verify from a subdirectory refuses it too" "subagent-git-guard --replay all"
record subagent-git-guard "$(closure_at feat/x subagent-git-guard)"
vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify passes it once a matching record exists"; else bad "--verify with record rc=$rc out='$out' err=$err"; fi

# 19b. The replay-supported gates are listed in three places: replay-check.sh's REPLAY_GATES, gate_closure.py's
#      GATES and gate-differential.sh's gate case. A gate added to one and not the others would be checked
#      at merge time with no way to write its record, or never checked.
LIBDIR="$HERE/../../scripts/_lib"
g1=$(bash -c '. "$1"; printf "%s\n" $REPLAY_GATES' _ "$LIBDIR/replay-check.sh" | sort)
g2=$(cd "$LIBDIR" && python3 -c 'import gate_closure; print("\n".join(gate_closure.GATES))' | sort)
g3=$(sed -n 's/^case "\$gate" in \([a-z|-]*\)).*/\1/p' "$HERE/../../scripts/gate-differential.sh" | tr '|' '\n' | sort)
if [ -n "$g1" ] && [ "$g1" = "$g2" ] && [ "$g1" = "$g3" ]; then
  ok "REPLAY_GATES, gate_closure.GATES and gate-differential.sh name the same gates"
else bad "gate lists differ: replay-check=[$g1] gate_closure=[$g2] gate-differential=[$g3]"; fi

# 18b. PR #1065: marketplace.json has no mh entry (the repo's real state). merge-pr.sh reads and cuts the
#      version in plugin.json alone and never adds a version or an mh entry to marketplace.json.
export NOMH=1
mkt_clean() {  # <label>: the work clone's marketplace.json is develop's, byte for byte, with no mh and no version
  if [ "$(cat "$F/work/$MARKET")" = "$(git --git-dir="$F/origin.git" show "refs/heads/develop:$MARKET")" ] &&
    ! /usr/bin/grep -q '"version"\|"mh"' "$F/work/$MARKET"; then ok "$1: marketplace.json untouched, no mh entry"
  else bad "$1 marketplace.json: $(cat "$F/work/$MARKET")"; fi
}
setup; on develop "peer 1.1.2" set_ver 1.1.2
run
merges "no mh entry, behind PR"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.1.3" ] && [ "$(w log -1 --format=%s)" = "Merge origin/develop into feat/x; bump mh to 1.1.3" ]; then ok "no mh entry: plugin.json cut to develop + 1 in the sync commit"; else bad "no mh entry behind: $(ver_of "$F/work/$PLUGIN") $(w log -1 --format=%s)"; fi
mkt_clean "no mh entry, behind PR"
setup
run
merges "no mh entry, up-to-date PR"
if [ "$(w log -1 --format=%s)" = "chore: bump mh to 1.1.2" ] && [ "$(w diff-tree --no-commit-id --name-only -r HEAD)" = "$PLUGIN" ]; then ok "no mh entry: the bump commit changes plugin.json only"; else bad "no mh entry bump: $(w log -1 --format=%s) $(w diff-tree --no-commit-id --name-only -r HEAD)"; fi
mkt_clean "no mh entry, up-to-date PR"
setup; on feat/x "minor" set_ver 1.2.0; on develop "peer" set_ver 1.1.2
run
merges "no mh entry, deliberate minor bump"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.2.0" ]; then ok "no mh entry: the PR's higher version is kept"; else bad "no mh entry minor bump became $(ver_of "$F/work/$PLUGIN")"; fi
mkt_clean "no mh entry, deliberate minor bump"
# the manifest-only conflict re-merge: plugin.json conflicts on the version, the PR's marketplace.json edit survives.
setup; on feat/x "self-bump" set_ver 1.1.2; on feat/x "desc" set_desc "PR desc"; on develop "peers" set_ver 1.1.3
run
merges "no mh entry, version-only conflict"
if [ "$(ver_of "$F/work/$PLUGIN")" = "1.1.4" ] && [ "$(desc_of "$F/work/$MARKET")" = "PR desc" ] && ! /usr/bin/grep -q '"version"\|"mh"' "$F/work/$MARKET"; then
  ok "no mh entry: version conflict resolved, cut above develop, the PR's marketplace.json edit kept"
else bad "no mh entry conflict: $(ver_of "$F/work/$PLUGIN") $(cat "$F/work/$MARKET")"; fi
# --verify: a synced head with no mh entry passes on plugin.json's version alone.
setup; on feat/x "bump" set_ver 1.1.2
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
if [ "$rc" -eq 0 ] && [ "$out" = "$tip" ]; then ok "--verify passes a synced head with no mh entry"; else bad "--verify no mh entry rc=$rc out='$out' err=$err"; fi
setup
tip=$(remote_tip feat/x); verdict "MERGE @ $tip" >"$F/comments.json"
vrun "$tip" develop "$F/comments.json"
vrefuses "--verify, no mh entry: refuses develop's own version" "not above origin/develop's 1.1.1; run scripts/sync-pr-head.sh"
unset NOMH

# 17. no PR argument: usage error.
out=$(PATH="$STUB:$PATH" bash "$SCRIPT" 2>&1); rc=$?
if [ "$rc" -eq 2 ]; then ok "missing PR argument exits 2"; else bad "missing PR argument rc=$rc"; fi

safe_tmp_delete "$T"
echo "self-test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
