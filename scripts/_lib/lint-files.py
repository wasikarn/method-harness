#!/usr/bin/env python3
"""lint-files.py [--prefix P] <file>... -- compile every .py and JSON-parse every .json in one python
process (run-gauntlet.sh used to start python once per file). Every bad file is reported, not just
the first. Writes nothing.
Exit 1 if any file failed."""
import json
import sys

args = sys.argv[1:]
prefix = ""
if args[:1] == ["--prefix"]:
    prefix, args = args[1], args[2:]
rc = 0
for f in args:
    try:
        if f.endswith(".json"):
            with open(f, encoding="utf-8") as fh:
                json.load(fh)
        else:
            # compile() in memory: py_compile writes __pycache__, which fails in a tree this run cannot write
            with open(f, "rb") as fh:
                compile(fh.read(), f, "exec", dont_inherit=True)
    except Exception as e:  # bad JSON, bad Python, unreadable file, bad encoding
        kind = "invalid JSON" if f.endswith(".json") else "Python does not compile"
        print(f"{prefix}{kind}: {f}: {e}", file=sys.stderr)
        rc = 1
sys.exit(rc)
