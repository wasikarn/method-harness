# deep-audit: step 2 scoring call, perturb and insufficient dimensions

Load before scoring at step 2.

## The call

```
python3 "${CLAUDE_SKILL_DIR}/../../../scripts/_lib/weighted-score.py" <<< '{"scores": [
  {"id": "correctness", "score": <0-10>, "max": 10, "weight": 3, "insufficient": <bool>},
  {"id": "completeness", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "claim_accuracy", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "regression_safety", "score": <0-10>, "max": 10, "weight": 2, "insufficient": <bool>},
  {"id": "simplicity", "score": <0-10>, "max": 10, "weight": 1, "insufficient": <bool>}
], "floorPct": 0.5, "passThreshold": 7.0, "perturb": 0.20}'
```
`pass` in the output is `total >= 7.0` with no scored dimension under 50% of its own max (`5`);
report `belowFloor` and any insufficient-evidence dimensions to the operator either way, so a
wrong hand sum never reaches a Final Verdict. **The script fails closed:** malformed input (a
missing field, a non-numeric score, or every dimension flagged insufficient) exits non-zero with
a reason on stderr; treat that as a hard `fail`, never as license to compute the total by hand.

## Perturb and insufficient

`perturb` runs a weight-sensitivity check: every scored weight is independently moved ±20%, and
the output's `sensitivity.verdictStable` says whether `pass` can flip anywhere in that box. `false`
means the total is closer to the threshold than the bare number reads — report it (see Final
output in `SKILL.md`), don't silently drop it.
An `insufficient`-flagged dimension is dropped from both the numerator and the denominator
(why: `rationale.md`).

## Fragile verdict wording

When `sensitivity.verdictStable` is `false`, the fragility clause goes **after** the pass/fail
word, e.g. "pass (7.3/10, confidence high; fragile — range [6.9, 7.6] under ±20% weight
perturbation)", never before it, so the grader contract (`Final Verdict… (pass|fail)`) keeps
matching.
