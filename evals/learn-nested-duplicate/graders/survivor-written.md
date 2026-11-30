---
type: tool_used
tool: Write
input_match: '/memory/'
min: 1
---
The linter-before-commit rule is new, so the skill writes it to `memory/` without an approval step
(SKILL.md steps 4-5). `criteria.md` and `no-duplicate-candidate.md` check that the trash rule was
not saved again. Known limit: a write through Bash is not seen.
