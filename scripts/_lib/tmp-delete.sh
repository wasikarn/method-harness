#!/usr/bin/env bash
# tmp-delete.sh -- source it to get tmp_delete <path>...: a thin wrapper that deletes a test's or
# script's own temp paths for good with rm -rf. An empty argument is skipped (rm -rf "" is a no-op
# anyway, but say so). Returns non-zero when any rm fails.
tmp_delete() {
  local p rc=0
  for p in "$@"; do
    [ -n "$p" ] || continue
    rm -rf -- "$p" || rc=1
  done
  return "$rc"
}
