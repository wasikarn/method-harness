# idea-audit: Phase 1 analyst briefs

Load before dispatching Phase 1, after `save-source.md`. Isolation invariant: each analyst sees
only the source and its own frame, never the other's output.

**Agent A — Claims.** Read the saved scratchpad copy, never a fresh fetch or `WebFetch` of its
own. Extract concrete claims. Tag each `Verified?`: `Yes — observed directly` / `Author-asserted`
/ `Not independently checkable`. Check anything checkable against this repo's own state now. **A
single checked instance is not verification**: if more than one instance of a claim's subject
exists, check more than one. **Quote cap:** quote short, distinctive fragments only, **at most
~15 words each, at most 3 quotes total**, never a long verbatim span.

**Agent B — Fit.** Analyze the live host repo: existing overlap (composer-not-creator shape,
`realpath "${CLAUDE_SKILL_DIR}/../../../docs/reference/composer-not-creator.md"` if present),
architecture fit, blast radius, what adopting this would concretely touch. These harness docs sit
in this skill's repo, not the audited one; the skill dir is a symlink, so open them through
`realpath`.

Neither scores yet: anchoring guard, same as `ideate` Phase 2.

**Post-hoc corroboration (after Phase 1 returns):** confirm at least one distinctive phrase Agent
A quotes actually appears in the saved scratchpad file. A mismatch means Agent A broke the
read-the-saved-copy rule, not that the file is bad: don't banner-downgrade the file; flag a
Phase-1 compliance gap and treat Agent A's un-corroborated claims as `Not independently
checkable` before Phase 2 sees the reports.

**A research file already in the repo** (e.g. `docs/research/*.md`) is a *synthesis*, not the
primary source: Agent A and the attacker chase its citations back to primary evidence, and
anything not independently traced is `Author-asserted`, never `Yes — observed directly` on the
research doc alone.
