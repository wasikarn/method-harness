# deep-audit: step 3 Claude checker

Load before dispatching step 3's Claude `general-purpose` agent (in Codex: the `spawn_agent` checker SKILL.md names).

## Return contract

Its return contract is the full 6-key `{contract_version, pass, findings[], checked[], scope_ok,
unexpected_files[]}`, **not** `docs/reference/spawn-brief.md`'s 5-field
`Validator/re-validator:` line (no `contract_version`), which `check-verdict.py` rejects.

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
