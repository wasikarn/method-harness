# ideate Playbook

Decides whether a question deserves five isolated branches, and which follow-up fits after them.
`../SKILL.md` wins over this file.

## 1. Is this the right skill?

| Situation | Use |
|---|---|
| Many answers are possible and the obvious one is costly to get wrong | this skill, from Runbook R1 |
| The owner has a plan and wants it tested | `mattpocock-skills:grilling`, where installed |
| An outside idea exists and the question is adopt or not | `/idea-audit <source>` |
| Two or three known options that a trial would settle | `mattpocock-skills:prototype`, where installed |
| Several built versions of the same thing to compare | pstack's arena, where installed: it compares artifacts, this skill compares ideas |
| One right answer, or "quick", "just", "standard" | answer directly |

## 2. Choose the approach

| Signs | Path |
|---|---|
| Typed `ideate <problem>` or "brainstorm" | skip the gate, go to R1 |
| Code-shaped problem | 4 frames tagged `code` or `design`, 1 tagged `wild` |
| Product or strategy problem | frames from all tags |
| Second run on the same problem | swap at least 2 frames |
| "host scoring" or "no critic" | the host path, 8 calls instead of 6 (R3) |
| "deepen that one", "combine these two" | a follow-up pass from `phase4.md` in this folder, 1 to 3 calls, not a new run |

A normal run costs 6 Agent calls, 3 to 7 minutes and about 0.4M input tokens. Say so before an unasked run.

## 3. Combine with other tools

| Need | Lead | Gives way |
|---|---|---|
| Facts the branches must share | `mattpocock-skills:research` first, its findings as context | a branch that searches the web alone |
| Context in a pdf, docx or xlsx | `markitdown <file>` before R1 | attaching the file to 5 prompts |
| Rank the ideas | the critic, which runs `rank.py` (R2) | the host's own opinion of the order |
| Test the winner | `mattpocock-skills:grilling` or `mattpocock-skills:prototype` after the run | a second ideate run |

Where the skill is set to typed-only (`skillOverrides`), an agent asks the owner to type `/ideate <problem>`.

## 4. Stop

- Any NO at the gate: answer directly, with at most the one-line offer.
- Fewer than 3 branches return a list (R1): stop and say which failed.
- The output is rendered with one starred pick: end. Offer no follow-up unasked.
