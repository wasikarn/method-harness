# deep-audit: step 2 perturb and insufficient dimensions

Moved from `SKILL.md` step 2 unchanged, except the links now resolve from this folder.

`perturb` runs a weight-sensitivity check: every scored weight is independently moved ±20%, and
the output's `sensitivity.verdictStable` says whether `pass` can flip anywhere in that box. `false`
means the total is closer to the threshold than the bare number reads — report it (see Final
output in `SKILL.md`), don't silently drop it.
An `insufficient`-flagged dimension is dropped from both the numerator and the denominator
(why: `rationale.md`).
