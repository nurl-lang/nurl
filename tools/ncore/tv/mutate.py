#!/usr/bin/env python3
"""Changes compiled functions one line at a time and asks `nurl-cert tv` about each.

    mutate.py NURL_CERT PROGRAM.ll PROGRAM.core FUNCTIONS [--lines RE] [--known FILE [--of NAME]]

FUNCTIONS and RE are regular expressions: which functions to change, and which of their
lines (all of them if left out). A line is deleted, doubled, given another number, another
register of the same type or another destructor to call, or its branch is swapped or taken
always. A change `tv` still calls `validated` is printed, its registers numbered as they
come in the function: it means the same as the line it stands for, or `tv` does not see
what it breaks. With --known, only those that FILE does not list are printed, and those it
lists of these functions that are refused; the exit status is 1 if there are any. Only functions that are `validated` unchanged are changed.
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
    p.add_argument('--of', default='', help="the program's file name: FILE's lines `NAME: …` are of that program alone")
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
            r = subprocess.run([o.cert, 'tv', path, '--sums', o.core, '--core', o.core, '--fn', f, '--journal'],
                               capture_output=True, text=True).stdout
            m = re.search(r'^validated (\d+), unsupported (\d+), mismatch (\d+)', r, re.M)
            if not m:
                sys.exit(f'mutate.py: no answer about {f}')
            # (more than one: a `simd` function's tiers)
            return int(m[1]) > 0 and m[2] == m[3] == '0'

        def ask(q):
            n, (f, k, new, _) = q
            path = f'{tmp}/{n}.ll'
            x = lines[:k] + ([] if new is None else [new]) + lines[k + 1:]
            open(path, 'w').write('\n'.join(x))
            r = ok(path, f)
            os.unlink(path)
            return r

        tried = {f for f, a, b in functions(lines, o.fns) if ok(o.ll, f)}
        todo = [(f, *m) for f, a, b in functions(lines, o.fns) if f in tried
                for m in mutants(lines, f, a, b, o.lines, dtors)]
        with ThreadPoolExecutor(os.cpu_count()) as ex:
            left = [q for q, r in zip(todo, ex.map(ask, enumerate(todo))) if r]

    if not todo:
        sys.exit('mutate.py: nothing to change')
    # a register by its place among the function's own, so that the list outlives a change
    # of the compiler's that numbers them otherwise
    regs = {}

    def plain(f, s):
        def nm(m):
            own = regs[f].setdefault(m[1], {})
            return f'%{m[1]}{own.setdefault(m[2], len(own) + 1)}'
        return re.sub(r'%([a-z]+)(\d+)\b', nm, s.strip().replace('\n', ' / '))

    # (which of the function's lines of that text: `#2`, the second)
    nth = {}
    for f, a, b in functions(lines, o.fns):
        seen, regs[f] = {}, {}
        for k in range(a, b):
            t = plain(f, lines[k])
            seen[t] = seen.get(t, 0) + 1
            nth[f, k] = f' #{seen[t]}' if seen[t] > 1 else ''
    out = sorted({f'{why} {f}{nth[f, k]} | {plain(f, lines[k])} => {plain(f, new or "")}'.rstrip() for f, k, new, why in left})
    known = set()
    if o.known:
        for l in open(o.known):
            if not l.strip() or l[0] == '#':
                continue
            # (`p.nu: …` is of the program p.nu alone: another may have a type of that name)
            m = re.match(r'(\S+\.nu): (.*)', l)
            if m and not o.of:
                sys.exit(f'mutate.py: {o.known} has lines of one program alone: name yours with --of')
            if not m or m[1] == o.of:
                known.add(m[2] if m else l.rstrip('\n'))
    new = [s for s in out if s not in known]
    # (one listed that is refused now is no longer one)
    # (of the lines asked for: a function's text is its own, registers renamed)
    asked = {(f + nth[f, k], plain(f, lines[k])) for f, a, b in functions(lines, o.fns) for k in range(a, b)
             if f in tried and re.search(o.lines, lines[k])}
    gone = sorted(s for s in known - set(out)
                  if (s.split(' | ')[0].split(' ', 1)[1], s.split(' | ')[1].split(' => ')[0].removesuffix(' =>')) in asked)
    for s in new:
        print(s)
    for s in gone:
        print('refused now:', s)
    print(f'{len(todo)} changes, {len(todo) - len(left)} refused, {len(new)} not known', file=sys.stderr)
    sys.exit(1 if o.known and (new or gone) else 0)


main()
