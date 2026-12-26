# learn Runbook

`<skill>` is the folder that holds SKILL.md. `<mh>` is the method-harness root:
`cd -P "<skill>/../../.." && pwd` (`-P` matters, the installed skill can be a symlink).
`$S` is your scratchpad.

## R1. Find the transcript

1. `bash "<skill>/scripts/find-transcript.sh"`

- **Expect:** one line, `<path> <bytes>`, exit 0. It searches by session id, so the current folder does not matter.
- **If it fails:** exit 1 with one of these.
  - `CLAUDE_CODE_SESSION_ID is not set`: not a Claude Code shell. In Codex use the `ls` line in SKILL.md.
  - `no transcript at ...`: the session is new or its file was swept. Ask the owner for the path.
  - A message that the transcript is in more than one project folder: ask which one; do not pick the newest.
- **Tested:** 2026-12-26, ran in a live session (exit 0), with the id unset and with an unknown id (exit 1 both).

## R2. Extract the operator's turns

1. `python3 "<mh>/scripts/_lib/transcript-user-turns.py" --json <path> > "$S/turns.jsonl"`
2. Print the preview with the `jq` line in SKILL.md step 2.
3. Run the keyword pass on that preview, then read its last 40 lines.

- **Expect:** one JSON object per real operator turn: `turn`, `uuid`, `timestamp`, `text`.
- **Check:** `wc -l "$S/turns.jsonl"` is close to the number of messages the owner typed.
- **If it fails:**
  - `FileNotFoundError` traceback, exit 1: wrong path. Take the first field of R1's line; the second is the size.
  - 0 lines from a Codex rollout: wrong format. Use the Codex filter in SKILL.md.
- **Tested:** 2026-12-26, ran on a live transcript (exit 0) and on a missing file (exit 1).

## R3. Compare with the store

1. From the project folder: `python3 "<mh>/scripts/_lib/memory-dir.py"` prints the store path.
2. Read its `MEMORY.md` and the `index-*.md` files it links to.
3. For each candidate: `/usr/bin/grep -l "<topic keyword>" <store>/*.md`

- **Expect:** a path that ends in `/memory`. It follows `CLAUDE_CONFIG_DIR` when that is set.
- **Check:** `ls <store>/MEMORY.md` succeeds.
- **If it fails:** the folder is missing or empty: this project has no memory yet, or you ran it from another folder. Rerun from the project root before you create anything.
- **Tested:** 2026-12-26, `memory-dir.py` ran and printed the store path (exit 0).

## R4. Write and lint

1. Write each survivor in the format of SKILL.md step 5 and add its `MEMORY.md` line.
2. `python3 "<skill>/../memory-lint/scripts/memory-lint.py" <store>`

- **Expect:** `findings: 0`, exit 0.
- **Check:** the exit code is the finding count. Compare it with the count before you wrote, so an old finding is not taken for yours.
- **If it fails:**
  - UNINDEXED: the `MEMORY.md` line is missing. ORPHAN: add one `[[link]]` in or out.
  - DANGLING: the link target is not a stem or `name:` slug. Correct the target, keep the link.
  - `FATAL: memory dir not found`, exit 1: wrong path, not one finding. Go back to R3.
- **Tested:** 2026-12-26, the lint script ran on scratch stores with and without findings.
- **Not run:** the whole skill, because it writes to the owner's real memory.
