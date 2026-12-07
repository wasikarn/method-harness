# idea-audit: running in Codex

Moved from `SKILL.md` unchanged.

Codex leaves the `CLAUDE_SKILL_DIR` placeholder in `SKILL.md` as text: put the folder that
holds this skill's SKILL.md in its place (its location in the skills list, without `/SKILL.md`),
and open `../../../` paths with the shell (`cat`, `ls`), which follows the symlink. Each Agent
call (Phase 1's two analysts, Phase 2's attacker) becomes `spawn_agent` with `fork_turns: "none"`,
`reasoning_effort: "high"` (omitted, it inherits the parent's effort) and no `model` (Codex has no
sonnet; the agent runs on the parent's model), and the same brief as `message`; collect the results with `wait_agent`. Phase 2's citation
re-emit is `followup_task` to the same agent. The attacker is read-only
by request in both tools; the `git status --porcelain` diff stays the check. Without
`spawn_agent`, run Agent A, then Agent B, then the attacker yourself, one after another, each from
its brief alone; that loses isolation (each later pass has seen the earlier ones), so mark the
adversarial criterion `insufficient evidence` in Phase 3.
