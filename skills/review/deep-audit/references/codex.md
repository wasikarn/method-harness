# deep-audit: running in Codex

Moved from `SKILL.md` unchanged, except "this folder" and "the commands below" now name the skill folder and `SKILL.md`.

**In Codex.** Codex leaves the `CLAUDE_SKILL_DIR` placeholder in the commands in `SKILL.md` as text: put
the folder that holds this SKILL.md in its place (its location in the skills list, without
`/SKILL.md`), and open `../../../` paths with the shell (`cat`, `ls`), which follows the
symlink. Dispatch steps 3 and 6 with `spawn_agent` (`fork_turns: "none"`, so the checker never
sees your claims; `reasoning_effort: "high"`, since omitted it inherits the parent's effort; no `model`,
since Codex has no sonnet; the brief goes in `message`), then `wait_agent`. Step 3's re-emit retry is
`followup_task` to the same agent. Step 6's brief starts with
the text of `../../../agents/blind-spot-hunter.md`, read from the skill folder (the one that holds `SKILL.md`). Codex cannot apply
that file's model pin or tool list, so the checkers are read-only by request, not by
enforcement. Without `spawn_agent`, run each checker pass yourself after the main pass, working
from the brief alone, and list "checker not independent" under Remaining risks.
