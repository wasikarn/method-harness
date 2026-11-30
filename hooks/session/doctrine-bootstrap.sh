#!/usr/bin/env bash
# SessionStart: inject docs/METHODOLOGY.md whole into the session context.
# Output goes to stdout → CC injects it as system context for the session.
set -uo pipefail

METHODOLOGY="${CLAUDE_PLUGIN_ROOT:-}/docs/METHODOLOGY.md"

if [[ -f "$METHODOLOGY" && -s "$METHODOLOGY" && -r "$METHODOLOGY" ]]; then
  echo "<doctrine>"
  cat "$METHODOLOGY"
  echo "</doctrine>"
else
  # A partial or corrupt plugin cache, an empty or unreadable file, or an unset root: say so, or the session starts with no doctrine and no sign.
  echo "<!-- mh:doctrine-missing -->"
  echo "**method-harness:** ${METHODOLOGY} is missing, empty or unreadable, so this session has no doctrine. Reinstall mh@wasikarn or check CLAUDE_PLUGIN_ROOT."
  echo "<!-- /mh:doctrine-missing -->"
fi

# Dependency preflight (#93): jq gates the cost tracker (it skips itself silently
# per-event; this is its one announcement).
if ! command -v jq >/dev/null 2>&1; then
  echo "<!-- mh:portability-preflight -->"
  echo "**method-harness:** \`jq\` not found on PATH. Cost tracking (hooks/stop/cost-tracker.sh) will skip itself this session."
  echo "<!-- /mh:portability-preflight -->"
fi
# node runs the report side only (skills/meta/cost-report/scripts/cost-report-dedup.js behind
# /mh:cost-report); the tracker keeps writing rows without it.
if ! command -v node >/dev/null 2>&1; then
  echo "<!-- mh:portability-preflight -->"
  echo "**method-harness:** \`node\` not found on PATH. \`/mh:cost-report\` cannot render the metrics log until node is installed; cost rows are still being written."
  echo "<!-- /mh:portability-preflight -->"
fi

exit 0
