This repo runs under `mh@wasikarn` (Claude Code). Its full doctrine is `CLAUDE.md` +
`docs/METHODOLOGY.md`; the parts that bind you too: (1) the decision-sizing triad before any
non-trivial change — one-way door? blast radius? riskiest assumption? — (2) a requirement is
a claim to test, not a truth to obey: name what's ambiguous, missing, or assumed before
touching code, (3) a bug fix starts with a failing test, the test passing is done. The repo
has no gates (no git hooks, no PreToolUse guards): run `bash scripts/run-gauntlet.sh` before
merging a change that can break something.
