# Environment variables

Only variables a shipped script actually reads. Set user-scope knobs in `~/.claude/settings.json`
under `env`, never in a committed file.

| Variable | Read by | Purpose |
|---|---|---|
| `MH_PLUGIN_ROOT` | `agents/ideate-critic.md` (runs `skills/workflow/ideate/scripts/rank.py`), `skills/workflow/ideate/references/provenance.md` (doc reads), `docs/reference/attack-proposal.md` (its checker calls) | Exported at SessionStart by `hooks/session/command-root-anchor.sh` from `CLAUDE_PLUGIN_ROOT`. Live script calls go through it: the ideate critic's `rank.py` step and the `attack-proposal` doc's checker calls; an eval sandbox may not run the hook. Not a user knob. |
| `MH_COSTS_FILE` | `skills/meta/cost-report/scripts/cost-report-dedup.js` | Overrides the cost log path (default `~/.local/share/kbg/metrics/costs.jsonl`); tests and evals plant a fixture through it. |
| `MH_QMD_FIRST_LOG` | `hooks/sensors/qmd-first-nudge.py` | Overrides the qmd-first log path (default `~/.local/share/kbg/metrics/qmd-first.jsonl`, one row per thread's first web search); tests set it to a scratch file so their rows stay out of the real log. |
| `MH_COST_TRACKER_SETTLE_S` | `hooks/stop/cost-tracker.sh` | Seconds the Stop hook waits for the transcript to stop growing before it reads it (default `1`, GH #329). Tests set `0` so fixtures written up front cost no wait. |
| `MH_CACHE_DIR` | `skills/meta/harness-audit/scripts/audit.sh`, check 35 | Overrides the mh plugin cache root the audit resolves loadability against; `--plugin-cache <path>` wins over it. |
| `HARNESS_AUDIT_BASE_REF` | `skills/meta/harness-audit/scripts/audit.sh` (`new_vs_base`, used by checks 02 and 03) | Git ref that checks 02 and 03 compare a skill or agent against: a `SKILL.md` or agent file absent from it reports INFO instead of CRIT, since the plugin cache cannot hold a component added after the commit it was built from. Unset, the base is the `gitCommitSha` `installed_plugins.json` records for the audited cache, else `origin/develop`. An unresolvable ref keeps CRIT. |
| `MH_FRAGMENTS_DEBUG` | `hooks/sensors/fragments-capture.sh` | Set to `1` to trace each decision point (why a capture did or didn't fire — not armed, window expired, no match, publish race) to stderr. Silent by default; a user knob for debugging the writing-fragments pointer-capture sensor, not read by any other script. |
| `MH_MEMORY_LOCK_WAIT_MAX`, `MH_MEMORY_LOCK_POLL_INTERVAL`, `MH_MEMORY_LOCK_STALE_METADATA_SEC` | `hooks/stop/memory-audit-commit.sh` | Memory-store commit lock: max wait in seconds (default `10`), poll interval (default `0.2`), and the age after which unreadable lock metadata counts as stale (default `300`). Test-layer knobs. |
| `GAUNTLET_JOBS` | `scripts/run-gauntlet.sh` | Test files run in parallel (default `4`, or `1` when `CI` is set). |
| `GAUNTLET_PROGRESS` | `scripts/run-gauntlet.sh`, `scripts/_lib/gauntlet-progress.sh` | Live progress on stderr (GH #814): `1` on, `0` off; unset or any other value prints only when stderr is a terminal. `gauntlet_full` (`merge-pr.sh`, `sync-pr-head.sh`, no terminal in the background) defaults it to `1`. Read and unset before child tests run, so a fixture gauntlet stays quiet. |
| `GAUNTLET_SHARD` | `scripts/run-gauntlet.sh` | `i/N`: run only shard `i` of `N` (GH #400); anything else fails. Unset before child tests run. |
| `GAUNTLET_STRAY_MIN_SECS`, `GAUNTLET_STRAY_MIN_CPU` | `scripts/_lib/stray-procs.sh` (called by `scripts/run-gauntlet.sh`) | Thresholds for the warn-only stray-process report: your processes older than this many seconds (default `1800`) are grouped by command name, and a group whose %CPU sums to this or more (default `80`) is named before the layers run and again on failure. A non-numeric value falls back to the default. |

Native Claude Code variables this plugin relies on but does not own: `CLAUDE_PLUGIN_ROOT`
(every hook command), `CLAUDE_SKILL_DIR` (set while a skill body runs; `harness-audit`,
`memory-lint`, and `cost-report` invoke their bundled scripts through it, so it works in an eval
sandbox where no SessionStart hook ran), `CLAUDE_ENV_FILE` (command-root-anchor writes the export there; the repo's cloud-only
`.claude/hooks/session-start.sh` writes a PATH export when pip's shfmt is shadowed),
`CLAUDE_CODE_EFFORT_LEVEL` (`model-bench.sh` sets it per `@effort` arm and it reaches the eval
child; per model-config it outranks every frontmatter `effort:` pin, not yet probed inside an
eval child; a bare arm inherits the invoking shell's value),
`CLAUDE_CODE_SESSION_ID` (`learn`'s `find-transcript.sh` finds this session's transcript by it;
the failure nudge falls back to it when the payload has no `session_id`),
`CLAUDE_CONFIG_DIR` and `CLAUDE_CODE_PROJECT_DIR_NAME` (`scripts/_lib/memory-dir.py` resolves the
memory store from them;
`scripts/_lib/skill-namespace.py` reads the plugin registry and the user `settings.json` under it,
and the project's settings under `CLAUDE_PROJECT_DIR` when a hook sets that, else the cwd),
`SLASH_COMMAND_TOOL_CHAR_BUDGET` (check 43's description budget), `CI` (`run-gauntlet.sh`'s default job count),
`CLAUDE_PLUGIN_DATA` — observed as `~/.claude/plugins/data/<plugin>-<marketplace>/`, consistent
across every installed plugin on this machine; not documented by Claude Code, and mh doesn't
read it directly.

Related: [[0003-writing-fragments-pointer-capture]], [[attack-proposal]]
