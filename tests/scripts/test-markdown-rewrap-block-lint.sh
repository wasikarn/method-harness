#!/usr/bin/env bash
# test-markdown-rewrap-block-lint.sh — a rewrapped Markdown paragraph must not start a line with a
# block marker. CommonMark lets `>` (block quote) and `#`..`######` (ATX heading) interrupt a
# paragraph, so a rewrap that puts one at a line start silently splits the paragraph. The real case
# (PR #686, docs/reference/repo-gotchas.md): rewrapping the code span `cat 2> >(grep -q y)` put
# `>(grep -q y)`:` at a line start, and pandoc rendered the rest of the paragraph as a block quote,
# pairing the later backticks wrongly. Flagged, outside fences and front matter:
# - a `>` or `>>` glued to the next character (`>(`, `>/dev/null`, `>>log`) on a line right after
#   text outside a block quote (lazy lines count as inside): a deliberate quote is `> text`, a
#   wrapped shell redirect is not;
# - an ATX heading right after a paragraph line (not a list item, table row, quote, heading, HTML).
# Neither counts after a horizontal rule, setext underline or link reference definition, and HTML
# blocks (by CommonMark's start and end rules) and comments are skipped. Fences follow CommonMark: a
# backtick opener's info string has no backtick, and a closer is bare. SCANNED_OUT, if set, names a
# file that gets the count of files read.
# Lists are out of scope: a list right after its lead-in line is common and deliberate.
# Fix a hit by rewrapping so the marker stays mid-line, or with a blank line before a real heading.
set -uo pipefail
HERE="$(cd -P "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
. "$ROOT/scripts/_lib/tmp-delete.sh"
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }

# Prints "file:line: text" for each hit in the Markdown files named as arguments.
hits() { python3 "$ROOT/scripts/_lib/markdown-rewrap.py" "$@"; }

echo "=== no rewrapped Markdown line opens a block mid-paragraph ==="

probe=$(mktemp -d)
[ -n "$probe" ] && [ -d "$probe" ] || { echo "  FAIL: mktemp -d failed, probe rows cannot run" >&2; exit 1; }
trap '[ -n "$probe" ] && tmp_delete "$probe"' EXIT
cat > "$probe/bad.md" <<'EOF'
when the writer never writes to the fd holding it (`true | grep -q 1`, `cat 2>
>(grep -q y)`: whether it writes there is the program's run-time behaviour

a redirect wrapped as
>/dev/null keeps going

the next note is
# not a heading the writer meant
```inline``` code span, not a fence, so the scan goes on
>(wrapped redirect after it)
```sh
```sh is not a closer: a closer has nothing after its backticks
# a comment inside the still-open block
```
text after the real closer
>&2 wrapped again
> a quote, then a blank line ends it

text after the quote
>(glued again)

an append redirect wrapped as
>>file.log keeps going

<https://example.com> starts a paragraph, not an HTML block
>(wrapped after an autolink)

```html
<pre>
<!-- an unclosed comment inside a fence is code
```
text after an html fence
>(wrapped after the fence)
EOF
cat > "$probe/good.md" <<'EOF'
---
# front matter comment
---
**Before:**
> a deliberate quote after its label
> its second line
>continued lazily inside the quote

# Heading after a blank line
text right before a list
- item
## Heading after a list item

```sh
echo text
>(grep -q y)
# shell comment
```
~~~~
```sh
# an inner fence and its closer stay code until the longer tilde fence closes
```
~~~~
> a quote
lazy line inside it
>(still the same quote)

intro

---
# Heading after a horizontal rule
[ref]: https://example.com
# Heading after a link reference definition
Setext heading
===
# Heading after a setext underline

<!--
a comment
# commented-out heading
>(commented-out redirect)
-->

<details>
# not rendered as a heading inside the HTML block
</details>

text right before a block tag
<div>
>raw glued inside the div
</div>

<pre>
x

# still raw inside pre until its closing tag
</pre>

```html
<div>
```
```
# a shell comment in a later fence stays code
>(grep -q y)
```

- a bullet that wraps
  onto a second line
# Heading after a multi-line list item
1. an item
   wrapped
## Heading after a wrapped numbered item
EOF
got=$(hits "$probe/bad.md" | sed 's/^[^:]*:\([0-9]*\):.*/\1/' | tr '\n' ' ')
[ "$got" = "2 5 8 10 16 20 23 26 33 " ] && ok "probe: a glued > after text and a heading after a paragraph are caught, also past an inline triple-backtick span, a closer with an info string and a quote ended by a blank line (lines 2 5 8 10 16 20 23 26 33)" \
  || bad "probe: bad.md gave lines [$got], want [2 5 8 10 16 20 23 26 33 ]"
out=$(hits "$probe/good.md")
[ -z "$out" ] && ok "probe: quotes after a label, lazy quote lines, headings after a blank, a list item (one line or wrapped), a rule, a link ref or a setext underline, fences (HTML-looking lines inside are code), HTML blocks, comments and front matter pass" \
  || bad "probe: good.md was flagged: $out"
files=()
while IFS= read -r -d '' f; do files+=("$ROOT/$f"); done < <(git -C "$ROOT" ls-files -z '*.md')
out=$(SCANNED_OUT="$probe/scanned" hits "${files[@]}")
scanned=$(cat "$probe/scanned" 2>/dev/null || echo 0)
[ -z "$out" ] && ok "no tracked Markdown line opens a block mid-paragraph" \
  || bad "a Markdown line opens a block mid-paragraph (rewrap so the marker stays mid-line, or add a blank line before a real heading): $(printf '%s' "$out" | sed "s|$ROOT/||" | tr '\n' ';')"

[ "$scanned" -ge 100 ] && ok "lint read $scanned of ${#files[@]} tracked Markdown files (not vacuous)" \
  || bad "lint read only $scanned of ${#files[@]} tracked Markdown files (missing in a sparse checkout, or not UTF-8)"

echo "=== Summary: $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
