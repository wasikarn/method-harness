#!/usr/bin/env python3
"""scope-paths.py -- list every path a pass changed, for deep-audit step 1.

Usage: scope-paths.py --repo DIR --work DIR (--first SHA | --base SHA | --uncommitted) [--also PATH ...]

--first SHA     the first commit of the pass; the base is its parent, or an empty commit on no branch for a root commit
--uncommitted   the pass is only uncommitted work; the base is the commit HEAD names now, or that empty commit when
                the repo has none
--base SHA      the base an earlier run printed: use it to list the scope again after fixes or drift
--also PATH     a changed file outside the repo (settings, memory store, a sibling repo's file); repeat it on every run

Writes to --work: paths.txt (relative to the repo root, for citation_exists.py --diff-paths) and scope.txt (absolute, for
scope-fingerprint.py), and prints `base <sha>` and the path count. Lists committed, staged, unstaged and untracked
files, both sides of a rename, deletions, and a file committed and then restored on disk.
Exit 0 on success, 1 when nothing changed, 2 on a git or usage error (nothing is written).
"""
import argparse, os, subprocess, sys

EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"


def die(msg):
    print("scope-paths: " + msg, file=sys.stderr)
    sys.exit(2)


def git(repo, *args, ok=(0,)):
    p = subprocess.run(["git", "-C", repo, *args], capture_output=True)
    if p.returncode not in ok:
        die("git %s: %s" % (args[0], p.stderr.decode("utf-8", "replace").strip()))
    return p.returncode, p.stdout


def commit(repo, rev):
    """The full SHA of rev, or None when it does not exist."""
    rc, out = git(repo, "rev-parse", "-q", "--verify", rev + "^{commit}", ok=(0, 1, 128))
    return out.decode().strip() if rc == 0 else None


def empty_commit(repo):
    return git(repo, "-c", "user.name=deep-audit", "-c", "user.email=deep-audit@localhost",
               "commit-tree", EMPTY_TREE, "-m", "base")[1].decode().strip()


def main():
    ap = argparse.ArgumentParser(usage=__doc__.split("\n")[2][7:])
    ap.add_argument("--repo", required=True)
    ap.add_argument("--work", required=True)
    pick = ap.add_mutually_exclusive_group(required=True)
    pick.add_argument("--first")
    pick.add_argument("--base")
    pick.add_argument("--uncommitted", action="store_true")
    ap.add_argument("--also", action="append", default=[])
    a = ap.parse_args()
    if not os.path.isdir(a.work):
        die("no such folder: " + a.work)
    root = os.fsdecode(git(a.repo, "rev-parse", "--show-toplevel")[1])[:-1]
    head = commit(root, "HEAD")
    if a.uncommitted:
        base = head or empty_commit(root)
    else:
        named = commit(root, a.first or a.base) or die("no such commit: " + (a.first or a.base))
        base = named if a.base else commit(root, named + "^") or empty_commit(root)
    diff = ("diff", "--name-only", "--no-renames", "-z")
    listings = [git(root, *diff, base), git(root, *diff, "--cached", base),
                git(root, "ls-files", "--others", "--exclude-standard", "-z")]
    if head:
        listings.append(git(root, *diff, base, head))
    paths = {os.fsdecode(p) for _, out in listings for p in out.split(b"\0") if p}
    also = {os.path.abspath(os.path.expanduser(p)) for p in a.also}
    if any("\n" in p for p in paths | also):
        die("a path holds a newline, which a one-per-line list cannot carry")
    for name, rows in (("paths.txt", paths), ("scope.txt", {os.path.join(root, p) for p in paths} | also)):
        with open(os.path.join(a.work, name), "wb") as f:
            f.write(b"".join(os.fsencode(r) + b"\n" for r in sorted(rows)))
    print("base %s\n%d path(s) in the repo, %d outside it" % (base, len(paths), len(also)))
    return 0 if paths or also else 1


if __name__ == "__main__":
    sys.exit(main())
