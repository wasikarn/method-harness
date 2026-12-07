# deep-audit: step 3 Claude checker

Load before dispatching step 3's Claude `general-purpose` agent (in Codex: the `spawn_agent` checker SKILL.md names).

## Brief

Build the brief in the `docs/reference/spawn-brief.md` shape (open it through `realpath`, see
SKILL.md step 3), with **only step 1's scope list**: the changed paths and the commit range or
diff to review. Task framing: assume the session is complacent; find what it missed across
correctness, edge cases, failure modes, hidden assumptions, regressions, missing checks,
consistency between files (doc versus code, two docs disagreeing), and drift between intent and
code; every finding cites one checkable fact (a `path:line`, or a backticked command).

**Withhold step 1's per-file claims and notes and step 2's rubric scores**: the checker
re-derives its read of the diff from the artifact, never from the orchestrator's formed opinion
(the CoVe "joint" failure mode; why each step-3 rule exists: `rationale.md`).

Add one line to the brief: this run is investigation-only; reading files and running read-only
commands (`git log`, `git diff`, `cat`, `rg`) is expected and required. That no-mutation line is
not an unqualified "read-only, guaranteed"; the fingerprint compare is the check.

## Return contract

Paste this block into the brief as written. Its return contract is the full 6-key object below,
**not** `docs/reference/spawn-brief.md`'s 5-field `Validator/re-validator:` line (no
`contract_version`), which `check-verdict.py` rejects. The checker rejects seen in runs from 2026-11-06
to 12-04 were these shapes: prose evidence, an extra `severity` or `summary` key, an `n/a` evidence.

```
## Output
Return ONLY one JSON object, nothing before the `{` or after the `}`:
{"contract_version": 1,
 "pass": <true when you found no defect>,
 "findings": [{"summary": "<[P1|P2|P3] what is wrong and what triggers it>", "evidence": "<path:line or `command`>"}],
 "checked": [{"claim": "<a claim you verified>", "evidence": "<path:line or `command`>"}],
 "scope_ok": <true when no file changed during your run>,
 "unexpected_files": [<paths you changed>]}
- Exactly these keys at every level; severity goes in `summary` as a [P1]-style prefix.
- Every `evidence`, in findings and checked alike, holds a `path:line` or a backticked command,
  then what it showed. A web page is a backticked `curl -sL <url>`. Prose alone is rejected.
  Wrong: `x.py (NAME)`, `plan :688`. Right: `skills/x.py:71` (full path, `:line` attached).
- Cite a file in the reviewed repo by its path from the repo root, any other file by its absolute
  or `~/` path; never shorten a path with `...`.
- `checked` lists only what you verified; leave out what you did not check.
If you cannot go on without an answer only the operator has, return the single line
`NEEDS-DECISION <question>` instead.
```

## Validating the verdict

Pipe the
agent's raw final message (never a fence-stripped copy) to the same script:
```
python3 "<skill folder>/scripts/check-verdict.py" <<< "$AGENT_FINAL_MESSAGE"
```
`<skill folder>` is the folder that holds this skill's SKILL.md, one level above this file.
The script checks a literal `NEEDS-DECISION` first, then requires exactly one candidate object
that fully validates (exact keys, booleans, non-empty `checked[]`, citation-shaped `evidence`);
its docstring has the parsing detail. Exit 0 with the validated JSON on stdout means accept;
exit 1 with a reason on stderr means reject (a malformed or ambiguous verdict must never reach a
fixer brief); **exit 2 means the agent correctly returned `NEEDS-DECISION` instead of guessing**
(`spawn-brief.md`'s Constraints paragraph, `:70`, escalation return) — a valid non-guess, surfaced to the operator as an open
question, not a broken checker. Regardless of exit code, schema-valid JSON that still refuses in
prose is not review evidence.
