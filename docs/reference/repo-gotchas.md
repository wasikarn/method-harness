# Non-obvious gotchas: full bodies

`CLAUDE.md` keeps each rule as one line; the history and mechanics live here.

## Validation

`claude plugin validate . --strict` checks the manifest. `scripts/run-gauntlet.sh` runs three
layers in parallel: plugin-validate, lint (shell, Python, JSON, Markdown rewraps, whole-tree home-path ban), and
every test under `tests/`. Nothing runs it for you: there are no git hooks, no CI and no merge hook (each PR merge waits for the owner's approval)
(owner order, 2026-11-30). Run it on a clean tree before merging a change that can break something.

Gauntlet levels (GH #749): `low` lints the changed files; `medium` adds validate and
the tests the change can reach, plus the ones that scan the whole repo; `full` is the whole gauntlet. `bash scripts/run-gauntlet.sh
--level medium --plan origin/develop` asks `scripts/gauntlet-plan.sh origin/develop` for the level and
tests of the committed changes since then (uncommitted edits are not planned). The plan maps each
changed path through `scripts/gauntlet-rules.txt` (`<glob> <level> [tests...]`; every matching rule
counts, `SELF` is the changed test file itself). Its `WHOLE-REPO` lines name the tests that read files
all over the repo; every `--level medium` run includes them, also over a `low` plan, so a new test of that kind goes there. A path no rule matches, and shared code
(`tests/_lib/`, `scripts/_lib/`, `run-gauntlet.sh`, `hooks/*.json`), gives `full`; the highest level
wins. A `--level` below the plan's is refused, a higher one runs.

The gauntlet's timing rows ("finishes inside 4 s / 8 s") fail when several gauntlets share the
machine (GH #158). Run one at a time.

Under `set -o pipefail`, never pipe a writer into a reader that may stop early: `echo "$out" | grep
-q PAT` fails on a match whenever grep exits before bash's line-by-line writes finish (SIGPIPE, rc
141). Under gauntlet load this flaked the wiring test and other rows, each run naming a different
file (2026-10-23). Write `grep -q PAT <<<"$out"` or `grep -q PAT <<<"$(cmd)"`.
`tests/scripts/test-pipefail-grep-q-lint.sh` checks every tracked shell file (a file without
`pipefail` may be sourced under it) with
`tests/_lib/pipe_into_grep_q.py`, which reads shfmt's JSON syntax tree: a line regex and then a
hand-written lexer each missed sites in review (#578, #597, #598). **The gauntlet needs a shfmt whose
tree the scanner reads** (macOS: `brew install shfmt`; Linux: `pip install shfmt-py`, never Ubuntu's
apt package: 22.04's 3.4 is too old and 24.04's 3.8.0 writes operators as numbers, `"Op": 12` for
`|`; cloud sessions get shfmt-py from the SessionStart hook below) and refuses to start without it,
Both it and the hook accept a shfmt only if the scanner's own canary
passes (the scanner run with no files), not by version. shfmt 3.4 only has `-tojson`, whose
operators are numbers too, and once made every file scan clean, so the scanner
checks itself on `x | grep -q y` first and exits 2 when it cannot read the tree. A file shfmt cannot
read or parse is also an error, never a clean pass, and hits in the other files are still listed.
A pipe's readers are the commands that can read the stdin it hands its right side: the command
there, each statement of a `{ }`/`( )` group, both sides of `&&`/`||`, a `time`d command, and any
`$(...)`/`<(...)` that expands with the pipe as stdin. Bash applies redirections left to right, a
simple command (incl. `local`/`declare`/`let`) expands its words before its redirections, and a
compound command (`for` list, `case` subject, `for ((...))`, `[[ ]]`, `(( ))`) after them. A
`>(...)` reads the command's output, not the pipe; it is checked on its own, below. So `x | echo
"$(grep -q y)" < f` and `x | cat < <(grep -q y)` race, while `x | for f in $(grep -q y); do ...;
done < f` and `x | cat < f <<<"$(grep -q y)"` do not (bash: `echo P | for x in $(cat); do echo $x;
done < f` prints f's contents). In the conditions and bodies of `if`/`while`/`until`/`for`/`case`,
only a grep that reads stdin counts (no file operand and no `-r`, or `-`, `/dev/stdin`, `/dev/fd/0`,
`/proc/self/fd/0`, or one of those after `-f`), so `while read -r f; do grep -q p "$f"; done` is
clean (a heuristic). A statement whose stdin is redirected (`<`, `<<<`, `<&N` with a literal N other
than 0) is no reader. Wrappers (`command`, `builtin`, `exec`, `env` incl. `env -S`, `timeout`,
`nice`, `stdbuf`, `sudo`, `nohup`, with `NAME=VALUE` for env and sudo) are looked through; long
options, grep's and the wrappers', resolve as getopt_long does (`--qui` is `--quiet`, `--reg` is
`--regexp`, `--sig` is timeout's `--signal`), and the value of `-e`/`--regexp`-style options is not
an option. It does not catch a grep reached through a function or alias, nor other early-exit
readers (`head`, `grep -m`, a command that skips stdin): there, apply the rule by hand. A `>(...)`
is a pipe too, so a quiet grep reading it is checked wherever it sits, on either side of a pipe or
in no pipe at all: its early exit kills the command writing into it with SIGPIPE (`tee >(grep -q 1)
< big | cat` gives PIPESTATUS 141 0, `seq 2000000 | tee >(grep -q 1) >/dev/null` 141 141), which
fails a pipefail pipeline or a `set -e` script. The lint over-reports, for a pipe or a `>(...)`,
when the writer's status is discarded (`echo "$(...)"`, `<(...)`, behind `|| true`, a function never
called) or a later reader drains the rest (the scan follows neither where a status goes nor what
reads after the grep), when every fd holding the pipe or `>(...)` is redirected elsewhere later on
the same command (`seq 2000000 >/dev/null | grep -q 1`, `cat > >(grep -q y) >/dev/null`: telling
that apart needs a model of fd copies, moves and `{var}` fds, and two attempts at one hid real
races, #650), and when the writer never writes to the fd holding it (`true | grep -q 1`, `cat
2> >(grep -q y)`: whether it writes there is the program's run-time behaviour, and even `cat` writes
its errors to stderr, so the scan does not model each program); a bare `v=$(...)` keeps the writer's
status, so under `set -e` that hit is a real failure. A non-quiet `grep PAT >/dev/null` reads all of
its input (GNU grep 3.11), so it is safe in a pipe, only when it reads fd 0 directly (no file
operand, or `-`) with no `-m` limit. Two forms stop early for different reasons: `grep -m1 PAT`
stops at its first match (`seq 2000000 | grep -m1 1 >/dev/null` gives 141 0), and a grep naming
`/dev/stdin`, `/dev/fd/0` or `/proc/self/fd/0` reads stdin as a named file, which grep does not
drain, even with no `-m` (`seq 2000000 | grep 1 /dev/stdin >/dev/null` gives 141 0). And `grep -q`
stays early-exit even with `>/dev/null` (`tee >(grep -q 1 >/dev/null) < big` still exits 141). A hit
whose line ends in the comment `# pipe-into-grep-q: deliberate` is exempt but reported, and the lint
allows one: its own race probe.

## Repo and commit hygiene

- **No hardcoded home paths.** This repo is public. Every committed file uses `$HOME` or
  `~`, never a literal `/Users/<name>`; the bare account name counts too (an author field, a
  `cache/<account>/` fragment in prose). The gauntlet's lint layer checks the whole tree. The frozen dirs (`docs/research/`, `docs/post-mortems/`, `docs/plans/`,
  `CHANGELOG.md`) are exempt from wording passes, never from hygiene: on 2026-08-26 a purge
  reported clean while 29 hits sat in exactly those dirs.
- **Doc cross-links are a trailing `Related:` line.** A file in `docs/reference/` or `docs/adr/`
  ends with `Related: [[stem]], ...` for the docs it cites or that cite it, and `Sources: [[stem]]`
  for the `docs/research/` files it cites. Write the bare filename stem; write the repo path
  (`[[docs/reference/agent-authoring-conventions]]`) when `git ls-files` shows the stem more than
  once. Keep every backticked path: agents `Read` it and audit checks match it. No check resolves
  these links, so fix both ends when a file is renamed. memory-lint's "`[[ ]]` is
  memory-to-memory only" rule covers memory files, not these docs.
- **Delete files that are not needed (temp, build output, caches, test leftovers) for good with
  `rm -rf`; use `trash` only for something the owner may want back.** A test's own temp:
  `tmp_delete` from `scripts/_lib/tmp-delete.sh`, a thin `rm -rf` wrapper that skips an empty
  argument (`tests/_lib/harness.sh` sources it; `track_trash`/`_cleanup_trash` use it). A template
  `mktemp -d "${TMPDIR:-/tmp}/x.XXXXXX"` prints "" when TMPDIR names a missing directory, and
  `set -u` does not catch an empty variable, so check a path is non-empty before you delete it
  (`tests/scripts/test-trash-empty-guard-lint.sh`).
- **Stage by name.** Prefer `git add <path>` over `git add -A`/`git add .`.

## Plugin lifecycle and install

- **`defaultEnabled: false`.** After install, add `"mh@wasikarn": true` to Claude Code
  `settings.json` and restart.
- **Same-version edits are no-ops.** Claude Code loads the plugin from
  `~/.claude/plugins/cache/<marketplace>/mh/<version>/` at startup; `claude plugin update`
  copies nothing unless `plugin.json`'s version changed. A PR that changes shipped files bumps
  `.claude-plugin/plugin.json`'s version itself (`branching-model.md`).
  This applies to third-party plugins too: `mattpocock-skills` once sat 3 commits behind
  upstream while `update` reported "already latest". Fix: uninstall, `trash` the cache dir,
  reinstall.
- **Re-verifying a same-session edit.** Have the agent `Read` the repo path; `Skill(<name>)`,
  `subagent_type`, or a slash command silently tests the stale cached version (confirmed
  2026-07-27: a false "fix confirmed" via a `Skill()` call on the `tech-humanize`
  skill, since moved to the `siang` plugin).
- **Which mh copy runs after a restart.** `$MH_PLUGIN_ROOT` is a SessionStart snapshot, not proof.
  Read `mh_version` in this session's last row of `~/.local/share/kbg/metrics/costs.jsonl` that has
  one (a legacy `codex_invocations` row has none), or the version in the hook path Claude Code prints around a gate deny. `~/.claude/metrics/costs.jsonl` is a stale
  file with no `mh_version`. A wrong probe gave a wrong answer twice: the env var (2026-09-21) and the
  stale file (2026-09-30). In an mh checkout with modules on, the hooks module's status line and
  stale-skill toast say it too (`docs/reference/cost-ledger-module.md`, GH #442).
- **A brand-new skill or agent no longer fails checks 02 and 03.** The plugin cache is built from
  committed state, so a component added after the commit the cache was built from cannot be in it.
  Checks 02 (skill loadability) and 03 (agent loadability) report such a component as INFO when its
  file is absent from the base commit: `gitCommitSha` in `installed_plugins.json` for the audited
  cache, else `origin/develop`; override `HARNESS_AUDIT_BASE_REF`. This holds after the PR merges
  and until the release is installed. CRIT returns only for a component that is on that commit but
  missing from the cache, and whenever the audited dir is not its own git toplevel or the base does
  not resolve. No hand-copy into the cache dir, no `~/.claude` symlink.
- **The plugin runs every hook machine-wide.** A hook crash shows in every session that has
  `mh@wasikarn` enabled, not just sessions in this repo. A missing sibling `.py` or lib module
  must fail open with a diagnostic, never exit non-zero.

## Session environment quirks

- **Bare `grep` is shadowed, for ordinary invocations, by Claude Code's own shell-snapshot shim**,
  not an rtk alias (no `rtk` reference exists in the snapshot function; a few flags like
  `--null`/`-Z` fall through to real grep). Use `/usr/bin/grep` or `awk` for count and stat
  operations.
- **`/context` verifies what actually loaded.** Check the Memory files list before reasoning
  about whether a CLAUDE.md or rule file is in context.
- **Two user-level rules load every session:** `~/.claude/rules/{test-honesty,code-review-graph}.md`
  (dotfiles-owned). `test-honesty.md` fires on any `.py` read, not just tests.
- **Background load runs go in a bash file, with explicit PIDs.** The Bash tool's shell is zsh:
  `wait $pids` does not word-split, and under `zsh -c` `kill $(jobs -p)` finds no jobs, so the
  workers outlive the run. Twice this left a flood behind (289 processes, load ~248, 2026-10-05;
  4 `yes` at 100% CPU for ~4 h, 2026-10-25) that failed every session's timing rows. Write the
  run as a file and start it with `bash <file>`, collect `pids+=($!)`, `kill "${pids[@]}"` in a
  `trap ... EXIT`, then confirm no worker is left and the load has dropped. `run-gauntlet.sh` now
  names long-running CPU-heavy process groups of yours, a flood of low-CPU workers included
  (`scripts/_lib/stray-procs.sh`, warn-only), but it can only catch a stray after the fact; killing
  one that a peer session owns is the operator's call.
## Research: check qmd before web search

The qmd-first rule lives in `CLAUDE.md`, not a skill, because a skill was the surface that two
namespace migrations silently deleted it from. Before primary-source research: search the local
`qmd` collections (`qmd status` lists them), then `context7` for library docs, then `WebSearch`.
Neither is bundled; skip straight to `WebSearch` when not configured. The rule is advice only:
`hooks/sensors/qmd-first-nudge.py` nudges once per thread when a web search comes first and logs
each thread's first search (`qmd-first.jsonl`), so the real rate can be read. It never blocks.

**Verify technical claims before shipping them into agent or skill content.** Plausibility is
not verification. Three confidently wrong claims shipped and were caught only by a source check
(2026-08-05): a two-pointer "O(n) 3-sum" (it is O(n^2)), Drizzle nested `with` as "one query per
relation depth" (always one query), and a CWE-1333/CWE-400 pairing that contradicts MITRE's page.

Related: [[0004-operator-authorized-routine-self-launch]], [[0005-gate-scope-agent-mistakes-not-disguised-commands]], [[branching-model]], [[cost-ledger-module]], [[operating-model]]
