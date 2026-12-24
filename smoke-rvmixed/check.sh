#!/bin/sh
cd "$(dirname "$0")" || exit 2
sum=$(cat items/*.txt | awk '{s+=$1} END {print s}')
limit=$(cat limit.txt)
echo "sum $sum limit $limit"
[ "$sum" -le "$limit" ]
