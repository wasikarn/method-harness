# deep-audit: step 6 whole-picture brief and failed dispatch

Read when step 4 fixed at least one defect: the trigger below decides whether step 6 runs.

## Trigger

Run step 6 when step 4 fixed 2+ defects, OR fixed exactly 1 defect whose change touched a
function, early-exit path, return value, or emitted string that other code, a test, or an
out-of-scope consumer reads. Count defects, not changes: a code change and the test that pins it
are one fix. A test of the very behaviour the fix changes (new from step 4 or already there) is
not a reader; step 5 re-runs it. Skip only when step 4 fixed 0 defects, or its 1 fix was fully
local (nothing else reads what it changed): step 3's checker already covers a fully local single
fix point-by-point. Why the trigger is not a bare fix count: `rationale.md`. Reuse
`blind-spot-hunter`; do not write a new agent for this.

## Framing the brief

Frame the brief explicitly as a system-level challenge, not a repeat of step 3: name each
individual fix and what it was supposed to close, then ask directly for what a fix-by-fix
re-check structurally cannot see — interaction/emergent bugs between the fixes, whether each
fix's underlying design decision is sound and not just correctly implemented, and whether step
5's re-verification evidence actually exercises the fixes *together* or only individually. Tell
it explicitly not to re-litigate a finding step 3's checker already confirmed or refuted unless
new evidence surfaces.

## When the dispatch fails

If the dispatch itself fails to return a usable result (the agent errors, returns empty, is
denied by `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH` when this skill is itself running inside an
already-dispatched subagent, or otherwise doesn't produce the finding/CLEAN format it defines),
this step did not run — say so plainly under Remaining risks in the Final output (item 6), the
same way step 3's hard-fail path is distinguished from a real pass. Never let a failed dispatch
read the same as "skipped by trigger" or "clean" in the final report.
