#!/usr/bin/env bash
# test-gauntlet-plan.sh — GH #749: scripts/gauntlet-plan.sh maps changed paths to a gauntlet level and
# the tests to run, through the committed scripts/gauntlet-rules.txt. Fixture path lists go in on stdin
# (`-`), so these rows check the real rules file; one row runs the <base> form on a temp repo.
set -uo pipefail
HERE="$(cd -P "$(dirname "$0")" && pwd)"
ROOT="$(cd -P "$HERE/../.." && pwd)"
PLAN="$ROOT/scripts/gauntlet-plan.sh"
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }

echo "=== gauntlet-plan.sh: changed paths -> level + tests (GH #749) ==="

# plan <path>...: the plan for those paths, read from the real rules at the repo root.
plan() { (cd "$ROOT" && printf '%s\n' "$@" | bash "$PLAN" -); }
level_of() { printf '%s\n' "$1" | sed -n 's/^level: //p'; }
tests_of() { printf '%s\n' "$1" | sed -n 's/^test: //p'; }
NL=$'\n'
# The WHOLE-REPO tests the real rules name: every medium plan carries them, so rows about one path's own tests drop them.
whole=$(awk '$1 == "WHOLE-REPO" { for (i = 3; i <= NF; i++) print $i }' "$ROOT/scripts/gauntlet-rules.txt" | LC_ALL=C sort)
own_tests_of() { tests_of "$1" | LC_ALL=C comm -23 - <(printf '%s\n' "$whole"); }
has_test() { case "$NL$(tests_of "$1")$NL" in *"$NL$2$NL"*) return 0 ;; esac; return 1; }

# 1. docs and *.md only: low, nothing to test.
out=$(plan docs/reference/repo-gotchas.md docs/adr/0001-x.md CHANGELOG.md)
if [ "$(level_of "$out")" = low ] && [ -z "$(tests_of "$out")" ]; then ok "docs only gives low with no tests"
else bad "docs only: $out"; fi

# 2. a sensor change: medium, with that sensor's own suite and no other sensor's.
out=$(plan hooks/sensors/qmd-first-nudge.py)
if [ "$(level_of "$out")" = medium ] && has_test "$out" tests/hooks/test-qmd-first-nudge.sh \
   && ! has_test "$out" tests/hooks/test-failure-diagnose-nudge.sh; then
  ok "a sensor change gives medium plus that sensor's tests"
else bad "sensor change: $out"; fi
if /usr/bin/grep -qx 'reason: hooks/sensors/qmd-first-nudge.\* -> medium (hooks/sensors/qmd-first-nudge.py)' <<<"$out"; then
  ok "the plan names the rule that fired"
else bad "no reason line for the sensor rule: $out"; fi

# 3. shared code: tests/_lib/ is sourced by many tests, so full.
out=$(plan tests/_lib/harness.sh)
if [ "$(level_of "$out")" = full ] && [ -z "$(tests_of "$out")" ]; then ok "a tests/_lib/ change gives full"
else bad "tests/_lib: $out"; fi

# 4. a path no rule matches: full, and the reason names it.
out=$(plan nowhere/new-thing.xyz)
if [ "$(level_of "$out")" = full ] && /usr/bin/grep -qx 'reason: nowhere/new-thing.xyz is unmapped -> full' <<<"$out"; then
  ok "an unmapped path gives full"
else bad "unmapped: $out"; fi

# 5. mixed: the highest level wins (low + medium = medium; + an unmapped path = full).
out=$(plan docs/reference/repo-gotchas.md hooks/sensors/qmd-first-nudge.py)
if [ "$(level_of "$out")" = medium ] && has_test "$out" tests/hooks/test-qmd-first-nudge.sh; then ok "docs + a sensor gives medium"
else bad "docs + sensor: $out"; fi
out=$(plan hooks/sensors/qmd-first-nudge.py nowhere/new-thing.xyz docs/x.md)
if [ "$(level_of "$out")" = full ]; then ok "a sensor + an unmapped path + docs gives full"
else bad "sensor + unmapped: $out"; fi

# SELF: a changed test file runs itself; a deleted one is not selected.
out=$(plan tests/scripts/test-gauntlet-levels.sh tests/scripts/test-gone-forever.sh)
if [ "$(own_tests_of "$out")" = tests/scripts/test-gauntlet-levels.sh ]; then ok "a changed test file selects itself, a deleted one nothing"
else bad "SELF: $out"; fi

# Files a test reads outside its own area: the ideate-run graders, and the plan, which test-gauntlet-levels.sh runs.
out=$(plan evals/ideate-run/graders/x.md)
if has_test "$out" tests/skills/test-ideate-critic-default.sh; then ok "an ideate-run eval change selects test-ideate-critic-default.sh"
else bad "ideate-run: $out"; fi
# judge-models.tsv names eval cases, so an edit of it or of any case can break the check of the real file.
for f in evals/judge-models.tsv evals/ideate-run/prompt.md; do
  out=$(plan "$f")
  if has_test "$out" tests/scripts/test-eval-judge-models.sh; then ok "$f selects test-eval-judge-models.sh"; else bad "$f: $out"; fi
done
for f in scripts/gauntlet-plan.sh scripts/gauntlet-rules.txt; do
  out=$(plan "$f")
  if has_test "$out" tests/scripts/test-gauntlet-levels.sh; then ok "$f selects test-gauntlet-levels.sh"; else bad "$f: $out"; fi
done

# WHOLE-REPO: tests that scan the repo's own files run at every medium plan, whatever path changed.
for t in tests/scripts/test-git-env-unset-lint.sh tests/scripts/test-markdown-rewrap-block-lint.sh \
  tests/scripts/test-pipefail-grep-q-lint.sh tests/scripts/test-trash-empty-guard-lint.sh \
  tests/skills/test-skill-dir-paths-resolve.sh; do
  if /usr/bin/grep -qxF "$t" <<<"$whole"; then ok "WHOLE-REPO names $t"; else bad "WHOLE-REPO does not name $t"; fi
done
for t in $whole; do
  if [ -f "$ROOT/$t" ]; then ok "WHOLE-REPO test exists: $t"; else bad "WHOLE-REPO names a missing file: $t"; fi
done
# .claude-plugin/* names no test of its own, so its plan is exactly the WHOLE-REPO list.
for f in .claude-plugin/plugin.json skills/workflow/ideate/SKILL.md; do
  out=$(plan "$f")
  if [ "$(level_of "$out")" = medium ] && [ -n "$whole" ] && [ -z "$(tests_of "$out" | LC_ALL=C comm -13 - <(printf '%s\n' "$whole"))" ]; then
    ok "a medium plan ($f) selects every WHOLE-REPO test"
  else bad "WHOLE-REPO tests missing from the plan for $f: $out"; fi
done
if [ -z "$(own_tests_of "$(plan .claude-plugin/plugin.json)")" ]; then ok "a path with no tests of its own gets only the WHOLE-REPO ones"
else bad "plugin.json: $(plan .claude-plugin/plugin.json)"; fi
# A low plan lists them apart, for --level medium over it.
out=$(plan docs/reference/repo-gotchas.md)
if [ "$(sed -n 's/^medium-test: //p' <<<"$out")" = "$whole" ]; then ok "a low plan lists the WHOLE-REPO tests as medium-test only"
else bad "low medium-test: $out"; fi
# The keyword is no path pattern: a file of that name is still unmapped.
out=$(plan WHOLE-REPO)
if [ "$(level_of "$out")" = full ] && [ -z "$(tests_of "$out")" ]; then ok "a path named WHOLE-REPO is unmapped, so full"
else bad "path WHOLE-REPO: $out"; fi

# The <base> form diffs <base>...HEAD in a git repo, with its own rules file at the top.
source "$ROOT/tests/_lib/harness.sh"
trap _cleanup_trash EXIT
R=$(fresh_repo)
[ -n "$R" ] || { bad "fresh_repo failed"; exit 1; }
mkdir -p "$R/scripts" "$R/src" "$R/tests"
printf 'src/* medium tests/t.sh\n*.md low\n' >"$R/scripts/gauntlet-rules.txt"
echo t >"$R/tests/t.sh"; echo a >"$R/src/a.txt"; echo d >"$R/doc.md"
git -C "$R" add scripts/gauntlet-rules.txt tests/t.sh src/a.txt doc.md
git -C "$R" commit -qm base
base=$(git -C "$R" rev-parse HEAD)
echo d2 >>"$R/doc.md"; git -C "$R" commit -qam docs
out=$(cd "$R" && bash "$PLAN" "$base")
if [ "$(level_of "$out")" = low ] && /usr/bin/grep -qx 'changed: doc.md' <<<"$out"; then ok "<base> form: a docs commit gives low"
else bad "<base> docs: $out"; fi
echo a2 >>"$R/src/a.txt"; git -C "$R" commit -qam src
out=$(cd "$R" && bash "$PLAN" "$base")
if [ "$(level_of "$out")" = medium ] && [ "$(tests_of "$out")" = tests/t.sh ]; then ok "<base> form: a src commit gives medium + its test"
else bad "<base> src: $out"; fi
if (cd "$R" && bash "$PLAN" no-such-ref >/dev/null 2>&1); then bad "a bad base did not fail"; else ok "a bad base exits non-zero"; fi

echo "self-test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
