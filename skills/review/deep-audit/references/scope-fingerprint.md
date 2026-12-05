# deep-audit: step 3 scope fingerprint

Load at step 3, before dispatching the checker.

Before dispatch, record for every path step 1 put in scope (committed-diff files, staged,
untracked or uncommitted files, any named out-of-git file such as the memory store or settings)
whether it exists and, if so, a content hash of its bytes on disk. Pipe the paths one per line;
`$MANIFEST` is a fresh `mktemp` outside the repo, so it never lands in scope itself:
```
printf '%s\n' <scope paths> | python3 "${CLAUDE_SKILL_DIR}/scripts/scope-fingerprint.py" snapshot "$MANIFEST"
```

After the checker returns:
```
python3 "${CLAUDE_SKILL_DIR}/scripts/scope-fingerprint.py" compare "$MANIFEST"
```
Exit 0 means scope is stable; exit 1 prints a `changed:`/`appeared:`/`disappeared:` line per
drifted path; exit 2 (manifest missing, unreadable or empty) counts as unstable. Any drift means
a concurrent session touched scope mid-check: rebuild scope from git and re-run the checker once
(SKILL.md step 3 says what an unstable retry forces).
