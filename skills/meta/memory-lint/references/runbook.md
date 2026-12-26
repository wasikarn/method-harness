# memory-lint Runbook

`<skill>` is the folder that holds SKILL.md. `<store>` is a memory folder that holds `MEMORY.md`.

## R1. Detect

1. `python3 "<skill>/scripts/memory-lint.py" <store>` (without a path, the store of the current git root)
2. For a program: `python3 "<skill>/scripts/memory-lint.py" <store> --json`

- **Expect:** one line per finding, then `memories: ... | findings: N`. The exit code is N.
- **Check:** the `--json` array has the same number of items.
- **If it fails:** exit 1 also means the script stopped, so read stderr before you count.
  - `FATAL: memory dir not found`: wrong path, or run from another repo. Pass the path.
  - `FATAL: no memory files in`: the folder is empty; nothing to lint.
- **Tested:** 2026-12-26, a scratch store with 3 planted findings gave exit 3; a clean one, 0; missing and empty folders, 1.

## R2. Fix by hand

1. Make one edit per finding, as SKILL.md step 2 says.
2. Rerun R1.

- **Expect:** N falls by the number of fixes. The first clean plain run writes a baseline in `~/.claude/state/`.
- **Check:** `git diff` or a copy made first shows that no memory file was deleted.
- **If it fails:**
  - The `did you mean` name is wrong: it is a spelling guess. Open the file it names before you accept it.
  - Too deep stays: deeper than the baseline. Link the topics from an index file; do not raise the baseline by habit.
- **Tested:** 2026-12-26, DANGLING, UNINDEXED and STALE POINTER fixed on a scratch store; findings went from 3 to 0.

## R3. Trim

1. `cp -R <store> "$TMPDIR/store-before"`, then `python3 "<skill>/scripts/memory-lint.py" <store> --auto-archive --dry-run`
2. Read every line of the plan against `action-mode.md` in this folder.
3. `python3 "<skill>/scripts/memory-lint.py" <store> --auto-archive --yes`
4. Rerun R1.

- **Expect:** class A files move to `_archive/<date>/` and a pointer stub stays; B and C rewrite lines in place; D removes only the `MEMORY.md` line. No memory file is deleted.
- **Check:** `diff -r "$TMPDIR/store-before" <store>` shows only what the plan listed, and R1 exits 0. Then delete the copy.
- **If it fails:**
  - Exit 2 with `ERROR: MEMORY.md was modified since lint scan`: another session wrote to it. Start again at call 1.
  - Nothing was applied: `--dry-run` wins when both flags are given, and without `--yes` the script asks `Apply? [y/N]`, where no input means no.
  - The wrong entry changed: restore that file and its `MEMORY.md` line from the copy.
- **Tested:** 2026-12-26, dry run and apply on a scratch store of a class A entry (exit 0 both, then 0 findings). Classes B and D were not applied. The exit 2 path was read in the script, not run.

## R4. Lint a bot home

1. `python3 "<skill>/scripts/memory-lint.py" ~/.orca/bots/<bot>`

- **Expect:** only the pointer, near-duplicate and load budget checks run.
- **Check:** `orca bot memory forget --fact '<whole line>'` removed a line: rerun and see that it stayed out.
- **If it fails:**
  - STALE POINTER on a line that names a folder or a moved file: correct the line through the bot command, not an editor.
  - `--auto-archive` stops with `FATAL`, exit 1: refused in a bot home by design. Use `forget`.
- **Tested:** 2026-12-26, read-only run on a real bot home gave 2 findings, exit 2; the `--auto-archive` refusal gave exit 1.
- **Not run:** `orca bot memory forget`, because it changes real memory.
