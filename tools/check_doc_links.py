#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Every relative link in the repository's Markdown resolves.

Checks each inline link and image `[text](target "title")`, each link
reference definition `[label]: target` and each `<a href="target">` in
tracked *.md files (webdocs .mdx pages too) whose target is relative: the
file or directory must exist, and a `#fragment` into a Markdown file must
name one of its headings (ATX or Setext, GitHub's slug rules, duplicates
numbered) or an explicit `<a id=…>` / `{#id}` anchor. Fenced code blocks
and code spans (also across lines) are skipped. External links (a scheme,
`//`, `mailto:`) and site-absolute webdocs routes (`/docs/...`) are not
checked. An MDX page may link a sibling page by its route, without the
extension. Targets are percent-decoded after the path, query and fragment
are split.

Usage:
  tools/check_doc_links.py            # all tracked Markdown
  tools/check_doc_links.py FILE...    # only these files (paths from the
                                      # current directory)
Exit 0 when every link resolves; 1 when a link is broken or a FILE cannot
be read (each listed as file:line).
"""
import os
import re
import subprocess
import sys
import unicodedata
from urllib.parse import unquote

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FENCE_OPEN = re.compile(r'^ {0,3}(`{3,}|~{3,})(.*)$')
FENCE_CLOSE = re.compile(r'^ {0,3}(`{3,}|~{3,})[ \t]*$')
ATX = re.compile(r'^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$')
SETEXT = re.compile(r'^ {0,3}(=+|-+)[ \t]*$')
HREF = re.compile(r'<a\s[^>]*href="([^"]+)"', re.I)
ANCHOR = re.compile(r'<a\s[^>]*(?:id|name)="([^"]+)"', re.I)
REFDEF = re.compile(r'''^ {0,3}\[[^\]]+\]:[ \t]*(<[^>]*>|\S+)'''
                    r'''(?:[ \t]+("[^"]*"|'[^']*'|\([^)]*\)))?[ \t]*$''')
EXPLICIT_ID = re.compile(r'[ \t]*\{#([^}]+)\}[ \t]*$')
CODE_SPAN = re.compile(r'(`+)((?:(?!\n[ \t]*\n).)+?)(?<!`)\1(?!`)', re.S)


def tracked_markdown():
    out = subprocess.run(['git', 'ls-files', '-z', '--', '*.md', '*.mdx'], cwd=ROOT,
                         capture_output=True, check=True).stdout.decode('utf-8')
    return [p for p in out.split('\0') if p and '/node_modules/' not in p]


def blank_fences(lines):
    """Lines with every fenced code block (fences included) blanked."""
    out = []
    fence = None
    for line in lines:
        if fence is None:
            m = FENCE_OPEN.match(line)
            if m and not (m.group(1)[0] == '`' and '`' in m.group(2)):
                fence = m.group(1)
                out.append('')
                continue
            out.append(line)
        else:
            m = FENCE_CLOSE.match(line)
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence):
                fence = None
            out.append('')
    return out


def blank_code_spans(text):
    """Code spans replaced by spaces; newlines kept, so line numbers hold."""
    return CODE_SPAN.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)), text)


def prose_lines(lines):
    return blank_code_spans('\n'.join(blank_fences(lines))).split('\n')


def strip_emphasis(text):
    """Heading text as GitHub slugs it: markup removed, code-span text kept."""
    parts = re.split(r'(`+[^`]*`+)', text)
    out = []
    for i, part in enumerate(parts):
        if i % 2:
            out.append(part.strip('`'))
            continue
        part = re.sub(r'<[^>]+>', '', part)
        part = re.sub(r'!?\[([^\]]*)\]\([^)]*\)', r'\1', part)
        part = re.sub(r'(?<![\w\\])[*_]+|[*_]+(?![\w])', '', part)
        part = part.replace('~~', '')
        out.append(part)
    return ''.join(out)


def slugify(text):
    text = unicodedata.normalize('NFC', strip_emphasis(text)).strip().lower()
    out = []
    for ch in text:
        cat = unicodedata.category(ch)
        if ch == ' ':
            out.append('-')
        elif ch in '-_' or cat[0] in 'LNM':
            out.append(ch)
    return ''.join(out)


_anchor_cache = {}


def anchors_of(path):
    if path in _anchor_cache:
        return _anchor_cache[path]
    found = set()
    try:
        with open(path, encoding='utf-8') as f:
            raw = f.read().splitlines()
    except (OSError, UnicodeDecodeError):
        _anchor_cache[path] = found
        return found
    fenced = blank_fences(raw)
    prose = blank_code_spans('\n'.join(fenced)).split('\n')
    titles = []
    for i, line in enumerate(fenced):
        m = ATX.match(line)
        if m:
            titles.append(m.group(2) or '')
            continue
        if (i > 0 and SETEXT.match(line) and fenced[i - 1].strip()
                and not ATX.match(fenced[i - 1])
                and not re.match(r'^ {0,3}([>|*+-]|\d+[.)]|<)', fenced[i - 1])
                and not SETEXT.match(fenced[i - 1])):
            titles.append(fenced[i - 1].strip())
    for line in prose:
        found.update(ANCHOR.findall(line))
    for title in titles:
        e = EXPLICIT_ID.search(title)
        if e:
            found.add(e.group(1))
            title = EXPLICIT_ID.sub('', title)
        base = slugify(title)
        cand, n = base, 0
        while cand in found:
            n += 1
            cand = f'{base}-{n}'
        found.add(cand)
    _anchor_cache[path] = found
    return found


def _skip_ws(text, k):
    while k < len(text) and text[k] in ' \t':
        k += 1
    return k


def _open_bracket(text, j):
    """Index of the `[` that the `]` at j closes, or -1."""
    depth = 0
    for i in range(j, -1, -1):
        c = text[i]
        if i > 0 and text[i - 1] == '\\':
            continue
        if c == ']':
            depth += 1
        elif c == '[':
            depth -= 1
            if depth == 0:
                return i
    return -1


def _destination(text, k):
    """(destination, index after it) at k, or (None, k)."""
    if k < len(text) and text[k] == '<':
        end = text.find('>', k + 1)
        if end < 0 or '\n' in text[k:end]:
            return None, k
        return text[k + 1:end], end + 1
    depth, start = 0, k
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
    if depth:
        return None, start
    return text[start:k], k


def _title(text, k):
    """Index after an optional link title at k, or -1 when malformed."""
    if k >= len(text) or text[k] not in '"\'(':
        return k
    close = ')' if text[k] == '(' else text[k]
    i = k + 1
    while i < len(text):
        if text[i] == '\\':
            i += 2
            continue
        if text[i] == close:
            return i + 1
        i += 1
    return -1


def inline_targets(text):
    """Destinations of the complete inline links and images in one line."""
    out = []
    i = 0
    while True:
        j = text.find('](', i)
        if j < 0:
            return out
        i = j + 2
        if _open_bracket(text, j) < 0:
            continue
        k = _skip_ws(text, j + 2)
        dest, k2 = _destination(text, k)
        if dest is None:
            continue
        k3 = _skip_ws(text, k2)
        if k3 > k2:
            k3 = _skip_ws(text, _title(text, k3)) if _title(text, k3) >= 0 else -1
        if k3 < 0 or k3 >= len(text) or text[k3] != ')':
            continue
        if dest:
            out.append(dest)
        i = k3 + 1


def check_target(src, target):
    if re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target) or target.startswith('//'):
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
            with open(os.path.join(ROOT, src), encoding='utf-8') as f:
                lines = f.read().splitlines()
        except (OSError, UnicodeDecodeError) as e:
            print(f'{src}: cannot read: {e}')
            bad += 1
            continue
        for n, text in enumerate(prose_lines(lines), 1):
            targets = inline_targets(text) + HREF.findall(text)
            m = REFDEF.match(text)
            if m:
                targets.append(m.group(1).strip('<>'))
            for t in targets:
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
