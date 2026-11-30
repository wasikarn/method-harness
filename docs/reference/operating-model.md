# Operating model

Three ideas hold the plugin up. Everything else is a consequence.

## 1. Advice, not gates

mh ships no deny or ask gates (owner order, 2026-11-30): no `PreToolUse` guards, no
`SubagentStop` verdict check, no git hooks and no merge gate. Every rule is advice:
METHODOLOGY.md text, skill prose, agent guardrails. Advice is honest about being advice; no doc
claims a check enforces a rule.

`sensor:bash:output-redact` rewrites output and blocks nothing: a `PostToolUse` hook that replaces
vendor-shaped credential tokens (`hooks/sensors/_secret_patterns.py`, with the word boundary dropped
at both ends, and whole PEM blocks: a header with a key body under it, through the END line
or the last body line) in Bash stdout/stderr (`updatedToolOutput`) and in the
text blocks of an MCP tool's result, including an embedded resource's text
(`updatedMCPToolOutput`, matcher `mcp__.*`), with `[REDACTED:<kind>]`. It is best-effort: a
token outside those shapes, one split across stdout and stderr, Read output, a
`run_in_background` run's output file (read back through Read), and an MCP result that is
not a list of content blocks (a dict with `structuredContent`) or a non-text block pass
through unredacted. On an error or a timeout the original output stays visible (fail-open;
exit 1, invalid JSON, exit 2 and a timeout probed for Bash on CC 2.1.307, GH #534; MCP
shares the code path and is not separately probed). A foreground Bash output over 30 KB is
saved to its file already redacted; that was not probed for MCP.

## 2. The maker never grades its own work

An LLM cannot reliably judge output it produced in the same context — self-preference bias is
structural, not a capability gap that shrinks as models improve (2026 benchmarks still find
frontier models giving their own model family 75-84% win rates in self-judged comparisons; see
`docs/research/autonomous-loop-doctrine-drilldown-2026-09-28.md` Finding 2a for sources). So:

- A builder that touched 2+ files or a test gets a fresh-context validator (METHODOLOGY Rule 4).
- Reviewer agents are read-only (`harness-audit` check 32) and return findings, never a verdict
  that ships the work by fiat.
- Every `harness-audit` check has a fires/silent pair in `tests/skills/harness-audit/` (fixture
  pairs; check 43 varies the budget env against the clean fleet, with the ceiling pinned);
  a full run WARNs when a top-level surface dir (`agents/`, `skills/`, `hooks/`) is missing. An
  empty surface dir still passes its checks vacuously; the guard names only the missing dir.
- The three review agents (`plan-reviewer`, `blind-spot-hunter`, `requirement-analyst`) have a planted-defect case and a clean control each
  under `evals/`, in `claude plugin eval`'s native layout, graded on their own Output Format
  (`evals/README.md`). The other agents with cases are `backend-architect`
  and `ideate-critic`; the skills are `code-architect`, `performance-optimizer`, `ste-lint`,
  `harness-audit`, `memory-lint`, `deep-audit`, `compliance-audit`, `idea-audit`, `learn`,
  `post-mortem`, `cost-report`, `ideate`, and `model-bench`, so every
  skill and agent has cases. Three doctrine subjects grade a METHODOLOGY rule on a plain prompt that names no skill:
  `rule4` (a bug fix), `rule1` (a one-way-door release against a reversible bump, a vague dev-database cleanup that is destructive or safe, and a silent loss with no warning) and `rule13`
  (stage by path, and ticket text kept out of a subagent's brief). One more subject, `blind`, holds plain tasks
  written by agents that never read the doctrine; most compare the session with and without mh, while the
  `ab-wfr-*` cases run bare only, as a headroom check (`evals/README.md`).
  Its three `ab-sfh-*` cases are the blind A/B that turned the former `silent-failure-hunter` agent into
  `docs/reference/silent-failure-review.md`.
  The `headroom` subject is plain
  tasks written blind to the plugin, where a careful engineer scores 1.0: `hr-*` (topics picked by a session that
  had read the doctrine, so regression guards only), `fb-*` (fair-blind: topics also picked blind) and `fh-*`
  (fair-hard: 15-40 file repos with a trap two hops from the prompt, graded on the final files). `tests/evals/test-eval-subjects-doc.sh` fails when
  this list and the subjects under `evals/` disagree. Count drifts as suites are added; recompute with
  `find evals -mindepth 1 -maxdepth 1 -type d ! -name results | wc -l` rather than trust a
  literal number here (`evals/README.md`). The runner is early-access gated;
  `tests/evals/test-eval-cases.sh` keeps the cases loadable until it opens and proves every
  regex grader against its fixture or verdict sample.
- A finding from a reviewer/checker (`blind-spot-hunter`, any Rule-4
  validator) is not self-authorizing: applying its fix still needs the human's own
  confirm-then-fix gate, even when the finding is clearly real and the same session already ran
  one such gate earlier in the same audit. This has lapsed under task momentum twice
  (2026-09-25, 2026-09-29) with the model itself having read the rule going in both times —
  knowing the rule in the abstract does not stop it lapsing under momentum, so treat "does this
  finding still need its own gate" as a checklist item at the moment a finding is confirmed, not
  something inferred from having asked once already in the same run.

The same rule at fan-in: when N subagent outputs feed one synthesis, agreement and conflict are
surfaced explicitly and malformed entries are dropped by a stated rule, not by the synthesizing
model's unaided judgment.

## 3. Score, not feel

An important decision carries stated criteria, weights, a numeric result, a pass/fail reason, and
a confidence band (high/medium/low) with its reason (METHODOLOGY Rule 5). "Important" means the
Rule 1 triad flagged it (one-way door, wide blast radius) or the user asked for a ranking. Routine
calls get one line with the reason. Insufficient data is marked `ข้อมูลไม่เพียงพอ` and blocked on
the operator; a guessed score is worse than none.

Evidence is read in order: deterministic results first (a test exit code, a grep count), then
the trajectory of this run, then how often work from this source has been rolled back before,
and the model's own confidence last. Confidence is the weakest input because it is the only one
the model controls.

## What this plugin deliberately does not do

- No autonomous loop: the model never starts work on its own; every wave begins with a human.
  `/goal` and `/loop` are the operator's to type. `/goal`'s evaluator is a session-scoped
  prompt-based Stop hook on the small fast model; it reads only the transcript and never calls
  tools (`code.claude.com/docs/en/goal`), so it checks that the stated condition appears met,
  not that the work is right. It does not replace the Rule 4 fresh-context validator, and it
  has no native turn cap: the cap is a clause in the condition.
- No orchestration layer of its own: dispatch shape is one page (`spawn-brief.md`); Claude
  Code's native Agent tool does the rest.
- No response style of its own: the `ponytail` plugin is the only style layer.
- No rules-file delivery of the doctrine: it stays a SessionStart hook (`doctrine-delivery.md`).

Related: [[0004-operator-authorized-routine-self-launch]], [[METHODOLOGY]], [[docs/reference/agent-authoring-conventions]], [[doctrine-delivery]], [[repo-gotchas]], [[silent-failure-review]], [[spawn-brief]]

Sources: [[autonomous-loop-doctrine-drilldown-2026-09-28]]
