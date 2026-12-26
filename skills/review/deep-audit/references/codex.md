# deep-audit: running in Codex

Read before step 1.

Codex leaves the `CLAUDE_SKILL_DIR` placeholder in `SKILL.md` as text: `<skill>` is the folder that
holds this SKILL.md (its location in the skills list, without `/SKILL.md`), and `<mh>` comes from it as
in `runbook.md` R1. Dispatch steps 3 and 6 with `spawn_agent` (`fork_turns: "none"`, so the checker never
sees your claims; `reasoning_effort: "high"`, since omitted it inherits the parent's effort; no `model`,
since Codex has no sonnet; the brief goes in `message`), then `wait_agent`. Step 3's re-emit retry is
`followup_task` to the same agent. Step 6's brief starts with
the text of `<mh>/agents/blind-spot-hunter.md`. Codex cannot apply
that file's model pin or tool list, so the checkers are read-only by request, not by
enforcement. Without `spawn_agent`, run each checker pass yourself after the main pass, working
from the brief alone, and list "checker not independent" under Remaining risks.

**Lenses in Codex.** A skill is called as `$<name>`. pstack, the built-in `/code-review` and the Codex lens
itself are not candidates; for high-risk work the checker brief also asks for the callers outside the diff.
