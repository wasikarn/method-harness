# memory-lint Playbook

Decides between a check, a fix and a trim of the memory store. `../SKILL.md` wins over this file.

## 1. Is this the right skill?

| Situation | Use |
|---|---|
| Memories were just edited, renamed or archived | this skill, Runbook R1 |
| `MEMORY.md` is near 200 lines or 25 KB | this skill, R1 then R3 |
| A bot's `MEMORY.md` in an Orca bot home | this skill, R4 |
| A session may hold lessons nobody saved | `/learn`; it runs this lint script itself |
| A memory may be false or out of date | read it and check its source by hand; no check here reads meaning |
| Rules, hooks or CLAUDE.md need a review | not this skill; a harness review such as the **deep-audit** skill |

## 2. Choose the approach

| Signs | Path |
|---|---|
| Exit 0 | nothing to do; report the summary line |
| A few link or index findings | fix by hand, one named edit each (R2) |
| Load budget finding, or many superseded entries | trim: read the plan, then apply (R3) |
| Another program reads the result | `--json` (R1); it never writes the depth baseline |
| A plan line marked `[manual]` | fix it by hand (R2); action mode leaves it alone |
| Class D lines in the plan | read each one: it picks by file age and can drop a good old reference (R3) |
| Too deep | group topics under an `index-*.md`; delete the baseline only for growth you accept (R2) |

## 3. Combine with other tools

| Need | Lead | Gives way |
|---|---|---|
| Save, then check | `/learn` writes, this script checks | a second full run of this skill straight after |
| Remove a line in a bot's `MEMORY.md` | `orca bot memory forget` (R4) | editing the file: a line removed any other way is put back |
| Judge if two similar entries say the same | your own reading | the near-duplicate finding, which compares text only |
| Undo a trim | the copy in `_archive/<date>/`, or a copy of the store made first (R3) | writing the entry again from recall |

## 4. Stop

- Exit 0, or each remaining finding has a written reason: report and end.
- The plan (R3) would move an entry the owner still uses: stop before `--yes` and ask.
- The same finding returns after 2 fixes: read the check in `../SKILL.md` § Checks instead of trying a third edit.
