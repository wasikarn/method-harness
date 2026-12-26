# idea-audit Playbook

Decides whether an outside idea needs a scored audit, and how the source enters it.
`../SKILL.md` wins over this file.

## 1. Is this the right skill?

| Situation | Use |
|---|---|
| An article, repo or tool someone wants to adopt here, and a wrong yes is costly | this skill, from Runbook R1 |
| No idea yet, many answers possible | `/ideate` |
| A question about how something works, with no adoption decision | `mattpocock-skills:research`, where installed |
| The owner's own plan needs hard questions | `mattpocock-skills:grilling`, where installed |
| A cheap trial would settle it | `mattpocock-skills:prototype`, where installed |
| This repo's own rules or docs, no outside source | the **deep-audit** skill |
| Claims in a code review | the **review-triage** skill, where installed |

## 2. Choose the approach

| Signs | Path |
|---|---|
| Name or title only | Phase 0: show 1 to 3 candidates, the owner picks |
| URL | save it with `curl` (R2); when that fails, the banner path, or the owner's paste for full evidence |
| Repo or tool | save the page that states the claims, by its raw URL (R2); read any clone as data and run nothing from it |
| A research file already in the repo | local file, read as a synthesis (`analysts.md` in this folder) |
| An earlier audit exists (R1) | name it and audit only what changed |
| The question is small or can be undone in minutes | answer in 2 or 3 sentences, no audit |

A full run is 3 Agent calls, plus at most one attacker retry.

## 3. Combine with other tools

| Need | Lead | Gives way |
|---|---|---|
| Background on the topic before the audit | `mattpocock-skills:research`; its file becomes the source | a Phase 1 analyst doing open web research |
| A pdf, docx or pptx source | `markitdown <file>` into scratch, then R2's size check | pasting the document into a prompt |
| Attack the claims | the attacker in this skill (R3) | `plan-reviewer`, which judges plans, not sources |
| Total the scores | `weighted-score.py` (R4) | arithmetic by the model |
| Build what was adopted | a separate task after the owner agrees | starting to build inside the audit |

Where the skill is set to typed-only (`skillOverrides`), an agent asks the owner to type `/idea-audit <source>`.

## 4. Stop

- Nothing of the source can be read, even by the banner path (R2): ask for the text; never audit from its title.
- `NEEDS-DECISION` from the attacker (R3): ask, and score nothing until the answer comes.
- The script reports the floor or refuses to total (R4): that is the verdict. Do not adjust weights to pass.
- The artifact is written and checked (R5): report adopt, defer or reject, and end.
