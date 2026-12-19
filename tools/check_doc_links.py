#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Every relative link in the repository's Markdown resolves.

Each tracked *.md file (and each webdocs .mdx page) is parsed as
CommonMark with markdown-it-py, so code blocks, code spans, escapes,
entities, containers and reference links are read as GitHub reads them.
Every link and image destination, and every `href` in inline or block
HTML, whose target is relative must name an existing file or directory;
a `#fragment` into a Markdown file must name one of its headings (GitHub's
slug of the heading text, duplicates numbered `-1`, `-2`, …) or an
explicit `id` / `name` anchor in its HTML, or an explicit heading id
(`{#id}`, or Fumadocs' `[#id]` in an MDX page). External links (a scheme,
`//`) and site-absolute routes (`/docs/...`) are not checked. An MDX page
may link a sibling page by its route, without the extension; its front
matter, import/export lines and JSX tag lines are skipped, so the
Markdown inside a component is checked.

Usage:
  tools/check_doc_links.py            # all tracked Markdown
  tools/check_doc_links.py FILE...    # only these files (paths from the
                                      # current directory)
Needs markdown-it-py:
  python3 -m pip install --require-hashes -r tools/requirements-doc-links.txt
Exit 0 when every link resolves; 1 when a link is broken or a FILE cannot
be read (each listed as file:line); 2 when markdown-it-py is missing.
"""
import html
import os
import re
import subprocess
import sys
import unicodedata
from urllib.parse import unquote

try:
    from markdown_it import MarkdownIt
except ImportError:
    sys.stderr.write('check_doc_links: needs markdown-it-py: python3 -m pip install '
                     '--require-hashes -r tools/requirements-doc-links.txt\n')
    sys.exit(2)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MD = MarkdownIt('commonmark').enable('table').enable('strikethrough')
HREF = re.compile(r'''<a\s[^>]*?\bhref\s*=\s*["']([^"']+)["']''', re.I | re.S)
HREF_ATTR = re.compile(r'''\bhref\s*=\s*["']([^"']+)["']''')
JSX_TAG = re.compile(r'</?[A-Z][\w.]*(?:\s(?:[^<>{}]|\{[^{}]*\}|\{\{[^{}]*\}\})*?)?/?>|</>|<>')
JSX_OPEN = re.compile(r'</?[A-Z][\w.]*(?:\s|$)')
FENCE = re.compile(r'^ {0,3}(`{3,}|~{3,})')
HTML_COMMENT = re.compile(r'<!--.*?-->', re.S)
EXPLICIT_ID = re.compile(r'\s*(?:\{#([^}]+)\}|\[#([^\]]+)\])\s*$')
IMPORT = re.compile(r'^\s*(import|export)\s')
ANCHOR = re.compile(r'''<[a-z][^>]*?\b(?:id|name)\s*=\s*["']([^"']+)["']''', re.I)


def tracked_markdown():
    out = subprocess.run(['git', 'ls-files', '-z', '--', '*.md', '*.mdx'], cwd=ROOT,
                         capture_output=True, check=True).stdout.decode('utf-8')
    return [p for p in out.split('\0') if p and '/node_modules/' not in p]


def slugify(text):
    """GitHub's heading id: lower case, spaces to '-', punctuation dropped."""
    out = []
    for ch in unicodedata.normalize('NFC', text).strip().lower():
        cat = unicodedata.category(ch)
        if ch == ' ':
            out.append('-')
        elif ch in '-_' or cat[0] in 'LNM':
            out.append(ch)
    return ''.join(out)


def heading_text(inline):
    """(text, explicit id or None) of a heading's inline content.

    An explicit id is a trailing `{#id}` (or Fumadocs' `[#id]`) in the
    heading's last text node; code-span text is never read as one.
    """
    kids = [c for c in inline.children or []]
    explicit = None
    if kids and kids[-1].type == 'text':
        m = EXPLICIT_ID.search(kids[-1].content)
        if m:
            explicit = m.group(1) or m.group(2)
    parts = []
    for i, c in enumerate(kids):
        if c.type == 'text':
            text = c.content
            if explicit is not None and i == len(kids) - 1:
                text = EXPLICIT_ID.sub('', text)
            parts.append(text)
        elif c.type == 'code_inline':
            parts.append(c.content)
        elif c.type in ('softbreak', 'hardbreak'):
            parts.append(' ')
        elif c.type == 'image':
            parts.append(''.join(x.content for x in c.children or []))
    return ''.join(parts), explicit


_parsed = {}


def mdx_to_markdown(text):
    """An MDX page as the Markdown inside it.

    The front matter, import/export lines and JSX component tags are
    blanked (line numbers kept): a tag's own syntax goes, the Markdown
    beside or between tags stays, and nothing inside a fenced code block
    is touched. An href on a removed tag is kept as an HTML anchor.
    """
    out = []
    lines = text.split('\n')
    in_front = bool(lines) and lines[0].strip() == '---'
    fence = None
    open_tag = None  # text of a JSX tag still open across lines
    open_lines = 0
    for i, line in enumerate(lines):
        if in_front:
            out.append('')
            if i > 0 and line.strip() == '---':
                in_front = False
            continue
        if open_tag is None:
            f = FENCE.match(line)
            if fence is None and f:
                fence = f.group(1)
                out.append(line)
                continue
            if fence is not None:
                if f and f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence) \
                        and not line.strip()[len(f.group(1)):].strip():
                    fence = None
                out.append(line)
                continue
            if IMPORT.match(line):
                out.append('')
                continue
        rest = line if open_tag is None else open_tag + '\n' + line
        kept = []
        pos = 0
        open_tag = None
        removed = []
        for m in JSX_TAG.finditer(rest):
            kept.append(rest[pos:m.start()])
            removed.append(m.group(0))
            pos = m.end()
        tail = rest[pos:]
        start = JSX_OPEN.search(tail)
        open_lines = open_lines + 1 if start else 0
        if start and open_lines <= 30:
            open_tag = tail[start.start():]
            tail = tail[:start.start()]
        kept.append(tail)
        anchors = ''.join(f'<a href="{h}"></a>'
                          for tag in removed for h in HREF_ATTR.findall(tag))
        out.append((''.join(kept).split('\n')[-1]) + anchors)
    return '\n'.join(out)


def parse(path):
    if path not in _parsed:
        with open(path, encoding='utf-8') as f:
            text = f.read()
        if path.endswith('.mdx'):
            text = mdx_to_markdown(text)
        _parsed[path] = MD.parse(text)
    return _parsed[path]


def html_attrs(regex, text):
    """(newline offset, decoded value) of each attribute match, comments skipped."""
    text = HTML_COMMENT.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)), text)
    for m in regex.finditer(text):
        yield text.count('\n', 0, m.start()), html.unescape(m.group(1))


_anchor_cache = {}


def anchors_of(path):
    if path in _anchor_cache:
        return _anchor_cache[path]
    found = set()
    try:
        tokens = parse(path)
    except (OSError, UnicodeDecodeError):
        _anchor_cache[path] = found
        return found
    for tok in tokens:
        if tok.type == 'html_block':
            found.update(v for _, v in html_attrs(ANCHOR, tok.content))
        elif tok.type == 'inline':
            for c in tok.children or []:
                if c.type == 'html_inline':
                    found.update(v for _, v in html_attrs(ANCHOR, c.content))
    for i, tok in enumerate(tokens):
        if tok.type != 'heading_open':
            continue
        text, explicit = heading_text(tokens[i + 1])
        if explicit:
            found.add(explicit)
        base = slugify(text)
        cand, n = base, 0
        while cand in found:
            n += 1
            cand = f'{base}-{n}'
        found.add(cand)
    _anchor_cache[path] = found
    return found


def targets(tokens):
    """(line, target) for every link, image and HTML href in the document."""
    for tok in tokens:
        line = (tok.map[0] + 1) if tok.map else 0
        if tok.type == 'html_block':
            for k, t in html_attrs(HREF, tok.content):
                yield line + k, t
        if tok.type != 'inline':
            continue
        offset = 0
        for c in tok.children or []:
            if c.type in ('softbreak', 'hardbreak'):
                offset += 1
            elif c.type == 'link_open':
                yield line + offset, c.attrGet('href')
            elif c.type == 'image':
                yield line + offset, c.attrGet('src')
            elif c.type == 'html_inline':
                for k, t in html_attrs(HREF, c.content):
                    yield line + offset + k, t


def check_target(src, target):
    if not target or re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target) or target.startswith('//'):
        return None
    if target.startswith('/'):
        return None  # site route (webdocs) or absolute URL path
    path, _, frag = target.partition('#')
    path = unquote(path.split('?')[0])
    frag = unquote(frag)
    if not path:
        dest = os.path.join(ROOT, src)
    else:
        dest = os.path.normpath(os.path.join(ROOT, os.path.dirname(src), path))
        if not os.path.exists(dest) and src.endswith('.mdx'):
            # an MDX page links a sibling page by its route, without extension
            for cand in (dest + '.mdx', dest + '.md', os.path.join(dest, 'index.mdx')):
                if os.path.exists(cand):
                    dest = cand
                    break
        if not os.path.exists(dest):
            return f'missing file {path}'
    if frag and dest.endswith(('.md', '.mdx')) and os.path.isfile(dest):
        if re.fullmatch(r'[Ll]\d+(-[Ll]?\d+)?', frag):
            return None
        anchors = anchors_of(dest)
        if frag not in anchors and frag.lower() not in anchors:
            return f'no anchor #{frag} in {os.path.relpath(dest, ROOT)}'
    return None


def main(argv):
    files = [os.path.relpath(os.path.abspath(a), ROOT) for a in argv] or tracked_markdown()
    bad = 0
    for src in files:
        try:
            tokens = parse(os.path.join(ROOT, src))
        except (OSError, UnicodeDecodeError) as e:
            print(f'{src}: cannot read: {e}')
            bad += 1
            continue
        for n, t in targets(tokens):
            err = check_target(src, t)
            if err:
                print(f'{src}:{n}: {err} ({t})')
                bad += 1
    if bad:
        print(f'check_doc_links: {bad} problem(s)')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
