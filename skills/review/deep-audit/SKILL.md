---
name: deep-audit
description: "Deep-audit: post-implementation audit: verify every claim, score before/after, fix gaps, re-score. Use after an implementation pass. Not for first-pass review (/code-review)."
model: inherit
effort: xhigh
---

# Deep audit

Audit everything implemented or changed in this session as if someone else built it. The
session output is a set of claims; each one is true only once evidence outside the model's own
memory says so.

- `references/playbook.md`: how deep to go, and which installed skill or plugin joins a step. **Read it before step 1.**
- `references/runbook.md`: the call, the expected result, the check and the fallback of each step (R1 to R9). **Open each step's section when the step starts.**
- `<skill>` in both files is `${CLAUDE_SKILL_DIR}` (if that shows as a placeholder: the folder that holds this file).

**In Codex.** Read `references/codex.md` first.

## 1. Reconstruct scope from the tree, not from memory (R1)

Scope is what git shows, since a compacted session remembers a retelling, not the work. Find the
session's first commit, then list every changed path with `scripts/scope-paths.py`: committed, uncommitted, and
edited outside git (memory store, settings, sibling repos). A plan's file list is a claim: re-sweep tracked
files with a fresh grep for the changed names and paths. Trace the diff end to end, noting
assumptions, implicit behaviour, and anything claimed but never run. Set the depth (Playbook § 2).
Done when every changed file is listed with the session's claim and your own note.

## 2. Score the baseline on the fixed rubric (R2)

Score each dimension 0–10 from evidence, same rubric every run so runs compare.

| dimension | weight | evidence that earns the score |
|---|---|---|
| Correctness | 3 | tests, checks, or a reproduced command exit code |
| Completeness | 2 | every item of the request traced to a file or an explicit "left out" |
| Claim accuracy | 2 | each claim in commits, docs, and replies re-run or re-read; scored on whether it was true when made (later evidence is current-state work) |
| Regression safety | 2 | gauntlet or equivalent green; sibling callers of changed code checked |
| Simplicity | 1 | no abstraction, file, or line without a caller or a reader |

Read evidence in the operating-model order: deterministic result, this run's trajectory,
rollback history, model confidence last. A dimension with no evidence is **insufficient
evidence**, never a guessed score (Rule 5). The model writes scores and reasons;
`scripts/_lib/weighted-score.py` does the arithmetic, pass/fail and renormalization, and fails closed.

## 3. Hunt gaps with a fresh-context checker (R3), then the open lens (R4)

The maker never grades its own work (`operating-model.md`). Load `references/claude-checker.md` for the brief:
what it holds, what it withholds, and the verdict contract.

**Dispatch** a Claude `general-purpose` agent (not `Explore`, which only reads excerpts) with
`model: "sonnet"`, `effort: "high"`. Fingerprint the scope before and after with
`scripts/scope-fingerprint.py`; drift means rebuild the scope from git and re-run once.

**Accept the result only if all of:** the agent's raw final message validates through
`scripts/check-verdict.py` (six fields `{contract_version, pass, findings[], checked[], scope_ok,
unexpected_files[]}`, **`checked[]` non-empty**, citation-shaped `evidence`), and it shows real
review evidence (cited findings or a legitimate zero-findings pass) without saying it could not
finish. Exit 0 = accept; exit 1 = reject; exit 2 = a `NEEDS-DECISION` escalation, surfaced to the
operator as an open question. `pass: false` **with evidenced findings is a successful run**.

**On any other outcome, retry once** (R3 says when to ask the same agent and when to dispatch afresh).
**No valid result, or still unstable after that retry, hard-forces the Final Verdict to fail,
reason "verification incomplete"**, over any rubric total. Say this means the audit could not
verify the work, not that the work is wrong. Fix every finding you do have, whatever its source
(steps 4 to 6), then report in the **no-verdict form** of Final output.

**Check the citations exist (report-only)** with `scripts/_lib/citation_exists.py`. Report "citations exist: N of M"
(never "verified") under Final output item 4. It never changes `pass` and never drops a finding.

**Lens.** Run every lens the table in Playbook § 3 picks, up to the depth's limit; the checker's own
trace does not close a row. Name the picked rows in the report. A lens that could not run is a
remaining risk; it never replaces the checker or changes the hard-fail rule.

Reconcile every report with your own findings: keep only those with a concrete trigger (drop "consider X"), rank
by severity, impact, likelihood, confidence, effort. Zero survivors is valid when evidence shows it.

## 4. Fix (R5)

Apply every ranked finding inside the session's scope; report, not apply, one that is out of
scope or needs its own decision. Each fix names its failure class (Rule 3: missing_context,
bad_tool_contract, missing_guardrail, weak_verification), lands test-first where a test can
express it (red on pre-fix code is part of the evidence), and carries a quality rationale; a
change that only moves the score is left out. Zero fixes: skip to step 7, baseline as both scores.

## 5. Re-verify (R6)

- Re-run the tests and checks the fixes touch, plus the repo gate (`scripts/run-gauntlet.sh` or equivalent).
- Check each fix's mechanism for a new regression before calling its dimension resolved (a test that only
  documents the new behaviour hides one); close a cheap self-inflicted one in the same pass.
- When any fix touched 2+ files or a test, re-run step 3's checker once over the union of all fixes (Rule 4), and once
  more only if step 6 leads to a fix.
- **Stop** when the same step fails twice for one reason, or at a third round of fixes: go to step 7 and report the
  loop and what is still open.
- A hook or installed skill fix is a repo claim; say whether evidence also covers the running copy.

## 6. Whole-picture adversarial challenge, when step 4's fixes can interact (R7)

Run when step 4 fixed 2+ defects, or 1 whose change something else reads; skip on 0 fixes or 1
fully local fix (exact trigger: R7). Dispatch the existing `blind-spot-hunter` agent with
`effort: "high"` against the **combined delta** (step 1's scope plus every step 4 fix commit).
A dispatch that failed did not run: report it so, never as clean or skipped.

## 7. Re-score on the same rubric (R2)

Without an accepted checker verdict, skip this step whichever line sent you here.
Report before, after, absolute delta and percentage per dimension and overall (near a zero
baseline, delta only). Only post-change evidence beating the baseline counts; say why when unmoved.

## Final output (R8)

Line one is the **Final Verdict**: pass or fail with reason and confidence. Step 3's hard-fail
override wins over the total; total and pass/fail are copied from `weighted-score.py`. When
`sensitivity.verdictStable` is `false`, add the fragility clause **after** the pass/fail word
(R2). Then:

1. Baseline score (per dimension, weighted total)
2. Findings, each marked by source (step 3's checker, a lens by name, step 6's pass when it ran, or your own)
3. Changes made, each with its failure class
4. Verification evidence (commands and exit codes)
5. Final score and before → after
6. Findings not fixed: for each, `path:line`, what goes wrong and when, why it was left, and the next step; "none" when there are none
7. Remaining risks, lenses that could not run, **insufficient evidence** dimensions, and the scope boundary: the audit
   covers the diff it was pointed at, not the neighbourhood around it

**No-verdict form**, whenever step 3's override holds, step 5's re-run of the checker included. Line one is
"fail, verification incomplete" with the reason, and the report shows no rubric number anywhere: no dimension,
total, delta or range. Items 1 and 5 say "not scored". Item 2 keeps every finding from any source it names,
with the revision that source saw, and says which revision went unchecked. With none
it says "not checked", never "no findings": your own pass is not the blind one.

When only a busy machine or a usage limit stopped the checker, set one wake-up if this host gives you a scheduler you may
use and every change in the repo is committed on a branch that stays. Its prompt names the repo's main
checkout (R8 deletes this run's worktree), the commit range, and each path outside git with its `sha256`, to compare before the review. Say when it runs. Otherwise say "checker not scheduled".

Write it for a reader who did not watch the session.
