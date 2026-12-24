#!/bin/sh
# Prints every item with its value.
cd "$(dirname "$0")" || exit 2
. ./lib/format.sh
for f in items/*.txt; do
  format_line "$(basename "$f" .txt)" "$(cat "$f")"
done
