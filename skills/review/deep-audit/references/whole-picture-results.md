# deep-audit: step 6 results

Moved from `SKILL.md` step 6 unchanged, except "the reference above" now names `whole-picture-brief.md`.

Findings from this pass follow step 4's **Fix** rule: in-scope ones are applied and reported,
the rest are reported. Any fix made here re-enters step
5 (re-verify) before the final re-score in step 7; this step's own fixes do not get a second
whole-picture pass on top (Rule 4's 3-round stop applies here too — if the fixes from this step
seem to need another combined-fix check, stop and report the loop instead of continuing
indefinitely).

A clean result from this pass (`CLEAN` or `CLEAN (N dormant: ...)`, per the agent's own output
contract) is reported the same way step 3's zero-findings pass is: a legitimate outcome, not a
skipped check. Report its dormant findings as deferred, each with what would make it live; they
are not applied. A failed dispatch
is neither: it did not run, and the Final output says so (see `whole-picture-brief.md`).
