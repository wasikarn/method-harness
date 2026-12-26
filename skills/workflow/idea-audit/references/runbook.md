# idea-audit Runbook

`<skill>` is the folder that holds SKILL.md. `<mh>` is the method-harness root:
`cd -P "<skill>/../../.." && pwd`. `$S` is your scratchpad.

## R1. Look for an earlier audit

1. `grep -ril "<url or title>" docs/research/`
2. `qmd search "<url or title>" -n 5`

- **Expect:** no output from `grep` (exit 1) and `No results found.` from `qmd` mean this is new.
- **If it fails:** `qmd` is missing or slow (it took over a minute once): give it a 60 second limit, go on with `grep`, and say so in the reply.
- **Tested:** 2026-12-26, `qmd search` ran with and without a hit (exit 0 both).

## R2. Save the source

1. Follow the branch in `save-source.md` in this folder. For a raw URL: `curl -fsSL --max-time 30 <url> -o "$S/idea-audit-source-<slug>.md"`
2. `wc -c "$S/idea-audit-source-<slug>.md"`

- **Expect:** exit 0 and more than 2048 bytes.
- **Check:** open the first 40 lines: it is the article, not a login page or a bot wall.
- **If it fails:**
  - `curl` exit 22: an HTTP error, and no file was written. Take the banner path in `save-source.md`, or ask the owner to paste the text.
  - Under 2048 bytes: usually a redirect stub or a wall. Take the banner path; claims that rest only on such a file grade `insufficient evidence`.
- **Tested:** 2026-12-26, a raw file saved (7873 bytes, exit 0) and a 404 gave exit 22.

## R3. Validate the attacker's verdict

1. Save the agent's final message, unedited, to `$S/verdict.txt`.
2. `python3 "<skill>/scripts/check-verdict.py" < "$S/verdict.txt" > "$S/verdict.json"`
3. `python3 "<skill>/scripts/check-citations.py" < "$S/verdict.json"`

- **Expect:** exit 0 from both.
- **Check:** `git status --porcelain` is the same as before the attacker ran.
- **If it fails:**
  - Call 2, exit 1, `no parseable JSON object`: prose or a refusal. Dispatch once more with the same brief.
  - Call 2, exit 2: a real `NEEDS-DECISION`. Ask the owner.
  - Call 3, exit 1, such as `findings[0]: 'I looked'`: that evidence names no command or file line. Send those lines to the same agent once; items that still fail count as uncited.
- **Tested:** 2026-12-26, valid, prose, uncited and `NEEDS-DECISION` inputs gave exits 0, 1, 1 and 2; both scripts' `--selftest` passed.

## R4. Score

1. Write the criteria JSON as `scoring.md` in this folder shows.
2. `python3 "<mh>/scripts/_lib/weighted-score.py" < "$S/criteria.json"`

- **Expect:** exit 0 and JSON with `total`, `belowFloor`, `pass` and `primaryWeightOk`.
- **Check:** `primaryWeightOk` is true. A total over the threshold with a name in `belowFloor` is still `pass: false`.
- **If it fails:**
  - `every item is insufficient evidence; cannot compute a total`, exit 1: the floor tripped. Report that; do not total by hand.
  - An exit 1 about the primary item: the main criterion has no evidence, so there is no verdict to give.
- **Tested:** 2026-12-26, a sample gave total 63.0 with one item below the floor and `pass: false`; an all-insufficient set gave exit 1.

## R5. Write the artifact

1. Fill in `doc-template.md` in this folder.
2. `grep -nE '/Users/|-Users-' <draft>`
3. `python3 "<mh>/scripts/_lib/memory-dir.py"`, and write the memory entry only if that folder has a `MEMORY.md`.

- **Expect:** call 2 prints nothing.
- **Check:** the scores in the document match R4's JSON.
- **If it fails:** a path was found: replace it with the relative file name `idea-audit-source-<slug>.md:N`.
- **Tested:** 2026-12-26, `memory-dir.py` ran (exit 0).
- **Not run:** a full audit, because it spends 3 agents and needs a real source and decision.
