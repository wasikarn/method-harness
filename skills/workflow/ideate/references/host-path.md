# ideate: the opt-in host path (Phase 2 scoring and Phase 3 Deepen)

Load only when the user asks for host scoring ("host scoring", "no critic"); the default critic
path does not need this file.

## Phase 2 on the host

1. **Score** every idea on three axes, 0-10, before ranking any (anchoring guard):
   novelty (distance from the obvious default), viability (could it ship), fit (addresses the
   stated problem). Then pipe the scores into `scripts/rank.py` (stdin JSON, see the file
   docstring) for `total`, the shortlist, runner-up and non-obvious pick; viability weighs
   heaviest because unshippable-but-brilliant is the dominant failure mode. Attach a one-line
   `trap` reason to any attractive idea with a hidden cost, false economy, scale ceiling, or
   premature abstraction (confirmation guard: look for why an attractive idea is wrong). `trap`
   is a reason field, never a score threshold.
2. **Cluster** into 3-6 groups by underlying angle, labelled by the angle ("remove-the-server
   plays"), never by surface keyword. A cluster drawn from 3 or more distinct frames is
   independent convergence: say so beside the label.
3. **Shortlist** rank.py's top 3 (traps excluded) with a one-line reason each, the
   runner-up and why it missed, and a confidence level with its reason.

## Phase 3: Deepen

Dispatch 3 parallel Agent calls (`subagent_type: general-purpose`), one per shortlisted idea,
each prompt the FOCUS block from
`references/algorithm-detail.md`, Phase 3, plus the focus idea and the Phase 1 sibling ideas as a
read-only recombination pool. Never pass another deepen branch's output. Done when: each
returns a sketch, a load-bearing risk, a first concrete step, and 3-5 child ideas.
