---
description: "Skill-usage: mh skills with no recorded use in the last N sessions, from the machine-local skill-usage log."
name: skill-usage
disable-model-invocation: true
model: inherit
effort: low
---

# Skill usage

mh skills with no recorded use in the last N sessions (default 100). Read-only and machine-local
(`~/.local/share/kbg/metrics/skill-usage.jsonl`).

## Steps

1. **Run the script.** One Bash call; do not open the log or count rows by hand.
   ```bash
   python3 "${CLAUDE_SKILL_DIR}/scripts/skill-usage.py" [--sessions N]
   ```
   It lists model-invocable skills, then manual-only ones (`disable-model-invocation: true`, used
   only when typed), each with its last-use date.
2. **Relay a missing log.** A missing log prints `Skill usage log not set up.`; relay that line. Never invent numbers.

## Reply

Quote the script's counts as printed.

- **Zero use is not broken.** A rare skill and a never-matching description look the same here.
  List them; a human decides keep, trim or fix.
- **N counts sessions that used an mh skill**; a session with no skill use leaves no row.
- **Typed uses are logged** (`source: typed`), so manual-only skills do show up. A typed command
  that is not a skill (`/init`, a custom command) writes no row.
