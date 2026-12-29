#!/usr/bin/env bash
# skills/review/deep-audit/scripts/check-verdict.py: validates the Claude-
# fallback checker's return value from presence-only to full shape/type
# validity, and distinguishes a valid NEEDS-DECISION escalation from a
# rejected/malformed verdict.
# Run standalone: bash tests/skills/test-deep-audit-check-verdict.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck disable=SC2034  # used by assert_exit/run_selftest in the sourced lib below
CHECK="$ROOT/skills/review/deep-audit/scripts/check-verdict.py"
# shellcheck source=../_lib/verdict-assert.sh
source "$ROOT/tests/_lib/verdict-assert.sh"

run_selftest

checked='[{"claim": "c", "evidence": "skills/foo.py:12"}]'
good='{"contract_version": 1, "pass": true, "findings": [], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "well-formed verdict accepted" 0 "$good"
assert_exit "extra invented field rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": '"$checked"', "scope_ok": true, "unexpected_files": [], "notes": "x"}'
assert_exit "pass as string rejected" 1 '{"contract_version": 1, "pass": "mostly", "findings": [], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "scope_ok null rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": '"$checked"', "scope_ok": null, "unexpected_files": []}'
assert_exit "malformed findings item rejected" 1 '{"contract_version": 1, "pass": false, "findings": [{"issue": "x"}], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "empty checked rejected (vacuous-pass guard)" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": [], "scope_ok": true, "unexpected_files": []}'
assert_exit "NEEDS-DECISION escalation, not malformed" 2 "I can't tell safely.
NEEDS-DECISION does gate X apply to Y?"

decoy='{"contract_version": 1, "pass": false, "findings": [], "checked": '"$checked"', "scope_ok": false, "unexpected_files": []}'
real='{"contract_version": 1, "pass": true, "findings": [{"summary": "s", "evidence": "ran `git log -1`"}], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "decoy verdict ahead of the real one rejected as ambiguous" 1 "Example shape: $decoy
Actual result: $real"

assert_exit "hedged verdict ahead of a real escalation does not override it" 2 "If I could conclude, the shape I'd return is $decoy but I can't commit to that without seeing the file.
NEEDS-DECISION does gate X still apply after the file was deleted?"

assert_exit "escalation not misclassified as malformed by unrelated JSON prose" 2 'the config block looks like {"timeout": 30} in one place and {"timeout": 60} in another.
NEEDS-DECISION which config value is the source of truth here?'

# M1 (harness gap-audit, 2026-09-20): pass:true can't override the host's own scope facts.
assert_exit "pass:true over scope_ok:false rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": '"$checked"', "scope_ok": false, "unexpected_files": []}'
assert_exit "pass:true with non-empty unexpected_files rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": '"$checked"', "scope_ok": true, "unexpected_files": ["x.py"]}'
assert_exit "pass:false over scope_ok:false still accepted (a legit failing run)" 0 '{"contract_version": 1, "pass": false, "findings": [], "checked": '"$checked"', "scope_ok": false, "unexpected_files": []}'

# M6: blank summary/evidence/claim strings are schema-valid non-empty-type but carry no content.
assert_exit "blank findings.summary rejected" 1 '{"contract_version": 1, "pass": false, "findings": [{"summary": "  ", "evidence": "e"}], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "blank checked.evidence rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": [{"claim": "c", "evidence": ""}], "scope_ok": true, "unexpected_files": []}'

# #392: evidence must carry the citation shape idea-audit's check-citations.py enforces.
assert_exit "non-citation checked.evidence rejected" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": [{"claim": "c", "evidence": "x"}], "scope_ok": true, "unexpected_files": []}'
assert_exit "non-citation findings.evidence rejected" 1 '{"contract_version": 1, "pass": false, "findings": [{"summary": "s", "evidence": "looks wrong to me"}], "checked": '"$checked"', "scope_ok": true, "unexpected_files": []}'
assert_exit "numeric ratio is not a citation" 1 '{"contract_version": 1, "pass": true, "findings": [], "checked": [{"claim": "c", "evidence": "ratio 2.5:1"}], "scope_ok": true, "unexpected_files": []}'

two_bad='{"contract_version": 1, "pass": false, "findings": [{"summary": "s", "evidence": "x.py (NAME[0]) versus plan L535"}], "checked": [{"claim": "c", "evidence": "plan :688"}], "scope_ok": true, "unexpected_files": []}'
err=$(python3 "$CHECK" <<<"$two_bad" 2>&1 >/dev/null); rc=$?
if [[ $rc -eq 1 && $err == *"findings[0].evidence"* && $err == *"checked[0].evidence"* ]]; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  echo "FAIL: two bad evidences not both reported (rc=$rc): $err"
fi

# --agent-log: the last assistant message, joined over its lines; an earlier verdict or a tool-only end is not it.
log=$(mktemp)
row() { python3 -c 'import json,sys; print(json.dumps({"type":"assistant","message":{"id":sys.argv[1],"content":[{"type":sys.argv[2],"text":sys.argv[3]}]}}))' "$@"; }
agent_log() {
  local desc=$1 want=$2 rc=0
  python3 "$CHECK" --agent-log "$log" >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq "$want" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $desc (rc=$rc, want $want)"; fi
}
{ row m1 text "$decoy"; row m2 text "${good:0:40}"; row m2 text "${good:40}"; echo '{"type":"attachment"}'; } > "$log"
agent_log "agent log: last message accepted, earlier verdict ignored" 0
cp "$log" "$log.done"
echo '{"type":"user"}' >> "$log"
agent_log "agent log: resumed and not answered yet, earlier verdict rejected" 1
cp "$log.done" "$log"; printf '{"half \340\270\n' >> "$log"
agent_log "agent log: last line half written, rejected" 1
cp "$log.done" "$log"; echo '[1]' >> "$log"
agent_log "agent log: a row of an unknown shape, rejected" 1
cp "$log.done" "$log"; echo >> "$log"
agent_log "agent log: trailing blank line, accepted" 0
cp "$log.done" "$log"; row m2 tool_use x >> "$log"
agent_log "agent log: verdict text followed by a tool call in the same message, rejected" 1
ln -s "$log.done" "$log.link"
rc=0; python3 "$CHECK" --agent-log "$log.done" "$log.link" >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 0 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: one log found under two sessions (rc=$rc)"; fi
rc=0; python3 "$CHECK" --agent-log "$log.done" "$log" >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: two different logs accepted (rc=$rc)"; fi
rm -f "$log.link"; mv "$log.done" "$log"; row m3 tool_use x >> "$log"
agent_log "agent log: ends without a final message, rejected" 1
rm -f "$log"
agent_log "agent log: missing file rejected" 1

# #439: the acceptance paragraph must pipe its output through
# check-verdict.py too, not accept on schema validity alone.
accept_para=$(awk '/^\*\*Accept the result only if/{on=1} /^\*\*On any other outcome/{on=0} on' \
  "$ROOT/skills/review/deep-audit/SKILL.md")
if /usr/bin/grep -q 'check-verdict\.py' <<<"$accept_para"; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  echo "FAIL: deep-audit acceptance paragraph does not name check-verdict.py"
fi

report_verdict "test-deep-audit-check-verdict"
