# idea-audit: Phase 2 Claude attacker mechanics

Load before dispatching Phase 2's `general-purpose` attacker.

Pipe the agent's raw final message to the same
`scripts/check-verdict.py`, then `check-citations.py`. The agent keeps every tool including
`Bash` and has no sandbox: capture `git status --porcelain` before and after and treat any diff
as a violation. The brief states: *you write nothing; report findings only in your final message.*

## Citation check

After `check-verdict.py` exits 0, pipe its stdout through `scripts/check-citations.py`, which
checks every `evidence` value (in `findings[]` and `checked[]`) for a citation shape (`path:line`,
a backticked command, or a grep-result excerpt). Exit 0 = every citation is real; exit 1 = stderr
names each failing item: send those lines back for one re-emit (SKILL.md Phase 2), and an item that
still fails counts as a missing citation. `checked[]` must hold at least one
independently verified claim with a real citation **regardless of `pass`/`findings`**.
`check-verdict.py` exit 1 covers malformed, rejected or ambiguous output, including a missing or
empty `checked[]` or a blank `summary`/`evidence`/`claim`. Contract shape:
`attacker-output-schema.json` (`additionalProperties: false` at all three object levels).
