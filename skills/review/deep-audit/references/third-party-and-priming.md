# deep-audit: step 3 brief for a third-party tool, and priming

Moved from `SKILL.md` step 3 unchanged.

## Third-party tool

When the artifact describes a third-party tool, the brief also
names the authoritative source for that tool's behaviour (the installed files of the version the artifact
names, over the tool's web pages) and asks the checker to cite it, by `path:line` or a backticked command,
for each such claim; a claim that source is silent on goes in `checked[]`, marked web-only, with a backticked
fetch of the page as its evidence.

## Priming

**Priming:** when you already have direct evidence pointing at something specific (a concrete
claim you can name, not "check everything harder"), you may name it in the brief and ask the
checker to verify or refute it. **When the brief primes any item, require one `findings[]` entry
per primed item, `summary` starting `CONFIRMED:` or `DISPUTED:`** — otherwise "checked and
cleared" reads the same as "never looked".
