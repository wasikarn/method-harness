# Branching model

Work on a `feat/<slug>` or `claude/<slug>` branch and open a PR against `develop`, or push to
`develop` directly. Merge method: merge-commit or rebase, never squash; a squashed feature branch
is not merged by ancestry, so only `git branch -D` removes it locally. `delete_branch_on_merge: true`
on the remote handles cleanup.

There are no gates (owner order, 2026-11-30): no git hooks, no PreToolUse guards, no required status
check, no review verdict and no merge script. `bash scripts/run-gauntlet.sh` is a plain test runner;
run it (or `--level medium --plan origin/develop`, levels in `repo-gotchas.md`) before merging when
the change can break something.

## Merging

Merging a PR (`gh pr merge`, or any merge into a PR's base) needs the owner's approval every time: ask with `AskUserQuestion` (options: Merge (Recommended) / Don't merge, with the PR link, its head SHA, checks and what it changes in the question), and merge only after the owner picks Merge. No standing approval: ask again for each merge. The owner's own `lane:auto` label on one PR counts as that PR's approval for dotfiles `scripts/merge-lane.sh`, which pins the head with `--match-head-commit` (owner decision, 2026-12-14). In Claude only that pick counts, a plain-text yes does not: claude-config's `hooks/pr-merge-gate.py` denies a merge it detects without it. Codex cannot record the approval: it asks in plain text and hands the approved merge to the owner or a Claude session. An Orca worker (Claude or Codex) sends `orchestration ask` to its coordinator naming the PR link, its head SHA and `worker <its ORCA_TERMINAL_HANDLE>`, then waits with `orca orchestration ask --resume <messageId> --wait --timeout-ms 1800000`, repeated on a timeout or a "coordinator stopped" note up to 4 times (about 2 hours), and neither finishes its task nor merges while the question is pending; the coordinator asks the owner with that `worker <handle>` text in the question, and the worker merges after the owner picks Merge. Use `gh pr merge <n> --merge --match-head-commit <full 40-char head SHA>` after its checks (API merge: `-f sha=<full 40-char head SHA>`).

A PR that changes shipped files bumps `.claude-plugin/plugin.json`'s `version` itself: `claude plugin
update` copies nothing until the version changes.

The former `git worktree add -b` deny predates this and was removed in the v1.0.0 rebuild;
`claude --worktree` and `/branch` never routed through it anyway. `/branch` and
`claude --continue --fork-session` are session branches, not git branches: they fork the
conversation without touching the working tree.

**Never run upstream's `git-guardrails-claude-code` setup here** (`skills/misc/` in
mattpocock/skills, not in the plugin's skills list). It wires a PreToolUse hook that blocks every
`git push`.

## Concurrent sessions

Each interactive session gets its own working tree (2026-09-28): `EnterWorktree`/`claude
--worktree` creates a linked worktree under `.claude/worktrees/<name>/` (gitignored), torn down
via `ExitWorktree`/`git worktree remove` when the session ends — this replaces the old
one-tree-for-everyone model, which needed manual path-claiming discipline to avoid stepping on a
peer's uncommitted edits. What's still shared across every worktree of this repo, and still needs
discipline:

- **The memory store is one shared directory, not per-worktree.** `scripts/_lib/memory-dir.py`
  resolves the same encoded key from every worktree (keyed off `--git-common-dir`, not
  `--show-toplevel`), so `hooks/stop/memory-audit-commit.sh` serializes its own commit across
  concurrent sessions via an atomic lock — see the script's own header for the lock protocol.
- **A subagent shares its parent session's worktree**, not a worktree of its own — the same
  stage-by-path discipline still applies to it (no bare `stash`/`reset`/`clean`; verify
  `git diff --cached --name-only` before committing). **Opt-in
  exception (2026-09-28):** a builder dispatch that already trips Rule 4's validator requirement
  may instead get its own worktree, merged back only on a clean validator pass —
  `docs/reference/spawn-brief.md`'s "Isolated checkout dispatch" section. Not the default; the
  shared-worktree-plus-discipline model above still applies to every other dispatch.
- **`ListAgents`/`SendMessage` file-claim discipline** (`~/.claude/CLAUDE.md`, injected globally)
  still applies to anyone touching a file another live session might also touch — worktree
  isolation removes the *working-tree* collision, not a collision in a file both sessions read
  from or write to outside git (e.g. the shared memory store above).
- **`/rewind` only reverts this session's own worktree.** It can no longer touch a peer's tree at
  all, since each session now has its own — this constraint from the old shared-tree model is
  gone, not merely mitigated.

Related: [[0004-operator-authorized-routine-self-launch]], [[composer-not-creator]], [[mattpocock-integration-map]], [[repo-gotchas]], [[spawn-brief]]
