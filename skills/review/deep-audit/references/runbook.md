# deep-audit Runbook

How to run each step of `../SKILL.md` with the picks of the [Playbook](playbook.md): the call, what a good result looks
like, how to check it, and what to do when it fails. Open the one section you need.

| Step in SKILL.md | Section | Step in SKILL.md | Section |
|---|---|---|---|
| 1 Scope | R1 | 5 Re-verify | R6 |
| 2 and 7 Score | R2 | 6 Whole picture | R7 |
| 3 Checker | R3 | Final output | R8 |
| 3 Lenses | R4 | A tool fails | R9 |
| 4 Fix | R5 | | |

Placeholders, filled in once at R1 and then written out in full, since shell variables do not survive between Bash calls:

- `<skill>`: the folder that holds `SKILL.md`.
- `<mh>`: the method-harness root, printed by `cd -P "<skill>/../../.." && pwd`.
- `<work>`: a new folder outside the repo, printed by `mktemp -d`.
- `<repo>`: the audited repo's root, absolute. `<first-sha>`: the first commit of the pass. `<base>`: the state before it (R1).

**Tested** is the date the section's commands last ran on Claude Code. A part marked **Not run** was only read.

## R1. Scope

1. Fill in the placeholders above.
2. Find the first commit: `git -C <repo> log --oneline --since='<session start>'`, or `git -C <repo> reflog --date=iso`.
3. Set `<base>`, the state before the pass. Take the first line that fits:
   - uncommitted work only: `HEAD`;
   - `<first-sha>` is the repo's root commit: the SHA that `git -C <repo> commit-tree 4b825dc642cb6eb9a060e54bf8d69288fbee4904 -m base` prints, an empty commit on no branch;
   - otherwise: `<first-sha>^`.
4. List the paths: both sides of a rename, deletions, and a file committed and then restored on disk included:
   ```
   git -C <repo> -c core.quotePath=false diff --name-only --no-renames <base> > <work>/raw.txt
   git -C <repo> -c core.quotePath=false diff --name-only --no-renames <base> HEAD >> <work>/raw.txt
   git -C <repo> -c core.quotePath=false ls-files --others --exclude-standard >> <work>/raw.txt
   sort -u <work>/raw.txt > <work>/paths.txt
   sed 's|^|<repo>/|' <work>/paths.txt > <work>/scope.txt
   ```
   `paths.txt` is relative to the repo, for the citation check. `scope.txt` is absolute, for the fingerprint.
5. Append to `scope.txt`, as absolute paths (no `~`), each file the pass changed outside git (memory store, settings) and each sibling repo's changed files.
6. Collect the claims: commit messages (`git -C <repo> log --format='%h %s%n%b' <base>..HEAD`), docs, replies, and the request itself.
7. List the shortcuts the pass added: `git -C <repo> diff <base> | grep -nE '^\+.*(#|//|--|\*) *(shortcut|ponytail):'`. Search the untracked files for the same comment. No output is fine.

- **Expect:** `paths.txt` holds every path of `git diff --stat <base>` plus the untracked files.
- **Check:** search tracked files for each renamed or removed name: `git -C <repo> grep -n '<old name>'`. A hit outside `paths.txt` is a candidate finding.
- **If it fails:** no session start time: take the commit before the first one that serves the request, and say which.
- **Tested:** 2026-12-26, on a root-commit range, an uncommitted range and a Thai file name.

## R2. Score

Write the 5 scores to `<work>/scores.json`, then run the script:

```
{"scores": [
  {"id": "correctness", "score": <0-10>, "max": 10, "weight": 3, "insufficient": <bool>},
  {"id": "completeness", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "claim_accuracy", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "regression_safety", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "simplicity", "score": <0-10>, "max": 10, "weight": 1, "insufficient": <bool>}
], "floorPct": 0.5, "passThreshold": 7.0, "perturb": 0.20}
```
```
python3 <mh>/scripts/_lib/weighted-score.py < <work>/scores.json
```

- **Expect:** JSON with `total`, `pass`, `belowFloor` and `sensitivity`. `pass` is `total >= 7.0` with no scored dimension under 50% of its max. Report `belowFloor` and every insufficient dimension either way.
- **Insufficient:** the dimension leaves both sides of the average (why: `rationale.md`). It is not a zero.
- **Fragile:** `sensitivity.verdictStable: false` means moving a weight by 20% can flip `pass`. Put the clause after the word: "pass (7.3/10, confidence high; fragile: range [6.9, 7.6] under ±20% weight perturbation)".
- **If it fails:** a non-zero exit (a missing field, a non-number, every dimension insufficient) is a hard `fail`. Never add up the total by hand.
- **Tested:** 2026-12-26.

## R3. Checker

1. **Write the brief** from `claude-checker.md`: the scope list and the range, its output block pasted as written. Leave out your claims, notes, scores and any lens report.
2. **Third-party tool in scope:** name its authoritative source in the brief, the installed files of the version the work names, over its web pages. Ask for a cite into that source for each claim about the tool. A claim the source is silent on goes in `checked[]`, marked web-only, with a backticked fetch as evidence.
3. **Priming:** you may name a concrete claim for the checker to test when direct evidence points at it. Then require one `findings[]` entry per named item, its `summary` starting `CONFIRMED:` or `DISPUTED:`.
4. **Snapshot the scope:** `python3 <skill>/scripts/scope-fingerprint.py snapshot <work>/manifest < <work>/scope.txt`.
5. **Dispatch** `Agent` with `subagent_type: "general-purpose"`, `model: "sonnet"`, `effort: "high"`. Codex: `codex.md`.
6. **Compare:** `python3 <skill>/scripts/scope-fingerprint.py compare <work>/manifest`.
7. **Validate:** write the agent's final message to `<work>/checker.txt` exactly as it came, fences included, then
   `python3 <skill>/scripts/check-verdict.py < <work>/checker.txt > <work>/verdict.json`.
8. **Look up the citations** (report-only):
   `python3 <mh>/scripts/_lib/citation_exists.py --root <repo> --diff-paths <work>/paths.txt <work>/verdict.json`.
   Add one `--root` for each other repo in scope and for the authoritative source of item 2.

- **Expect:** item 6 exits 0; item 7 exits 0 and `verdict.json` holds the verdict; item 8 prints `citations exist: N of M resolved`.
- **If it fails:**
  - Item 6, exit 1 (it lists `changed:`, `appeared:`, `disappeared:`) or exit 2 (no usable manifest): rebuild the scope from git and run the checker once more.
  - Item 7, exit 1 on a finished review: send the stderr line to the same agent (`SendMessage`) and ask for the same verdict, corrected, with no new investigation. An unreachable agent, an empty message, no JSON or a refusal: one fresh dispatch.
  - Item 7, exit 2: the checker returned `NEEDS-DECISION`. Report the question as open.
  - Item 8, a `missing` cite: open it yourself and recheck that finding. The printed `(line N)` is the Nth string value of the verdict, not a line of the file, so search `verdict.json` for the cite. It is not proof of fabrication. `ambiguous-or-outside` usually means a `--root` is absent. Exit 2 is a usage error: note it and go on. This item never changes `pass` and never drops a finding.
- **Tested:** 2026-12-26.

## R4. Lenses

Before a wave that starts agents, count the free places by the machine's own rule if it has one, and stay at 4 agents
or fewer. Pick from Playbook § 3, then:

| Lens | Call | Good result |
|---|---|---|
| pstack `interrogate`, `blast-radius` | typed-only, so the Skill tool refuses them. Read `<pstack>/docs/harness/claude-code.md` once, then `<pstack>/skills/<name>/SKILL.md`, and follow it on the range | interrogate: findings that each show a command and its output. blast-radius: the one safety fact, proven or marked unproven |
| Spec and standards | Skill `mattpocock-skills:code-review`, args: `<base>`, the spec's path, and "do not ask; with no issue tracker, skip it". Root-commit range: add "use `git diff <base>`, without `--merge-base`" | `## Standards` and `## Spec` |
| Bugs | Skill `code-review`, args: `medium <base>..HEAD`; no target for uncommitted work. Never `--fix`: step 4 fixes | findings, most severe first |
| UI | ToolSearch `select:mcp__playwright__browser_navigate,mcp__playwright__browser_snapshot,mcp__playwright__browser_click,mcp__playwright__browser_type,mcp__playwright__browser_take_screenshot,mcp__playwright__browser_close`; open the page, do what the claim says, look at the image. Then Skill `web-design-guidelines` with the changed UI files | the claimed state on screen; `file:line` findings |
| SonarQube | `sonar auth status`, then Skill `sonarqube:sonar-quality-gate` with the project key | pass or fail for each condition |
| Codex | `codex exec -s read-only -C <repo> -o <work>/codex.md '<brief>'`, or the machine's sandbox wrapper for it | the report in `codex.md` |

`<pstack>` is the `installPath` that `claude plugin list --json` gives for `pstack`.

- **Check:** the name is in the session's skill listing (pstack: the file exists). Afterwards run R3 item 6 again: a lens must not change the scope.
- **If it fails:** a missing plugin, login, key or quota means that lens did not run. Take the next open row once, or go on without it, and write the lens and the reason under Remaining risks. Never report it as clean.
- **Tested:** 2026-12-26: `code-review` inside a full audit; the `playwright` tools on a blank page; Codex through a sandbox wrapper; `sonar auth status`. **Not run:** the pstack lenses, `mattpocock-skills:code-review`, `web-design-guidelines` and `sonarqube:sonar-quality-gate`; their calls were read from the installed files.

## R5. Sort and fix

1. Two or more reports: Skill `review-triage` over all of them. One report: sort it yourself by Playbook § 5.
2. For each kept finding, name the failure class, then pick the way to fix from Playbook § 6.
3. Behaviour fix: write the test, run it and see it fail, fix, run it and see it pass. Keep both outputs.
   With `mattpocock-skills:tdd`, take the seam from the finding instead of asking for one.
4. Commit each fix alone, by explicit path, by the repo's own commit rules. An order to leave work uncommitted wins.

- **Expect:** each fix has its failure class, its red and green output or another check, and a commit.
- **If it fails:** the test passes before the fix: it does not test the finding. Rewrite it, or drop the finding with that proof.
- **Tested:** 2026-12-26, `review-triage` and `mattpocock-skills:tdd` read. **Not run:** the other skills of Playbook § 6.

## R6. Re-verify

1. Run the tests the fixes touch, then the repo's own full check (in method-harness: `bash scripts/run-gauntlet.sh`).
2. For each fix, read its mechanism for a new regression: search the callers of what it changed.
3. Code fixes: Skill `ponytail:ponytail-review` on the fix commits, as a quick read for an unneeded line or a missed caller. It is your own pass, not independent proof.
4. A fix that touched 2 or more files, or a test: run R3 again, once, over all the fixes together.
5. A fixed hook or installed skill: say whether the running copy has it, or only the repo.

- **Expect:** exit codes, and the number of tests that ran. A suite that skipped everything also exits 0.
- **If it fails:** a check was red before the pass too: show it at `<base>` in a separate worktree, and report it as old.
- **Tested:** 2026-12-26, item 1. **Not run:** item 3.

## R7. Whole picture

**Trigger.** Run it when step 4 fixed 2 or more defects, or exactly 1 whose change touched a function, early-exit path,
return value or emitted string that other code, a test or an outside consumer reads. Count defects, not edits: a fix
and the test that pins it are one. A test of the very behaviour the fix changes, new or already there, is not a reader: R6 re-runs it. Skip on 0 fixes, or on 1 that nothing else reads.

**Dispatch** `Agent` with `subagent_type: "blind-spot-hunter"` (as a plugin: `mh:blind-spot-hunter`) and
`effort: "high"`, on step 1's scope plus every fix commit. The brief:

- says it is a challenge to the system, not a repeat of step 3;
- names each fix and what it was meant to close;
- asks what a fix-by-fix check cannot see: how the fixes act on each other, whether each fix's design is sound, and whether step 5's evidence runs the fixes together or only one at a time;
- says not to reopen what step 3 confirmed or refuted, unless new evidence turns up.

- **Expect:** findings with a trace and a severity, a "Cleared decoys" list, then a verdict line (`CLEAN`, `CLEAN (N dormant: ...)`, or a count by severity) and one line on what it did not check.
- **Then:** findings follow step 4, and a fix made here goes back through R6. It gets no second whole-picture pass: when one seems needed, stop and report the loop. A clean result counts as a result. Dormant findings are reported as deferred, each with what would make it live.
- **If it fails:** an error, an empty reply, a spawn-depth limit, or a reply in another format means the pass **did not run**. Say so under Remaining risks. It is neither "clean" nor "skipped by trigger".
- **Tested:** 2026-12-26, in 2 full audits of small repos, as `mh:blind-spot-hunter`.

## R8. Report

1. Score again (R2) with evidence from after the fixes only.
2. Check your own report before sending it: re-run the command behind each number and each "fixed". Where a claim checker is installed (`~/Codes/Personals/claude-config/scripts/claim-check <file>`), write one `claim:` and `run:` block per claim and one `not-checked:` block, and paste its output.
3. Write the report in the shape of `../SKILL.md` § Final output.
4. Push only when the request or the repo's rules say so. Then confirm the remote has it: `git -C <repo> fetch`, and `git -C <repo> rev-parse HEAD '@{upstream}'` prints one SHA twice.
5. Delete `<work>` and any worktree this run made.

- **Expect:** `<n> of <n> claims hold`, exit 0.
- **If it fails:** the claim is false: fix the work or drop the claim, and never soften the check.
- **Tested:** 2026-12-26, `claim-check`.

## R9. When a tool fails

Find the cause, try the listed way once, then take the fallback and name the switch in the report.

| Symptom | Cause | Do |
|---|---|---|
| `can't open file '.../scripts/_lib/...'` | the path was joined through the symlink as text | use `<mh>` from R1, not `<skill>/../../..` |
| `${CLAUDE_SKILL_DIR}` shows up in a command | the skill was read by path, or runs in Codex | write `<skill>` out in full |
| `unknown skill`, or a refusal that says typed-only | wrong prefix, or a typed-only skill | check the session's listing; typed-only: read its `SKILL.md` by path |
| `Agent type not found` for `blind-spot-hunter` | it is named by how it was installed | try `mh:blind-spot-hunter`; still missing: a `general-purpose` agent whose brief starts with the text of `<mh>/agents/blind-spot-hunter.md` |
| The agent limit or the login's limit is reached | too many agents, or quota | keep the checker, drop the lenses |
| `check-verdict.py` finds two verdicts | the agent quoted the sample | ask the same agent for the one object only (R3) |
| A command is denied by a sandbox or a permission rule | the machine's policy | do not work around it; report what stays unchecked |
