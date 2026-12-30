#!/usr/bin/env python3
"""markdown-rewrap.py FILE...: print "file:line: text" for each line that opens a block inside a Markdown paragraph.

Exit 1 when it prints one. What counts and why: the header of tests/scripts/test-markdown-rewrap-block-lint.sh,
which also tests it. Called there and by gauntlet-lint.sh. A file that cannot be read as UTF-8 is skipped.
"""

import os, re, sys
glued = re.compile(r'^ {0,3}>+[^ \t>]')
heading = re.compile(r'^ {0,3}#{1,6}(?:[ \t]|$)')
fence = re.compile(r'^ {0,3}(`{3,}|~{3,})(.*)$')
quote = re.compile(r'^ {0,3}>')
not_para = re.compile(r'^ {0,3}(?:>|#|[-+*][ \t]|\d+[.)][ \t]|\||<)')
# a line after which a marker opens no paragraph split: a horizontal rule, a setext underline, a
# link reference definition
leaf = re.compile(r'^ {0,3}(?:([-*_])(?:[ \t]*\1){2,}[ \t]*|=+[ \t]*|\[[^\]]+\]:[ \t].*)$')
html_tag = re.compile(r'^ {0,3}</?([A-Za-z][A-Za-z0-9-]*)(?=[\s/>]|$)')
html_alone = re.compile(r'^ {0,3}</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>]*)?/?>\s*$')
RAW = {'pre', 'script', 'style', 'textarea'}
BLOCK = set('address article aside base basefont blockquote body caption center col colgroup dd '
            'details dialog dir div dl dt fieldset figcaption figure footer form frame frameset h1 '
            'h2 h3 h4 h5 h6 head header hr html iframe legend li link main menu menuitem nav '
            'noframes ol optgroup option p param search section summary table tbody td tfoot th '
            'thead title tr track ul'.split())
list_item = re.compile(r'^ {0,3}(?:[-+*]|\d+[.)])[ \t]')
scanned, found = 0, 0
for f in sys.argv[1:]:
    try:
        lines = open(f, encoding='utf-8').read().split('\n')
    except (OSError, UnicodeDecodeError):
        continue
    scanned += 1
    start = 0
    if lines and lines[0].strip() == '---':
        for j in range(1, len(lines)):
            if lines[j].strip() in ('---', '...'):
                start = j + 1
                break
    open_fence, html, in_quote, in_list, prev = None, None, False, False, ''
    for n in range(start, len(lines)):
        line = lines[n]
        m = fence.match(line)
        # code comes first: an HTML-looking line inside a fence is code, not an HTML block
        if open_fence:
            # a closer is the same character, at least as long, with nothing after it but spaces
            if (m and m.group(1)[0] == open_fence[0] and len(m.group(1)) >= len(open_fence)
                    and not m.group(2).strip()):
                open_fence = None
            prev = ''
            continue
        if html:
            # a comment ends at -->, a raw block (<pre>, <script>, ...) at its closing tag, any
            # other HTML block at a blank line
            if ((html == 'comment' and '-->' in line) or (html == 'block' and not line.strip())
                    or (html not in ('comment', 'block') and html in line.lower())):
                html = None
            prev = ''
            continue
        if not line.strip():
            in_quote, in_list, prev = False, False, ''
            continue
        # a backtick fence's info string has no backtick: ```code``` text is an inline span
        if m and not (m.group(1)[0] == '`' and '`' in m.group(2)):
            open_fence, in_quote, in_list, prev = m.group(1), False, False, ''
            continue
        if re.match(r'^ {0,3}<!--', line):
            if '-->' not in line:
                html = 'comment'
            prev = ''
            continue
        t = html_tag.match(line)
        if t:
            name = t.group(1).lower()
            if name in RAW:
                if f'</{name}>' not in line.lower():
                    html = f'</{name}>'
                prev = ''
                continue
            # CommonMark block tags open an HTML block even right after text; any other tag only
            # when it stands alone after a blank line (a paragraph may start with an inline tag)
            if name in BLOCK or (not prev.strip() and html_alone.match(line)):
                html, prev = 'block', ''
                continue
        if prev.strip() and not leaf.match(prev):
            # a heading right after a list item's lines ends the list; it splits no paragraph
            if ((glued.match(line) and not in_quote)
                    or (heading.match(line) and not in_list and not not_para.match(prev))):
                print(f'{f}:{n + 1}: {line}')
                found = 1
        if quote.match(line):
            in_quote = True
        elif heading.match(line) or leaf.match(line):
            in_quote = in_list = False
        if list_item.match(line):
            in_list = True
        prev = line
if os.environ.get('SCANNED_OUT'):
    with open(os.environ['SCANNED_OUT'], 'w') as out:
        out.write(f'{scanned}\n')
sys.exit(found)
