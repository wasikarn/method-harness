# ideate Runbook

`<skill>` is the folder that holds SKILL.md. `$S` is your scratchpad.

## R1. Send the branches

1. Read `algorithm-detail.md` and `frames.md` in this folder, and pick 5 frames.
2. Send 4 `general-purpose` Agent calls in one message.
3. When those return, send the 5th.

- **Expect:** each reply parses as a JSON array of ideas.
- **Check:** no prompt holds another branch's ideas or the names of the other frames.
- **If it fails:**
  - A 5th parallel call is refused: the cap is 4 per wave. Send it after the first 4 return.
  - A reply does not parse: report that branch as failed. With 3 or more good branches, go on.
- **Tested:** 2026-12-26, no live call; the steps were read in SKILL.md and `algorithm-detail.md`.
- **Not run:** a full run, because it spends 6 Agent calls.

## R2. Score with the critic

1. Get the absolute path: `realpath "<skill>/scripts/rank.py"`
2. Send one `ideate-critic` Agent call with the envelope from `algorithm-detail.md`, inline, and that path as `rankPy`.

- **Expect:** one JSON reply with scores, clusters, traps, the shortlist and three deepened branches.
- **Check:** every idea you sent has 3 scores in the reply, and no trap is in the shortlist.
- **If it fails:**
  - The agent type is unknown: `ls ~/.claude/agents` for `ideate-critic`. If it is missing, use R3 and say that the critic did not run.
  - The critic says it cannot run the ranker: `rankPy` was relative or still a placeholder. Send the absolute path.
- **Tested:** 2026-12-26, `ideate-critic` is installed; the ranker it calls was run directly (R3).
- **Not run:** the critic call, because it spends an Opus agent.

## R3. Rank on the host

1. `python3 "<skill>/scripts/rank.py" --selftest`
2. Score and cluster as `host-path.md` in this folder says, into `$S/ideas.json`.
3. `python3 "<skill>/scripts/rank.py" < "$S/ideas.json"`
4. Send the 3 Deepen calls in one message.

- **Expect:** exit 0 and JSON with `totals`, `shortlist`, `runnerUp`, `nonObviousPick` and `traps`. No trap is in `shortlist`.
- **Check:** the ids in the output are all in your input.
- **If it fails:** exit 1 with `rank.py: '<id>'...` names the bad idea.
  - Score out of range: correct that score; do not clamp the rest.
  - Blank trap: give a reason, or set it to `null`.
  - Duplicate key: two ideas share an id. Rename one.
- **Tested:** 2026-12-26, the self-test passed, a sample with one trap ranked (exit 0), and a bad score and a blank trap gave exit 1.
