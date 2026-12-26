#!/usr/bin/env bash
# deep-audit's SKILL.md and references cite each other's sections and files; a cite that
# resolves nowhere sends the auditor to a step that does not exist. Checks a broken copy too, so the scan bites.
# Run standalone: bash tests/skills/test-deep-audit-guides.sh
set -uo pipefail
ROOT="$(cd -P "$(dirname "$0")/../.." && pwd)"
python3 - "$ROOT" <<'PY'
import glob, os, re, sys

ROOT = sys.argv[1]
SKILL = os.path.join(ROOT, "skills/review/deep-audit")
NAMES = ("SKILL.md", "references/playbook.md", "references/runbook.md")


def problems(text, refs, exists):
    """text: file -> body; refs: every references/*.md name; exists(path under ROOT)."""
    skill, playbook, runbook = (text[n] for n in NAMES)
    out = []
    sections = set(re.findall(r"^## (R\d+)\.", runbook, re.M))
    for name in text:
        for r in sorted(set(re.findall(r"\bR\d+\b", text[name])) - sections):
            out.append("%s cites %s, which the runbook does not have" % (name, r))
    for r in sorted(sections - set(re.findall(r"\bR\d+\b", skill + playbook))):
        out.append("runbook %s is cited by neither SKILL.md nor the playbook" % r)
    chapters = set(re.findall(r"^## (\d+)\.", playbook, re.M))
    cited = re.findall(r"Playbook § (\d+)", "\n".join(text.values())) + re.findall(r"(?<!Playbook )§ (\d+)", playbook)
    for c in sorted(set(cited) - chapters):
        out.append("Playbook § %s does not exist" % c)
    body = "\n".join(text.values())
    for ref in refs:  # a file's own text does not count as naming it
        if ref not in "\n".join(v for n, v in text.items() if n != "references/" + ref):
            out.append("references/%s is named nowhere" % ref)
    ours = r"`(?:references/)?(playbook|runbook|codex|claude-checker|rationale)\.md`"
    cites = {m + ".md" for m in re.findall(ours, body)} | set(re.findall(r"`references/([\w-]+\.md)`", body))
    for m in sorted(cites - set(refs)):
        out.append("references/%s is cited and missing" % m)
    for prefix, base in (("<mh>/", ""), ("<skill>/", "skills/review/deep-audit/")):
        for path in sorted(set(re.findall(re.escape(prefix) + r"([\w./-]+\.(?:py|sh|md))", body))):
            if not exists(base + path):
                out.append("%s%s does not exist" % (prefix, path))
    return out


refs = [os.path.basename(p) for p in glob.glob(os.path.join(SKILL, "references/*.md"))]
text = {n: open(os.path.join(SKILL, n), encoding="utf-8").read() for n in ["SKILL.md"] + ["references/" + r for r in refs]}
exists = lambda p: os.path.exists(os.path.join(ROOT, p))
found = problems(text, refs, exists)
for f in found:
    print("FAIL: " + f, file=sys.stderr)

rb, pb = NAMES[2], NAMES[1]
missed = 0
if not any("rationale.md" in f for f in problems(text, [r for r in refs if r != "rationale.md"], exists)):
    missed += 1
    print("FAIL: planted break not caught: a reference cited by bare name is gone", file=sys.stderr)
for desc, name, old, new in (
    ("a removed runbook section", rb, "## R5. ", "## Five. "),
    ("a section nobody cites", rb, "## R9. ", "## R99. x\n\n## R9. "),
    ("a removed playbook chapter", pb, "## 6. ", "## Six. "),
    ("a wrong script path", rb, "check-verdict.py", "check-verdicts.py"),
    ("a wrong section in another reference", "references/claude-checker.md", "R3, item 7", "R30, item 7"),
    ("a wrong chapter in another reference", "references/codex.md", "**Lenses", "Playbook § 42 **Lenses"),
    ("a deleted reference", "SKILL.md", "references/codex.md", "references/codex-gone.md"),
):
    broken = dict(text, **{name: text[name].replace(old, new)})
    if broken == text or not problems(broken, refs, exists):
        missed += 1
        print("FAIL: planted break not caught: " + desc, file=sys.stderr)
print("%d problem(s), %d planted break(s) missed" % (len(found), missed))
sys.exit(1 if found or missed else 0)
PY
rc=$?
[ "$rc" -eq 0 ] && echo "PASS" || echo "FAIL"
exit "$rc"
