# deep-audit Playbook

How to decide: how deep the audit goes, which installed skill or plugin joins, and what the evidence is worth. The
[Runbook](runbook.md) holds the calls, checks and fallbacks, cited here as R1 to R9.

| File | Answers |
|---|---|
| `../SKILL.md` | The 7 steps, the rules and the report. It wins over this file. |
| This Playbook | What to add, skip or prefer inside a step |
| `runbook.md` | How to call the pick, how to tell it worked, what to do when it fails |

## 1. Is this the right audit?

deep-audit asks one question: **are the claims of a finished pass true, and what did the pass break?** Another question
has a better tool.

| The question | Use instead |
|---|---|
| Is this diff good, before anyone claims it is done? | `/code-review`, or `ponytail:ponytail-review` for a quick all-round read |
| Is a plan or idea sound, with no diff yet? | `/idea-audit` (the user types it), or `mattpocock-skills:grilling` |
| What is wrong across a whole repo? | `ponytail:ponytail-audit` |
| Should the merged change come out? | the **undo-merged-work** skill |

## 2. How deep

Set the depth from risk first, then size. **High-risk** means guards (code that blocks an action or controls access, not a zero check), hooks, permission or sandbox rules, secrets,
deletion, migration, money, or concurrent writes. A one-line change there is still high-risk.

| Depth | When | Checker (R3) | Lenses (R4) | Whole-picture (R7) |
|---|---|---|---|---|
| Base | low risk, and an earlier review of the same range is on record | always | none | by its trigger |
| Normal | everything else | always | at most 1, the one whose question is open | by its trigger |
| High-risk | any high-risk path in scope | always | at most 2, in table order; with a UI claim, `interrogate` and the UI row | by its trigger |

The checker is the floor, never a choice. It is the only pass that reads the whole scope without your claims, and the
verdict fails without it. A lens is a second question, so it cannot stand in for the checker.

## 3. Pick a lens

A **lens** is one installed skill that answers one question the checker does not. Go down the table and take the first
rows whose **Open when** is true and whose **Skip when** is false, up to the depth's limit. No such row: run none.
Run what the table picks. "The checker covered it" and "I looked myself" do not close a row: only **Skip when** does.

| Question | Lens | Open when | Skip when |
|---|---|---|---|
| What breaks outside the diff? | pstack `blast-radius` | a small diff changes something shared: a return value, a schema, an exit code, a config key, or a record or file others point to that can now disappear | the callers all sit in the diff |
| Can someone break it? | pstack `interrogate` | high-risk | the scope is prose only |
| Is it what was asked? | `mattpocock-skills:code-review` | a written spec, issue or plan exists and has 3 or more requirements | the request is one line, or only the session's own claims exist: trace them yourself in step 1 |
| Does the page look and act as claimed? | the `playwright` tools, then `web-design-guidelines` | a claim is about UI | the claim is about code the page only imports |
| Does the code have ordinary bugs? | built-in `/code-review` | code changed and no review of this range is on record | a review at the same head exists: reuse it (§ 4) |
| Does the analysed project pass its gate? | `sonarqube:sonar-quality-gate` | the repo already has a SonarQube project | it has none: do not onboard one for an audit |
| Would another vendor's model see more? | Codex, read-only | high-risk and pstack is missing, or the owner asked | Codex is the session you are in |

Two readers of facts help any step and do not count as lenses: the `context7` tools for a library's current behaviour,
and the installed source, which wins when the two disagree.

## 4. Combine without repeating

1. **One lead per question.** `interrogate` proves breaks with runs, `/code-review` reads for bugs, the checker tests claims. Two tools on one question cost twice and agree for the same reasons.
2. **Reuse a review only with proof**: its report, and a head SHA equal to yours. "It was reviewed" is a claim to audit.
3. **Keep the checker blind.** It gets the scope list only: no lens report, no notes, no scores. Lenses also start from the scope, not from the checker's findings.
4. **One fan-out at a time.** `interrogate` starts 3 agents and `mattpocock-skills:code-review` starts 2. Run them one after the other, 4 agents at most in a wave; with fewer free places, start a lens's agents in turn.
5. **A command beats a skill** when it answers the question: a test, a linter, `git diff`, `rg`.
6. **Two or more reports go through `review-triage`** before any fix, so one defect found twice is one finding.

## 5. Keep, drop or ask

- **Keep** a finding with a trigger you can state: this input or state gives this wrong result. Open its cited line first.
- **Drop** "consider X", style, and a risk that needs a future change to exist. Write the one-line proof.
- **Agreement** between two passes raises priority. It is not proof; a run is.
- **Conflict** between two passes: run the case. If it cannot be run, report both and mark the finding unresolved.
- **Ask** only when the answer changes a one-way door. In a bot or worker run, write the assumption in the report and go on.

## 6. Pick the way to fix

| The finding | Lead |
|---|---|
| Wrong behaviour with a cheap test seam | `mattpocock-skills:tdd` rules: red, then green |
| Wrong behaviour, cause unknown or flaky | `mattpocock-skills:diagnosing-bugs` first |
| Dead or duplicate code, a removed tool with consumers left | the **simplify-codebase** skill where the listing has it, limited to this scope and told not to push; otherwise search for every consumer and delete by hand |
| A doc, skill or rule an agent reads disagrees with the code | edit it; `mattpocock-skills:writing-for-agents` for a rewrite |
| The merged work itself should come out | report it: that is the owner's decision |

A finding with a one-line fix needs none of these. Load a skill when its step starts, not before.

## 7. Weigh the evidence and stop

Strongest first: a command run on the real thing after the change; a test seen red then green; the installed source at
a line; two files compared; a model's opinion. A score rests on the strongest kind its dimension has.

Stop when the checker's verdict is accepted, every kept finding is fixed or reported, and the re-verify is green. A clean
result is an answer, not a reason for another reviewer. The same step failing twice for one reason, or a third round of
fixes, ends the run: report the loop.

| Outcome | Verdict |
|---|---|
| No accepted checker verdict after the retry | fail, "verification incomplete" |
| A lens could not run | the total decides; name the lens under Remaining risks |
| The whole-picture pass was due and did not run | the total decides; say it did not run |
| Total passes, `verdictStable` is false | pass, with the fragility clause |

## 8. Installed, and left out on purpose

| Plugin or skill | Why it has no row |
|---|---|
| `ponytail:ponytail-debt`, `ponytail:ponytail-audit` | they read the whole repo; R1 greps the `shortcut:` comments this range added |
| `sonarqube:sonarqube-reviewer`, `sonarqube:sonar-fix-issue` | the reviewer reads the diff again, which the checker already does; the fix skill is a second fixer in the same tree |
| `codex:rescue` | it can write; R4 has a read-only Codex call |
| pstack `arena`, `swarm`, `poteto-mode` | they build or explore; `interrogate` already uses the part an audit needs |
| `figma`, `miro`, `atlassian-kit` | read one only when the spec lives there, as the spec for step 1 |
| Design, motion and video skills | they make things; a UI claim takes the UI row in § 3 |

A change to a skill or plugin named here changes the Playbook and the Runbook in the same commit.
`tests/skills/test-deep-audit-guides.sh` checks that the sections and files they cite exist. It cannot see which plugins
are installed: confirm the name in the session's skill listing before the call (R4).
