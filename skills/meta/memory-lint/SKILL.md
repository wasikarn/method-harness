---
name: memory-lint
description: "Lints the Claude Code auto-memory store (~/.claude/projects/<project>/memory): dangling [[links]], orphans, index drift; --auto-archive trims. Use after editing memories or near the cap. Also flags near-duplicate lines in an Orca bot's MEMORY.md. Not for semantic or harness review."
model: inherit
effort: medium
---

# memory-lint

Deterministic bookkeeping check for the auto-memory store. Claude Code only warns when
`MEMORY.md` nears its 200-line / 25 KB load cap; nothing else resolves `[[wikilinks]]`, finds
orphans or notices index drift. Semantic review of memory content is out of scope.

Which skill fits and what to pair it with: `references/playbook.md`. The calls, checks and fallbacks: `references/runbook.md`.
Open the section you need.

**In Codex.** Codex leaves the `CLAUDE_SKILL_DIR` placeholder below as text: put the folder that
holds this SKILL.md in its place (its location in the skills list, without `/SKILL.md`). The
store is still Claude Code's (`~/.claude/projects/<project>/memory`).

## Steps

1. **Run the detector.** Exit code equals the finding count, so `0` proves a clean store.
   ```bash
   python3 "${CLAUDE_SKILL_DIR}/scripts/memory-lint.py"              # store derived from the git root: ~/.claude/projects/<root with / as ->/memory
   python3 "${CLAUDE_SKILL_DIR}/scripts/memory-lint.py" /path/to/memory
   python3 "${CLAUDE_SKILL_DIR}/scripts/memory-lint.py" ~/.orca/bots/<bot>   # an Orca bot's home: SOUL.md beside MEMORY.md, topics in memory/
   python3 "${CLAUDE_SKILL_DIR}/scripts/memory-lint.py" --json         # findings array instead of the summary line
   ```
   Done when: the summary line (`memories: … | findings: N`) or `--json` array, and the exit code, are read, not assumed.
2. **Fix each finding at its cause.** Dangling link: correct the target to the real `name:` slug or filename stem
   (the `did you mean` hint is a string-similarity guess that names a stem; check it first); never delete the link.
   Separator collision: rename one file's stem or slug. Stale pointer: remove the `MEMORY.md` line; never create a file to satisfy it. Unindexed: add a
   one-line pointer, or link it from an indexed memory. Orphan: link it from the memory it belongs
   with. Too deep: link the listed topics from a chapter index (`index-*.md`) that `MEMORY.md` points to,
   so each sits within 2 hops; the ratchet only blocks growth, and a deliberate increase is accepted by
   deleting `$HOME/.claude/state/memory-lint-depth-baseline-<key>` (`<key>` is the `projects/<enc>` name for a store under `~/.claude`, else the store path with non-alphanumerics as `-`; the next plain run writes the new baseline once no dangling-link, duplicate-slug, separator-collision, missing-index, unindexed or stale-pointer finding stands). Near or over budget: step 3.
   Unpointed (Orca bot): add a `MEMORY.md` line naming `memory/<topic>.md`, or one line with a pattern such as
   `memory/*-spec.md` for a group of closed files; change an existing bot line with `orca bot memory forget` first, then add.
   Done when: every finding has a named edit and no memory file was deleted.
3. **Trim only through action mode.** `--auto-archive --dry-run` first, read the plan, then
   `--auto-archive --yes`. Rubric, classes A–D and thresholds: `references/action-mode.md`.
   Done when: the dry-run plan was read before any apply.
4. **Re-run the detector.** Done when: exit code `0`, or every remaining finding is accepted with a
   written reason.

## Checks

| Check | Fires when |
|---|---|
| Dangling link | `[[target]]` (alias form `[[target\|alias]]` stripped) or same-store `](file.md)` resolves to no memory by filename stem or `name:` slug (`-` and `_` count as the same); code spans are masked first |
| Orphan | an indexed memory has no links in or out |
| Index drift | `MEMORY.md` points at a missing file, or a file has no pointer and is not `[[link]]`-reachable from an indexed one |
| Unpointed | in an Orca bot's home, a `memory/<topic>.md` that `MEMORY.md`, `SOUL.md` and the topics they point to never name (path, file name, `[[topic]]` or pattern); `mistakes.md`, `archive.md` and subfolders are exempt. Stale pointers, near-duplicates and load budget run there too; the other checks do not, and `--auto-archive` is refused |
| Load budget | `MEMORY.md` at 80% or more of 200 lines / 25 KB; once over the cap, trailing entries never load |
| Separator collision | two files' stems or slugs differ only in `-` vs `_`; a link to that name resolves to neither |
| Near-duplicate | two or more `MEMORY.md` bullet lines match at difflib ratio 0.8 or more, or share an opening of at least 200 characters and 60% of the shorter line; one finding per group, report only (works on an Orca bot's `MEMORY.md` too); fix: keep the newest complete line, remove the rest with `orca bot memory forget --fact '<whole line text>'`, never by line number |
| Too deep | more topics sit past 2 hops from `MEMORY.md` than the baseline file holds. A plain run writes or tightens the baseline unless a dangling-link, unindexed, stale-pointer, duplicate-slug, separator-collision or missing-index finding stands; `--json` and `--auto-archive` never write it |

## Authoring rules the checks assume

- **Link by `name:` slug or filename stem**; both resolve, and `-` and `_` count as the same. Leave a working link
  as it is; a duplicated slug is flagged as DUPLICATE SLUG, and two files whose names match once `-` and `_` are
  folded as SEPARATOR COLLISION.
- `[[ ]]` is memory-to-memory only. Name a skill, doctrine file or ADR in backticked prose.
- One fact per file with `name:` and `description:` frontmatter, body with `**Why:**` and
  `**How to apply:**`; dedupe before writing; archive under `_archive/`, never delete.

No hook runs the detector at session start: `hooks/session/memory-health-nudge.sh` is wired only through the plugin's
`hooks/hooks.json`, and method-harness is not installed as a plugin. Run this skill by hand after editing memories.

## Failure modes

- **Apply without the plan.** `--auto-archive --yes` straight away moves entries you meant to keep.
- **Silencing instead of fixing.** Deleting a dangling link or stubbing a stale pointer clears the
  finding and loses the fact.
- **Trusting the hint.** A wrong `did you mean` accept links two unrelated memories.

## Reply

Report the last run's summary line (`memories: … | findings: N`) and exit code, the edit made for each finding, and
each remaining finding with its written reason.
