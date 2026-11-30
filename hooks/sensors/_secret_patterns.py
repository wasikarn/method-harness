#!/usr/bin/env python3
# Secret patterns for hooks/sensors/bash-output-redact.py, which redacts them from tool output.
# Moved here from the removed secret-scan gate (2026-11-30); nothing blocks on them.
import re

PATTERNS = [
    ("AWS access/session key", re.compile(r"\b(?:AKIA|ASIA)([0-9A-Z]{16})\b"), True),
    ("Anthropic", re.compile(r"\bsk-ant-[a-z]{2,8}\d{2}-([A-Za-z0-9_-]{32,})\b"), True),
    ("OpenAI", re.compile(r"\bsk-(?:(?:proj|svcacct|admin)-)?([A-Za-z0-9_-]{20,}T3BlbkFJ[A-Za-z0-9_-]{20,})\b"), True),
    ("GitHub token", re.compile(r"\bgh[pousr]_([A-Za-z0-9]{36})\b"), True),
    ("GitHub fine-grained PAT", re.compile(r"\bgithub_pat_([A-Za-z0-9_]{82})\b"), True),
    ("GitLab PAT", re.compile(r"\bglpat-([A-Za-z0-9_-]{20,})\b"), True),
    ("HuggingFace", re.compile(r"\bhf_([A-Za-z0-9]{34,})\b"), True),
    ("Slack", re.compile(r"\bxox[baprs]-([0-9]{10,13}-[0-9]{10,13}(?:-[0-9]{10,13})?-[A-Za-z0-9]{24,34})\b"), True),
    ("Stripe secret/restricted", re.compile(r"\b(?:sk|rk)_(?:test|live|prod)_([A-Za-z0-9]{24,})\b"), True),
    ("Google API key", re.compile(r"\bAIza([0-9A-Za-z_-]{35})\b"), True),
    ("npm", re.compile(r"\bnpm_([A-Za-z0-9]{36})\b"), True),
    ("PyPI", re.compile(r"\bpypi-AgEIcHlwaS5vcmc([A-Za-z0-9_-]{50,})\b"), True),
    ("Private key", re.compile(
        r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----[ \t]*\r?\n"
        r"(?:[A-Za-z0-9-]+:[^\n]*\r?\n)*\r?\n?[A-Za-z0-9+/=]{40,}"
    ), False),
]

SUPPRESS_MARKERS = ("gitleaks:allow", "pragma: allowlist secret")

# Published, vendor-documented example values only, in their CAPTURED-BODY
# form (i.e. with the fixed vendor prefix already stripped) -- never guessed.
EXAMPLE_TOKENS = {"IOSFODNN7EXAMPLE"}  # AWS's own docs: AKIAIOSFODNN7EXAMPLE


def is_placeholder(body):
    # Skip only a token whose variable portion is a canonical placeholder
    # shape: a published example, or >=90% one repeated-or-ascending-by-1
    # run. Deliberately NOT a generic word-substring check (your/fake/
    # sample/etc.) -- that was a real false-negative bypass (a real leaked
    # key containing one of those words, or a deliberately crafted one,
    # would have silently passed).
    if not body:
        return False
    if body in EXAMPLE_TOKENS:
        return True
    n = len(body)
    best = cur = 1
    for i in range(1, n):
        if body[i] == body[i - 1] or ord(body[i]) == ord(body[i - 1]) + 1:
            cur += 1
        else:
            cur = 1
        if cur > best:
            best = cur
    return (best / n) >= 0.90

