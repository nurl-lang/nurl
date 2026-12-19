#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Every relative link in the repository's Markdown resolves.

Checks each `[text](target)` and `<a href="target">` in tracked *.md files
(webdocs .mdx pages too) whose target is relative: the file or directory
must exist, and a `#fragment` into a Markdown file must name one of its
headings (GitHub's slug rules) or an explicit `<a id=…>` / `{#id}` anchor.
Links inside fenced code blocks and inline code are ignored. External
links (a scheme, `//`, `mailto:`) and site-absolute webdocs routes
(`/docs/...`) are not checked.

Usage:
  tools/check_doc_links.py            # all tracked Markdown
  tools/check_doc_links.py FILE...    # only these files
Exit 0 when every link resolves, 1 otherwise (each broken link listed).
"""
import os
import re
import subprocess
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

HREF = re.compile(r'<a\s[^>]*href="([^"]+)"', re.I)
REFDEF = re.compile(r'^\s{0,3}\[[^\]]+\]:\s*<?(\S+?)>?(?:\s+.*)?$')
ANCHOR = re.compile(r'<a\s[^>]*(?:id|name)="([^"]+)"', re.I)
HEADING = re.compile(r'^(#{1,6})\s+(.*?)\s*#*\s*$')
EXPLICIT_ID = re.compile(r'\{#([^}]+)\}\s*$')
FENCE = re.compile(r'^\s*(`{3,}|~{3,})')
INLINE_CODE = re.compile(r'(`+)(.+?)\1')


def tracked_markdown():
    out = subprocess.run(['git', 'ls-files', '*.md', '*.mdx'], cwd=ROOT,
                         capture_output=True, text=True, check=True).stdout
    return [p for p in out.splitlines() if p and '/node_modules/' not in p]


def inline_targets(text):
    """Destinations of inline links and images: `[t](dest)`, `![t](dest)`.

    A destination is either `<...>` (may hold spaces) or a run of
    non-space characters with balanced parentheses, as CommonMark reads it.
    """
    out = []
    i = 0
    while True:
        j = text.find('](', i)
        if j < 0:
            return out
        k = j + 2
        while k < len(text) and text[k] in ' \t':
            k += 1
        if k < len(text) and text[k] == '<':
            end = text.find('>', k + 1)
            if end < 0:
                i = k
                continue
            out.append(text[k + 1:end])
            i = end + 1
            continue
        depth = 0
        start = k
        while k < len(text):
            c = text[k]
            if c == '\\' and k + 1 < len(text):
                k += 2
                continue
            if c.isspace():
                break
            if c == '(':
                depth += 1
            elif c == ')':
                if depth == 0:
                    break
                depth -= 1
            k += 1
        if k > start:
            out.append(text[start:k])
        i = max(k, j + 2)


def strip_code(lines):
    """Yield (lineno, text) with fenced blocks dropped and inline code blanked."""
    fence = None
    for i, line in enumerate(lines, 1):
        m = FENCE.match(line)
        if m:
            mark = m.group(1)
            if fence is None:
                fence = mark[0] * len(mark)
                continue
            if mark.startswith(fence):
                fence = None
                continue
        if fence is not None:
            continue
        yield i, INLINE_CODE.sub(lambda m: ' ' * len(m.group(0)), line)


def slugify(text):
    text = re.sub(r'<[^>]+>', '', text)
    text = re.sub(r'!?\[([^\]]*)\]\([^)]*\)', r'\1', text)
    text = text.replace('`', '')
    text = unicodedata.normalize('NFC', text).strip().lower()
    out = []
    for ch in text:
        cat = unicodedata.category(ch)
        if ch in ' -':
            out.append('-' if ch == ' ' else ch)
        elif ch == '_' or cat[0] in 'LN' or cat == 'Mn':
            out.append(ch)
    return ''.join(out)


_anchor_cache = {}


def anchors_of(path):
    if path in _anchor_cache:
        return _anchor_cache[path]
    found = set()
    counts = {}
    try:
        with open(path, encoding='utf-8') as f:
            lines = f.read().splitlines()
    except (OSError, UnicodeDecodeError):
        _anchor_cache[path] = found
        return found
    fence = None
    for line in lines:
        m = FENCE.match(line)
        if m:
            mark = m.group(1)
            if fence is None:
                fence = mark[0] * len(mark)
            elif mark.startswith(fence):
                fence = None
            continue
        if fence is not None:
            continue
        for a in ANCHOR.findall(line):
            found.add(a)
        h = HEADING.match(line)
        if h:
            title = h.group(2)
            e = EXPLICIT_ID.search(title)
            if e:
                found.add(e.group(1))
                title = EXPLICIT_ID.sub('', title)
            base = slugify(title)
            n = counts.get(base, 0)
            counts[base] = n + 1
            found.add(base if n == 0 else f'{base}-{n}')
    _anchor_cache[path] = found
    return found


def check_target(src, target):
    if re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target) or target.startswith('//'):
        return None
    if target.startswith('/'):
        return None  # site route (webdocs) or absolute URL path
    path, _, frag = target.partition('#')
    if not path:
        dest = os.path.join(ROOT, src)
    else:
        dest = os.path.normpath(os.path.join(ROOT, os.path.dirname(src), path.split('?')[0]))
        if not os.path.exists(dest) and src.endswith('.mdx'):
            # an MDX page links a sibling page by its route, without extension
            for cand in (dest + '.mdx', dest + '.md', os.path.join(dest, 'index.mdx')):
                if os.path.exists(cand):
                    dest = cand
                    break
        if not os.path.exists(dest):
            return f'missing file {path}'
    if frag and dest.endswith(('.md', '.mdx')) and os.path.isfile(dest):
        if frag.startswith(('L', 'l')) and re.fullmatch(r'[Ll]\d+(-[Ll]?\d+)?', frag):
            return None
        if frag not in anchors_of(dest) and frag.lower() not in anchors_of(dest):
            return f'no anchor #{frag} in {os.path.relpath(dest, ROOT)}'
    return None


def main(argv):
    files = argv or tracked_markdown()
    bad = 0
    for src in files:
        full = os.path.join(ROOT, src)
        try:
            with open(full, encoding='utf-8') as f:
                lines = f.read().splitlines()
        except (OSError, UnicodeDecodeError):
            continue
        for n, text in strip_code(lines):
            targets = inline_targets(text) + HREF.findall(text)
            m = REFDEF.match(text)
            if m:
                targets.append(m.group(1))
            for t in targets:
                err = check_target(src, t)
                if err:
                    print(f'{src}:{n}: {err} ({t})')
                    bad += 1
    if bad:
        print(f'check_doc_links: {bad} broken link(s)')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
