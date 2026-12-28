#!/usr/bin/env python3
"""Changes compiled functions one line at a time and asks `nurl-cert tv` about each.

    mutate.py NURL_CERT PROGRAM.ll PROGRAM.core FUNCTIONS [--lines RE] [--known FILE]

FUNCTIONS and RE are regular expressions: which functions to change, and which of their
lines (all of them if left out). A line is deleted, doubled, given another number, another
register of the same type or another destructor to call, or its branch is swapped or taken
always. A change `tv` still calls `validated` is printed with its registers' numbers left
out: it means the same as the line it stands for, or `tv` does not see what it breaks.
With --known, only those that FILE does not list are printed, and the exit status is 1 if
there are any. Only functions that are `validated` unchanged are changed.
"""
import argparse, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

REG = r'%[\w.]+'
TYPE = r'((?:%[\w.]+|i\d+|ptr|\{[^{}]*\})\**)'
USE = r'(?=[,)\s]|$)'


def functions(lines, pat):
    i = 0
    while i < len(lines):
        m = re.match(r'define .*?@([\w.$]+|"[^"]+")\(', lines[i])
        if m:
            j = i
            while lines[j] != '}':
                j += 1
            if re.search(pat, m[1].strip('"')):
                yield m[1].strip('"'), i, j
            i = j
        i += 1


def mutants(lines, f, a, b, only, dtors):
    for k in range(a + 1, b):
        l, t = lines[k], lines[k].strip()
        if not t or t[0] == ';' or re.match(r'[\w.]+:', l) or not re.search(only, l):
            continue
        defines = ' = ' in t
        if not defines and not t.startswith(('br', 'ret', 'unreachable')):
            yield k, None, 'del'
            if not t.startswith('store'):  # (stored twice is stored once)
                yield k, l + '\n' + l, 'dup'
        m = re.match(r'(\s*br i1 [^,]+), (label %[\w.]+), (label %[\w.]+)', l)
        if m:
            yield k, f'{m[1]}, {m[3]}, {m[2]}', 'swap'
            yield k, '  br ' + m[2], 'first'
            yield k, '  br ' + m[3], 'second'
        for m in re.finditer(r'(?<![\w.%@])(\d+)(?![\w.*])', l):
            for d in (1, -1):
                if int(m[1]) + d >= 0:
                    yield k, l[:m.start()] + str(int(m[1]) + d) + l[m.end():], 'number'
        for m in re.finditer(TYPE + ' (' + REG + ')' + USE, l):
            if defines and m.start(2) < l.index(' = '):
                continue
            seen = {m[2]}
            for q in range(a, k + 1):
                for o in re.finditer(re.escape(m[1]) + ' (' + REG + ')' + USE, lines[q]):
                    if o[1] not in seen:
                        seen.add(o[1])
                        yield k, l[:m.start(2)] + o[1] + l[m.end(2):], 'register'
        for x, y in (('icmp eq', 'icmp ne'), ('icmp ne', 'icmp eq')):
            if x in l:
                yield k, l.replace(x, y), 'test'
        m = re.search(r'call void @([\w.$]+)\((.*)\)', l)
        if m:
            sig = re.sub(REG + USE, '%', m[2])
            for o, s in dtors.items():
                if o != m[1] and s == sig:
                    yield k, l.replace('@' + m[1] + '(', '@' + o + '('), 'callee'


def main():
    p = argparse.ArgumentParser()
    p.add_argument('cert'), p.add_argument('ll'), p.add_argument('core'), p.add_argument('fns')
    p.add_argument('--lines', default=''), p.add_argument('--known')
    o = p.parse_args()
    lines = open(o.ll, errors='replace').read().split('\n')
    # the destructors called somewhere, each with the types it is called with
    dtors = {}
    for l in lines:
        m = re.search(r'call void @([\w.$]*drop[\w.$]*)\((.*)\)', l)
        if m:
            dtors[m[1]] = re.sub(REG + USE, '%', m[2])

    with tempfile.TemporaryDirectory() as tmp:
        def ok(path, f):
            r = subprocess.run([o.cert, 'tv', path, '--sums', o.core, '--fn', f, '--journal'],
                               capture_output=True, text=True).stdout
            return 'validated 1' in r

        def ask(q):
            n, (f, k, new, _) = q
            path = f'{tmp}/{n}.ll'
            x = lines[:k] + ([] if new is None else [new]) + lines[k + 1:]
            open(path, 'w').write('\n'.join(x))
            r = ok(path, f)
            os.unlink(path)
            return r

        todo = [(f, *m) for f, a, b in functions(lines, o.fns) if ok(o.ll, f)
                for m in mutants(lines, f, a, b, o.lines, dtors)]
        with ThreadPoolExecutor(os.cpu_count()) as ex:
            left = [q for q, r in zip(todo, ex.map(ask, enumerate(todo))) if r]

    if not todo:
        sys.exit('mutate.py: nothing to change')
    plain = lambda s: re.sub(r'%([a-z]+)\d+\b', r'%\1', s.strip().replace('\n', ' / '))
    # (which of the function's lines of that text: `#2`, the second)
    nth = {}
    for f, a, b in functions(lines, o.fns):
        seen = {}
        for k in range(a, b):
            t = plain(lines[k])
            seen[t] = seen.get(t, 0) + 1
            nth[f, k] = f' #{seen[t]}' if seen[t] > 1 else ''
    out = sorted({f'{why} {f}{nth[f, k]} | {plain(lines[k])} => {plain(new or "")}'.rstrip() for f, k, new, why in left})
    known = set()
    if o.known:
        known = {l.rstrip('\n') for l in open(o.known) if l.strip() and l[0] != '#'}
    new = [s for s in out if s not in known]
    for s in new:
        print(s)
    print(f'{len(todo)} changes, {len(todo) - len(left)} refused, {len(new)} not known', file=sys.stderr)
    sys.exit(1 if o.known and new else 0)


main()
