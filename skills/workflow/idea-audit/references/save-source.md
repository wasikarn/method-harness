# idea-audit: Phase 1, save the source

Load before dispatching Phase 1. The host saves the source (never Agent A); follow the branch for
the source's kind.

- **Pasted text:** write it verbatim to `<scratchpad>/idea-audit-source-<slug>.md` — the session
  scratchpad directory from the environment, never a repo-relative path. `<slug>` is a short
  per-run topic slug.
- **Local file:** copy verbatim to the same scratchpad path; a document (pdf, docx, pptx, xlsx)
  goes through `markitdown <file>` first; in a converted spreadsheet `NaN` marks an empty cell:
  read it as blank, not as a value.
- **URL:** fetch raw bytes with `curl -fsSL --max-time 30 <url> -o <path>`, never `WebFetch`.
  Then apply the **2 KiB (2048 bytes) size floor**: `stat -f%z <path> 2>/dev/null || stat -c%s <path>`
  under 2048 routes to the banner path. **Curl failing outright, or the file falling under the
  size floor, routes to the banner path — never silent acceptance of unvalidated content as
  primary evidence.**
- **Banner path** (raw fetch unavailable or failed validation): save whatever was retrieved,
  prefixed with `<!-- WebFetch-derived, lossy extraction, not the raw source -->` on line 1. Any
  claim resting only on a banner-marked file is graded `insufficient evidence` in Phase 2/3, never
  `MATCH`/`GAP`.
