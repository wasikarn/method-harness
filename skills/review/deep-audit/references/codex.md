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
from the brief alone, and report what it finds as your own findings. It is never step 3's checker verdict, even when
`check-verdict.py` accepts its JSON: use the no-verdict form of `SKILL.md` § Final output.

**Lenses in Codex.** A skill is listed as `$<name>`, and there is no Skill tool: open its `SKILL.md` and follow
the text, with `spawn_agent` where it starts agents. pstack, the built-in `/code-review` and the Codex lens
itself are not candidates; for high-risk work the checker brief also asks for the callers outside the diff.
Codex's sandbox can refuse a local server (`listen EPERM`). For a UI claim, ask whoever started the run for a
URL that is already served, and without one report that the browser part did not run.

**Tested:** 2026-12-26 with 3 full audits: no lens, `mattpocock-skills:code-review`, and the UI row on a page served from outside.
