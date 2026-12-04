# idea-audit: Phase 3, scoring rules

Load before scoring in Phase 3.

## Weights and axes

**Weighting rule:** one axis is always **primary-source fidelity** (how well the claims
corroborate against real evidence, per Phase 1/2) and it carries the single largest weight, never
tied for first. Every other axis's weight needs one clause of justification in its own table row;
weights sum to 100.

**Default axis set, adapt don't invent:** `primary-source-fidelity`, `fit` (does the adopting repo
actually have the need), and `blast-radius/reversibility` (cost if adopted and wrong). Drop or add
an axis only with the justification clause above. Anchor every axis's score band with one worked
example per level (what a 3 looks like vs an 8 for *this* source), not a bare number.

## Fatal-weakness floor

**Fatal-weakness floor — two triggers:** (1) **the source side is entirely `insufficient
evidence`** (the banner path fired, or the attacker never reached the source) trips the floor
regardless of the weighted sum. (2) **any single criterion scoring below 40% of its own max**
trips the floor. State the 40% threshold in the artifact.

## Per-claim verdicts

Per-claim verdict vocabulary: `MATCH / PARTIAL / GAP / N-A`, with a legend line above the table.
**MATCH:** both the claim's core assertion and its specific details (a number, a scope, a timing)
corroborate. **PARTIAL:** the core assertion corroborates but a specific detail doesn't (or vice
versa) — a named detail mismatch, not "somewhat confident". **GAP:** the core assertion is
contradicted or has no supporting evidence at all. **N-A:** the claim isn't relevant to the
adoption decision. Match claims against saved source text on distinctive substrings or
entity-normalized text, never a single failed exact-string match alone.

## Not adopting

Every "not adopting" item gets a citation (file:line, ADR, or commit) **and** a named doctrine
anchor (a METHODOLOGY rule, YAGNI, maker≠checker, an ADR), labeled explicitly **deferred**,
**declined on evidence**, or **premise dead** — never blurred into one bucket.
