# compliance-audit: conflicting verifier verdicts

Moved from `SKILL.md` Phase 3 step 1 unchanged.

**If more than one verifier dispatch happened for the same requirement** (a retry, or a
second run for any reason) **and they returned different verdicts on it** (e.g. CONFORMS vs.
DEVIATED on the identical pinned SHA/requirement): don't silently pick one. Read the cited
requirement's actual hunk in the diff yourself, record **both raw
verdicts** in the requirement's `note`, and default to `DEVIATED`/`accepted: false` unless
reading the diff yourself clearly settles which run was right — a disagreement is itself
evidence the requirement is closer to the line than a single clean CONFORMS would suggest.
