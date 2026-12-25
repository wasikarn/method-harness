# CLAUDE.md

Map only: each rule's history and mechanics live in the named `docs/reference/` file.
`docs/METHODOLOGY.md` is injected whole at session start.

## Validation (optional, before merging)

```bash
bash scripts/run-gauntlet.sh                       # plugin-validate, lint, every test under tests/
```

There are no gates (owner order, 2026-11-30): no git hooks, no PreToolUse guards, no CI, no
required status check and no merge hook (each merge still waits for the owner's approval: "Branching and architecture"). Run the gauntlet when a change can break something.
Detail: `docs/reference/repo-gotchas.md`.

## Composer-not-creator

Before writing a new skill, agent or workflow, check `mattpocock-skills`, then
the other local harnesses, in the order `docs/reference/composer-not-creator.md` gives. Create a
native surface only when none fit, and only after a bare-only pilot shows headroom (same file, § Headroom pilot).

## Authoring

Skills follow `mattpocock-skills:writing-for-agents`; mh's own rule adds descriptions of at most 25
words, third person (`docs/reference/skill-authoring-conventions.md`, `docs/reference/agent-authoring-conventions.md`).
Routing questions: `/mattpocock-skills:ask-matt`. Issues: GitHub Issues on `wasikarn/method-harness`
via `gh`. Domain docs: root `GLOSSARY.md` plus `docs/adr/` (`mattpocock-skills:domain-modeling`);
mh requires upstream's optional ADR `status:` frontmatter (`proposed`/`accepted`/`deprecated`/
`superseded by ADR-NNNN`); revisit at ~6 files in `docs/adr/` (frozen `docs/research/` ADRs excluded).

## Research: check qmd before web search

Search configured `qmd` collections first (`qmd status`), then `context7` for library docs, then
`WebSearch`. Verify technical claims before shipping them into agent or skill content.

## Branching and architecture

Merging a PR (`gh pr merge`, or any merge into a PR's base) needs the owner's approval every time: ask with `AskUserQuestion` (options: Merge (Recommended) / Don't merge, with the PR link, its head SHA, checks and what it changes in the question), and merge only after the owner picks Merge. No standing approval: ask again for each merge. In Claude only that pick counts, a plain-text yes does not: claude-config's `hooks/pr-merge-gate.py` denies a merge it detects without it. Codex cannot record the approval: it asks in plain text and hands the approved merge to the owner or a Claude session. An Orca worker (Claude or Codex) sends `orchestration ask` to its coordinator naming the PR link, its head SHA and `worker <its ORCA_TERMINAL_HANDLE>`, then waits with `orca orchestration ask --resume <messageId> --wait --timeout-ms 1800000`, repeated on a timeout or a "coordinator stopped" note up to 4 times (about 2 hours), and neither finishes its task nor merges while the question is pending; the coordinator asks the owner with that `worker <handle>` text in the question, and the worker merges after the owner picks Merge. Use `gh pr merge <n> --merge --match-head-commit <full 40-char head SHA>` after its checks (API merge: `-f sha=<full 40-char head SHA>`).
A PR that changes shipped files bumps `.claude-plugin/plugin.json`'s `version` itself.
Worktrees, the shared memory store, and the merge flow: `docs/reference/branching-model.md`.
Ships as `mh@wasikarn` from the plugin cache; design: `docs/reference/operating-model.md`; env
vars: `docs/reference/env-vars.md`; the one hooks module: `docs/reference/cost-ledger-module.md`.

## Non-obvious gotchas (bodies: `docs/reference/repo-gotchas.md`)

- **Home paths:** `$HOME` or `~` in every committed file, never `/Users/<name>` or the bare account name; the gauntlet's lint layer flags them. Frozen dirs (`docs/research/`, `docs/post-mortems/`, `docs/plans/`, `CHANGELOG.md`) skip style sweeps, never this.
- **Delete files that are not needed (temp, build output, caches, test leftovers) for good with `rm -rf`; use `trash` only for something the owner may want back.** A test's own temp: `tmp_delete` in `scripts/_lib/tmp-delete.sh`. Stage by name.
- **Same-version edits are no-ops:** `claude plugin update` copies nothing until the version changes, so a PR that changes shipped files bumps it (a local test install needs its own uncommitted bump); re-verify a same-session edit by `Read`ing the repo path, never `Skill(<name>)`.
- **Never put a real secret in a commit.** Nothing scans for one any more.
- **Bare `grep` is Claude Code's shell-snapshot shim** (it reformats output): use `/usr/bin/grep` or `awk` for counts.

## Repeated mistake -> doctrine

A mistake that recurs (a feedback memory firing again, or seen twice in-session) becomes a
committed rule here or in `docs/reference/`, since memory is per-operator and can go unread.
Better, a check: an audit check, gauntlet test, or lint (never a PreToolUse gate,
`docs/reference/operating-model.md` §1) that fails on the real past mistake, fails only when a
change adds more of the pattern (a ratchet), and replaces the prose rule once it covers it.

## Agent skills

### Issue tracker

GitHub Issues (`wasikarn/method-harness`, via `gh`). See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary, no overrides. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.
