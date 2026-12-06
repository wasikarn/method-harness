---
name: deep-audit
description: "Deep-audit: post-implementation audit: verify every claim, score before/after, fix gaps, re-score. Use after an implementation pass. Not for first-pass review (/code-review)."
model: inherit
effort: xhigh
---

# Deep audit

Audit everything implemented or changed in this session as if someone else built it. The
session output is a set of claims; each one is true only once evidence outside the model's own
memory says so. Every Agent call below passes `effort: "high"`; the `general-purpose` checker
also passes `model: "sonnet"` (review runs sonnet/high; unpinned, it ran on the session's Opus).

**In Codex.** Read `references/codex.md` first.

## 1. Reconstruct scope from the tree, not from memory

Scope is what git shows, since a compacted session remembers a retelling, not the work. Find
the session's first commit from the reflog or the session start time, then list:

```bash
git log --oneline --since="<session start>"        # or <first-sha>^..HEAD
git diff <first-sha>^..HEAD --stat; git status --porcelain
```

Uncommitted-only work is the diff alone; add files edited outside git (memory store, settings,
sibling repos) by name. A plan's file list is a claim: re-sweep tracked files with a fresh grep
for the changed names and paths. Trace the diff end to end, noting assumptions, implicit
behaviour, and anything claimed but never run. Done when every changed file is listed with the
session's claim and your own note.

## 2. Score the baseline on the fixed rubric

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
`scripts/_lib/weighted-score.py` does the arithmetic, pass/fail and renormalization. **Load
`references/scoring.md` before scoring**: the exact call, floors, and fail-closed exits.

## 3. Hunt gaps with a fresh-context checker

The maker never grades its own work (`operating-model.md`). **Load `references/claude-checker.md` first**: the brief's
contents, what it withholds, and the verdict contract. When the artifact describes a third-party
tool, or you prime the brief with a claim you can name, also read
`references/third-party-and-priming.md`. The skill dir is a symlink: open a `../../../docs/...`
path through `realpath "${CLAUDE_SKILL_DIR}/../../../docs/reference/<file>"`.

**Fingerprint scope** with `scripts/scope-fingerprint.py`: snapshot before dispatch, compare
after; drift means rebuild scope from git and re-run once (`references/scope-fingerprint.md`).

**Dispatch** a Claude `general-purpose` agent (not `Explore`, which only reads excerpts) with `model: "sonnet"`, `effort: "high"`.

**Accept the result only if all of:** the agent's raw final message validates through
`scripts/check-verdict.py` (six fields `{contract_version, pass, findings[], checked[], scope_ok,
unexpected_files[]}`, **`checked[]` non-empty**, citation-shaped `evidence`), and it shows real
review evidence (cited findings or a legitimate zero-findings pass) without saying it could not
finish:
```
python3 "${CLAUDE_SKILL_DIR}/scripts/check-verdict.py" <<< "$AGENT_FINAL_MESSAGE"
```
Exit 0 = accept; exit 1 = reject; exit 2 = a `NEEDS-DECISION` escalation, surfaced to the
operator as an open question. `pass: false` **with evidenced findings is a successful run**.

**On any other outcome, retry once.** A reject of a finished review (wrong keys, uncited evidence)
goes back to the same agent (`SendMessage`): paste the script's stderr line and ask it to re-emit
the same verdict fixed, with no new investigation. An agent you cannot reach, an empty message, no
JSON, or a refusal in prose gets a fresh dispatch with the same brief, `model: "sonnet"`, `effort: "high"`.

**No valid result, or still unstable after that retry, hard-forces the Final Verdict to fail,
reason "verification incomplete"**, over any rubric total. Say this means the audit could not
verify the work, not that the work is wrong.

**Check the citations exist (report-only).** Save the accepted stdout to `$VERDICT`, then:
```
git diff --name-only --no-renames <first-sha>^ > "$DIFFPATHS"
python3 "${CLAUDE_SKILL_DIR}/../../../scripts/_lib/citation_exists.py" --root <repo-root> --diff-paths "$DIFFPATHS" "$VERDICT"
```
Report "N of M citations exist" (never "verified") under Final output item 4. It
never changes `pass` and never drops a finding. Labels, roots, a `missing` cite: `references/citation-check.md`.

Reconcile with your own findings: keep only those with a concrete trigger (drop "consider X"), rank
by severity, impact, likelihood, confidence, effort. Zero survivors is valid when evidence shows it.

## 4. Fix

Apply every ranked finding inside the session's scope; report, not apply, one that is out of
scope or needs its own decision. Each fix names its failure class (Rule 3: missing_context,
bad_tool_contract, missing_guardrail, weak_verification), lands test-first where a test can
express it (red on pre-fix code is part of the evidence), and carries a quality rationale; a
change that only moves the score is left out. Zero fixes: skip to step 7, baseline as both scores.

## 5. Re-verify

- Re-run the tests and checks the fixes touch, plus the repo gate (`scripts/run-gauntlet.sh` or equivalent).
- Check each fix's mechanism for a new regression before calling its dimension resolved (a test that only
  documents the new behaviour hides one); close a cheap self-inflicted one in the same pass.
- When any fix touched 2+ files or a test, re-run step 3's checker once over the union of all fixes (Rule 4).
- A hook or installed skill fix is a repo claim; say whether evidence also covers the running copy.

## 6. Whole-picture adversarial challenge (when step 4's fixes can interact)

Run when step 4 fixed 2+ defects, or 1 whose change something else reads; skip on 0 fixes or 1
fully local fix (exact trigger: `references/whole-picture-brief.md`). Dispatch the existing
`blind-spot-hunter` agent with `effort: "high"` against the **combined delta** (step 1's scope
plus every step 4 fix commit). **Load that brief file before dispatching**, and
`references/whole-picture-results.md` when it returns.

## 7. Re-score on the same rubric

Report before, after, absolute delta and percentage per dimension and overall (near a zero
baseline, delta only). Only post-change evidence beating the baseline counts; say why when unmoved.

## Final output

Line one is the **Final Verdict**: pass or fail with reason and confidence. Step 3's hard-fail
override wins over the total; total and pass/fail are copied from `weighted-score.py`. When
`sensitivity.verdictStable` is `false`, add the fragility clause **after** the pass/fail word
(`references/scoring.md`). Then:

1. Baseline score (per dimension, weighted total)
2. Findings, each marked by source (step 3's checker, step 6's pass when it ran, or your own)
3. Changes made, each with its failure class
4. Verification evidence (commands and exit codes)
5. Final score and before → after
6. Remaining risks, **insufficient evidence** dimensions, and the scope boundary: the audit
   covers the diff it was pointed at, not the neighbourhood around it

Write it for a reader who did not watch the session.
