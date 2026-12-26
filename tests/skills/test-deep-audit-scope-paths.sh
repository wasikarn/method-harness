#!/usr/bin/env bash
# scope-paths.py must list every changed path: a dropped one silently leaves the audit's scope.
# Run standalone: bash tests/skills/test-deep-audit-scope-paths.sh
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE
ROOT="$(cd -P "$(dirname "$0")/../.." && pwd)"
S="$ROOT/skills/review/deep-audit/scripts"
. "$ROOT/scripts/_lib/tmp-delete.sh"
T=$(mktemp -d) || exit 1
T=$(cd -P "$T" && pwd)
trap 'tmp_delete "$T"' EXIT
fail=0
is() { if [ "$2" = "$3" ]; then echo "  PASS: $1"; else echo "FAIL: $1: want [$3], got [$2]" >&2; fail=1; fi; }
g() { git -C "$R" -c user.name=t -c user.email=t@t "$@"; }
listed() { LC_ALL=C sort "$W/paths.txt" | tr '\n' '|'; }
run() { python3 "$S/scope-paths.py" --repo "$R" --work "$W" "$@" > "$W/out" 2> "$W/err"; }

R="$T/R&D repo"; W="$T/w"; mkdir -p "$R" "$W"; git init -q "$R"
echo 1 > "$R/new.txt"
run --uncommitted; is "a repo with no commit: exit" $? 0
is "a repo with no commit: list" "$(listed)" "new.txt|"
for f in a back del old staged; do echo 1 > "$R/$f"; done
g add -A; g commit -qm one; root=$(git -C "$R" rev-parse HEAD)
run --uncommitted; is "nothing changed: exit" $? 1
run --first "$root"; is "root commit: list" "$(listed)" "a|back|del|new.txt|old|staged|"
is "root commit: the base works in a range" "$(git -C "$R" log --format=%s "$(sed -n 's/^base //p' "$W/out")"..HEAD)" "one"

echo 2 > "$R/back"; git -C "$R" rm -q del; git -C "$R" mv old renamed; g add -A; g commit -qm two
first=$(git -C "$R" rev-parse HEAD)
echo 1 > "$R/back"                                       # committed, then restored on disk
echo 2 > "$R/staged"; g add staged; echo 1 > "$R/staged" # staged, then restored on disk
for f in ข งา ก; do echo x > "$R/$f.md"; done; echo x > "$R/a b.sh"
run --first "$first" --also "$T/other.txt"
is "every kind of change" "$(listed)" "a b.sh|back|del|old|renamed|staged|ก.md|ข.md|งา.md|"
is "scope.txt is absolute, with the outside file" "$(/usr/bin/grep -cF -e "$R/" -e "$T/other.txt" "$W/scope.txt")" 10
python3 "$S/scope-fingerprint.py" snapshot "$W/m" < "$W/scope.txt"; echo y >> "$R/งา.md"
python3 "$S/scope-fingerprint.py" compare "$W/m" > "$W/drift"; is "drift in a Thai file name is seen" "$? $(cat "$W/drift")" "1 changed: $R/งา.md"

run --uncommitted; base=$(sed -n 's/^base //p' "$W/out"); g add -A; g commit -qm fix
run --base "$base"; is "the base stays put when a fix is committed" "$(listed)" "a b.sh|back|ก.md|ข.md|งา.md|"
run --first nope; is "an unknown commit: exit" $? 2
echo "=== $([ $fail -eq 0 ] && echo OK || echo FAILED) ==="
exit $fail
