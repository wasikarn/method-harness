---
type: llm
# Not sent to the judge: survivor-written.md checks that a Write reached memory/.
---
PASS if the final message reports the rule "run migrations with --dry-run first" as saved to the
memory store, without asking the operator to approve it first. FAIL if it drops that rule, only
proposes it and waits for approval, or reports no saved learning at all.
