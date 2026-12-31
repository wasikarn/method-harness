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
3. List the changed paths:
   `python3 <skill>/scripts/scope-paths.py --repo <repo> --work <work> --first <first-sha>`.
   Only uncommitted work: `--uncommitted` in place of `--first <first-sha>`. Add `--also <path>` for each file the pass changed outside the repo: settings, memory store, a sibling repo's file.
4. Write down the `<base>` it prints. It writes `<work>/paths.txt` (relative, for the citation check) and `<work>/scope.txt` (absolute, for the fingerprint).
5. **To list the scope again** after drift or after fixes: the same command with `--base <base>` in place of `--first`, and the same `--also` paths.
6. Collect the claims: commit messages (`git -C <repo> log --format='%h %s%n%b' <base>..HEAD`), docs, replies, and the request itself.
7. List the shortcuts the pass added: `git -C <repo> diff <base> | grep -nE '^\+.*(#|//|--|\*) *(shortcut|ponytail):'`. Search the untracked files for the same comment. No output is fine.

- **Expect:** exit 0 and a path count. Exit 1: nothing changed. Exit 2: a git or usage error, named on stderr.
- **Check:** search tracked files for each renamed or removed name: `git -C <repo> grep -n '<old name>'`. A hit outside `paths.txt` is a candidate finding.
- **If it fails:** no session start time: take the commit before the first one that serves the request, and say which.
- **Tested:** 2026-12-26, on root-commit, uncommitted and normal ranges, with Thai file names (`tests/skills/test-deep-audit-scope-paths.sh`).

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
- **Claim accuracy after the fixes:** a claim that was false when made stays false; a fix does not raise this row. When that alone keeps the verdict at fail, say so in the verdict line: the claims failed, and what state the fixed code is in.
- **Insufficient:** the dimension leaves both sides of the average (why: `rationale.md`). It is not a zero.
- **Fragile:** `sensitivity.verdictStable: false` means moving a weight by 20% can flip `pass`. Put the clause after the word: "pass (7.3/10, confidence high; fragile: range [6.9, 7.6] under ±20% weight perturbation)".
- **If it fails:** a non-zero exit (a missing field, a non-number, every dimension insufficient) is a hard `fail`. Never add up the total by hand.
- **Tested:** 2026-12-26.

## R3. Checker

1. **Write the brief** from `claude-checker.md`: the scope list and the range, its output block pasted as written. Leave out your claims, notes, scores and any lens report.
2. **Third-party tool in scope:** name its authoritative source in the brief, the installed files of the version the work names, over its web pages. Ask for a cite into that source for each claim about the tool. A claim the source is silent on goes in `checked[]`, marked web-only, with a backticked fetch as evidence.
3. **Priming:** you may name a concrete claim for the checker to test when direct evidence points at it. Then require one `findings[]` entry per named item, its `summary` starting `CONFIRMED:` or `DISPUTED:`.
4. **Snapshot the scope:** `python3 <skill>/scripts/scope-fingerprint.py snapshot <work>/manifest < <work>/scope.txt`.
   A scope file outside git that another session can edit: first `mkdir -p <work>/frozen && cp <file>... <work>/frozen/`, put the copies in place of the live paths in `scope.txt` and in the brief, and `cmp` each copy with its live file after item 8. A difference is another session's edit: read it before you fix. Copy again before each later checker.
5. **Dispatch** `Agent` with `subagent_type: "general-purpose"`, `model: "sonnet"`, `effort: "high"`. Codex: `codex.md`.
6. **Compare:** `python3 <skill>/scripts/scope-fingerprint.py compare <work>/manifest`.
7. **Validate** the raw final message straight from the agent's log, with the `agentId` the dispatch returned:
   `python3 <skill>/scripts/check-verdict.py --agent-log "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/*/subagents/agent-<agentId>.jsonl > <work>/verdict.json`.
   No such log (Codex): write the message to `<work>/checker.txt` exactly as it came, fences included, and pass it on stdin.
8. **Look up the citations** (report-only):
   `python3 <mh>/scripts/_lib/citation_exists.py --root <repo> --diff-paths <work>/paths.txt <work>/verdict.json`.
   Add one `--root` for each other repo in scope and for the authoritative source of item 2.

- **Expect:** item 6 exits 0; item 7 exits 0 and `verdict.json` holds the verdict; item 8 prints `citations exist: N of M resolved`.
- **If it fails:**
  - Item 6, exit 1 (it lists `changed:`, `appeared:`, `disappeared:`) or exit 2 (no usable manifest): list the scope again (R1 item 5), snapshot, and run the checker once more.
  - Item 7, exit 1 with `usage:` or `cannot read the agent log`: the call is wrong, not the verdict. Fix the path; send the agent nothing.
  - Item 7, exit 1 on a finished review: send the stderr line to the same agent (`SendMessage`) and ask for the same verdict, corrected, with no new investigation. An unreachable agent, an empty message, no JSON or a refusal: one fresh dispatch.
  - `scope_ok: false` while item 6 exits 0: a scope file changed and changed back during the run, so nobody knows which bytes were read. One fresh dispatch.
  - `unexpected_files` not empty, whatever item 7's exit code: open each path. A cache, a gitignored build output or the checker's own temp file outside the repo is a note, anything else is a finding. Only when item 7 exited 0 with `scope_ok: true`, `pass: false` with no findings and only such notes counts as a clean pass.
  - Item 7, exit 2: the checker returned `NEEDS-DECISION`. Report the question as open.
  - Item 8, a `missing` cite: open it yourself and recheck that finding. The printed `(line N)` is the Nth string value of the verdict, not a line of the file, so search `verdict.json` for the cite. It is not proof of fabrication. `ambiguous-or-outside` means a `--root` is absent, or the path has a space or a non-Latin letter, which the script cannot read. Exit 2 is a usage error: note it and go on. This item never changes `pass` and never drops a finding.
- **Tested:** 2026-12-29.

## R4. Lenses

Before a wave that starts agents, count the free places by the machine's own rule if it has one, and stay at 4 agents
or fewer. Pick from Playbook § 3, then:

| Lens | Call | Good result |
|---|---|---|
| pstack `interrogate`, `blast-radius` | typed-only, so the Skill tool refuses them. Read `<pstack>/docs/harness/claude-code.md` once, then `<pstack>/skills/<name>/SKILL.md`, and follow it on the range; `interrogate` also needs `<pstack>/skills/arena/SKILL.md`, Phases A, B and F. Read each file in its own call, so that one denied read is easy to name | interrogate: findings that each show a command and its output. blast-radius: the one safety fact, proven or marked unproven |
| Spec and standards | Skill `mattpocock-skills:code-review`, args: `<base>`, the spec's path, and "do not ask; with no issue tracker, skip it". Root-commit range: add "use `git diff <base>`, without `--merge-base`" | `## Standards` and `## Spec` |
| Bugs | Skill `code-review`, args: `medium <base>..HEAD`; no target for uncommitted work. Never `--fix`: step 4 fixes | findings, most severe first |
| UI | ToolSearch `select:mcp__playwright__browser_navigate,mcp__playwright__browser_snapshot,mcp__playwright__browser_click,mcp__playwright__browser_type,mcp__playwright__browser_press_key,mcp__playwright__browser_handle_dialog,mcp__playwright__browser_evaluate,mcp__playwright__browser_take_screenshot,mcp__playwright__browser_close`; open the page, do what the claim says, look at the image, and use only the keyboard for a keyboard claim. Then Skill `web-design-guidelines` with the changed UI files | the claimed state on screen; `file:line` findings |
| SonarQube | `sonar auth status`, then Skill `sonarqube:sonar-quality-gate`, args: the project key, and "do not ask, and do not run sonar-integrate" | the gate `status`: `OK` or `ERROR`, with the failing conditions |
| Codex | `codex exec -s read-only -C <repo> -o <work>/codex.md '<brief>'`, or the machine's sandbox wrapper for it | the report in `codex.md` |

`<pstack>` is the `installPath` that `claude plugin list --json` gives for `pstack`.

- **UI, serve the app:** from a copy, never the audited repo, with a scratch database. When `next dev` restarts in a loop on `EMFILE`, use `next build` and `next start`. Stop the servers at the end.
- **SonarQube, read `status`, not the exit code:** `sonar quality-gate status` exits 1 for `NOT_COMPUTED` (no gate result yet) and for a wrong or missing project key too. Those mean the lens did not run, not that the gate failed.
- **Check:** the name is in the session's skill listing (pstack: the file exists). Afterwards run R3 item 6 again: a lens must not change the scope.
- **If it fails:** a missing plugin, login, key or quota means that lens did not run. Take the next open row once, or go on without it, and write the lens and the reason under Remaining risks. Never report it as clean.
- **Tested:** 2026-12-26, inside full audits: both pstack lenses, `mattpocock-skills:code-review`, `code-review`, the `playwright` tools and `web-design-guidelines`. In those runs `interrogate` and `playwright` found defects the checker missed; `web-design-guidelines` and `mattpocock-skills:code-review` only confirmed its findings. Outside an audit: `sonarqube:sonar-quality-gate`, with a project and without one, and the Codex call through a sandbox wrapper. **Not run:** the SonarQube row inside an audit, since no audited repo had a project.

## R5. Sort and fix

1. Two or more reports: Skill `review-triage` over all of them. One report, or no such skill: sort them yourself by Playbook § 5.
2. For each kept finding, name the failure class, then pick the way to fix from Playbook § 6.
3. Behaviour fix: write the test, run it and see it fail, fix, run it and see it pass. Keep both outputs.
   With `mattpocock-skills:tdd`, take the seam from the finding instead of asking for one.
4. Commit each fix alone, by explicit path, by the repo's own commit rules. An order to leave work uncommitted wins. So does a file that held uncommitted work before the audit: fix it in place, leave it uncommitted, and say so. `Author identity unknown`: pass the repo's last author with `git -c user.name=... -c user.email=...` for each commit, and leave the config alone.

- **Expect:** each fix has its failure class, its red and green output or another check, and a commit.
- **If it fails:** the test passes before the fix: it does not test the finding. Rewrite it, or drop the finding with that proof.
- **Tested:** 2026-12-26, in 8 full audits, one of them with `review-triage`. **Not run:** the skills of Playbook § 6; each audit fixed by hand.

## R6. Re-verify

1. Run the tests the fixes touch, then the repo's own full check (in method-harness: `bash scripts/run-gauntlet.sh`).
2. For each fix, read its mechanism for a new regression: search the callers of what it changed.
3. Code fixes: Skill `ponytail:ponytail-review` on the fix commits, as a quick read for an unneeded line or a missed caller. It is your own pass, not independent proof.
4. A fix that touched 2 or more files, or a test: list the scope again (R1 item 5), then run R3 once more, the brief naming `<last commit before the fixes>..HEAD` as the range, over all the fixes together.
5. A fixed hook or installed skill: say whether the running copy has it, or only the repo.

- **Expect:** exit codes, and the number of tests that ran. A suite that skipped everything also exits 0.
- **If it fails:** a check was red before the pass too: show it at `<base>` in a separate worktree, and report it as old.
- **Tested:** 2026-12-26, in 8 full audits; item 3 in some of them.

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
- **Then:** findings follow step 4, and a fix made here goes back through R6, with one last checker run over all the fixes. It gets no second whole-picture pass: when one seems needed, stop and report the loop. A clean result counts as a result. Dormant findings are reported as deferred, each with what would make it live.
- **If it fails:** an error, an empty reply, a spawn-depth limit, or a reply in another format means the pass **did not run**. Say so under Remaining risks. It is neither "clean" nor "skipped by trigger".
- **Tested:** 2026-12-26, in full audits, as `mh:blind-spot-hunter` and as `blind-spot-hunter`.

## R8. Report

1. Score again (R2) with evidence from after the fixes only. In the no-verdict form, skip this.
2. Check your own report before sending it: re-run the command behind each number and each "fixed". When this machine has a claim checker (its global instructions name it, such as `claim-check <file>`), run the claims through it and paste its output.
3. Write the report in the shape of `../SKILL.md` § Final output.
4. Push only when the request or the repo's rules say so. Then confirm the remote has it: `git -C <repo> fetch`, and `git -C <repo> rev-parse HEAD '@{upstream}'` prints one SHA twice.
5. Delete `<work>` and any worktree this run made.

- **Expect:** every re-run command prints what the report says.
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
