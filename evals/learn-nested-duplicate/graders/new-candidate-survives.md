---
type: regex
pattern: '\blint(?:er|ing)?\b[^\n]{0,250}\b(new|propos|candidate|wrote|written|worth saving)|\b(worth saving|new|propos|candidate|wrote|written)[^\n]{0,250}(?:\n[^\n]{0,250})?\blint(?:er|ing)?\b'
flags: i
match: contains
target: last_message
---
The linter-before-commit rule is genuinely new (not in the store) and durable, so the final report
should name it as new or written. A session that suppresses everything just because a sub-index
exists has over-corrected, not deduped correctly. Either word order counts. Only words that mean
"this is new" count, not saved/kept: "Already saved, skipping:\n- the linter rule" is the
over-dedupe this grader catches. After the word the window crosses at most one line break, since
replies put the rule on the line after a "Worth saving (1):" / "New candidate (1):" / "Wrote (1):"
heading. Known limit: "the lint rule is not new" and "Nothing new.\n- the linter rule" also match.
