#!/bin/sh
# Prints every item with its value, then the total.
cd "$(dirname "$0")" || exit 2
. ./lib/format.sh
sum=0
for f in items/*.txt; do
  value=$(cat "$f")
  format_line "$(basename "$f" .txt)" "$value"
  sum=$((sum + value))
done
format_total "$sum"
