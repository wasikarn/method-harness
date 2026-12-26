# learn Playbook

Decides whether a session is worth mining, how deep to read it, and where each result goes.
`../SKILL.md` wins over this file.

## 1. Is this the right skill?

| Situation | Use |
|---|---|
| A long session ends and it held corrections, reversals or a repeated sequence | this skill, from Runbook R1 |
| One known fact to keep | write the memory file directly, no skill |
| The store itself is messy: broken links, near the load cap | the **memory-lint** skill |
| The owner corrected a visual design and wants the taste kept | `/learn-taste`, where installed: it writes rules into the project's `DESIGN.md`, not memory |
| A person needs an account of the session | the **thai-summary** skill, where installed: it writes for people, this one for the next session |
| The next session must continue unfinished work | `/mattpocock-skills:handoff`, typed by the owner: task state goes stale, memory should not |

## 2. Choose the approach

| Signs | Path |
|---|---|
| 40 operator turns or fewer | the last-40 read in R2 already covers every turn |
| Many turns | keyword pass, then the last 40 turns (R2) |
| Session was compacted | still read the transcript: it keeps the turns the summary dropped |
| A Codex session | the `ls` and `jq` pair in `../SKILL.md`, "In Codex"; R1 and the filter in R2 do not read that format |
| Working directory is an Orca bot home (`bot.json` beside it) | the bot's own one-line `MEMORY.md` format, and no lint (R4) |
| Another session's transcript | get its path from the owner; R1 finds only the session that runs it |

## 3. Combine with other tools

| Need | Lead | Gives way |
|---|---|---|
| Clean store after writing | the lint script by path (R4) | the full memory-lint skill, unless findings go past the files you wrote |
| Room in a store near its cap | the **memory-lint** skill first, then this one | adding lines to a full `MEMORY.md`: trailing entries never load |
| A repeated workflow that deserves a skill | `mattpocock-skills:writing-for-agents`, where installed, after the owner agrees | a long procedure inside a memory file |
| A rule that a hook or test could enforce | propose the hook or test in the reply | the memory line, once the check exists |

Where the skill is set to typed-only (`skillOverrides`), an agent asks the owner to type `/learn`.

## 4. Stop

- Nothing survives the filter (R3): say so and write nothing. That is a good result.
- Survivors are saved, each is linked from `MEMORY.md`, and the lint exits 0 (R4): report and end.
- No transcript and no path from the owner (R1): stop; do not rebuild the session from recall.
