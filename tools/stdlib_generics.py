#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""tools/stdlib_generics.py - every generic function of the standard library
compiles, used or not. (tools/stdlib_eager.sh does the others.)

nurlc keeps a generic function's body as a template, and checks it where a
program instantiates it, so one no test instantiates can be broken for as
long as nobody does. This calls each public one through a wrapper of its own
signature, `@ w ( Vec String ) v i k → … { ^ ( f [String] v k ) }`, at a
plain type (i), an owning one (String) and one that has a `% Drop` of its own
and so no copy; and each module nurlc writes must pass LLVM's verifier
(llvm-as), which clang does not run.

A generic that cannot take a type with no copy is refused, and
tools/stdlib_no_copy.txt lists those that are, one name a line: a new
refusal is a finding, and so is a line that is no longer true (--update
writes the list). One that fills its value with zero bytes (`rc_zero`) is
right to refuse any type with a handle in it.

usage: stdlib_generics.py [--nurlc BIN] [--jobs N] [--update] [MODULE…]
"""
import argparse
import concurrent.futures as cf
import glob
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIST = os.path.join(ROOT, 'tools', 'stdlib_no_copy.txt')
TYPES = {'i': 'i', 'String': 'String', 'no copy': 'NoCopy'}
HEAD = '$ `stdlib/core/string.nu`\n: NoCopy { i n }\n% Drop NoCopy { @ drop NoCopy h → v {} }\n'


def generics(src):
    """(name, type parameters, parameters, result) of each public generic function"""
    src = re.sub(r'//[^\n]*', '', src)
    for m in re.finditer(r'^(?:inline )?@ ([a-z][A-Za-z0-9_]*) \[([^\]]*)\] ([^{]*?)→ ([^\n{]*?)\{', src, re.M):
        yield m.group(1), m.group(2), ' '.join(m.group(3).split()), m.group(4).strip()


def words(s):
    """the blank-separated words of `s`, a bracketed group one word"""
    out, depth, cur = [], 0, ''
    for ch in s:
        depth += (ch in '([') - (ch in ')]')
        if ch == ' ' and depth == 0:
            out, cur = out + [cur] * bool(cur), ''
        else:
            cur += ch
    return out + [cur] * bool(cur)


def parameters(s):
    """[(mode, type, name)] of a parameter list"""
    def takes(w):   # how many types follow this word to make one
        return 2 if w == '!' else 1 if re.fullmatch(r'[?*]+', w) or w == '[' or re.fullmatch(r'!\S+', w) else 0
    ws, out, i = words(s), [], 0
    while i < len(ws):
        mode = ''
        if ws[i] in ('sink', 'inout', 'in'):
            mode, i = ws[i] + ' ', i + 1
        ty, want, i = [ws[i]], takes(ws[i]), i + 1
        while want:
            ty.append(ws[i])
            want += takes(ws[i]) - 1
            i += 1
        out.append((mode, ' '.join(ty), ws[i]))
        i += 1
    return out


def wrappers(module):
    """(function, kind, program) for each generic function and type"""
    with open(os.path.join(ROOT, module), encoding='utf-8') as h:
        src = h.read()
    for name, gen, pars, ret in generics(src):
        gs = [re.sub(r':.*', '', g) for g in re.sub(r' *: *(\S+)', r':\1', gen).split()]
        ps = parameters(pars)
        for kind, ty in TYPES.items():
            def sub(s):
                return re.sub(r'\b(' + '|'.join(gs) + r')\b', ty, s)
            sig = ' '.join('%s%s %s' % (m, sub(t), n) for m, t, n in ps)
            call = '( %s [%s] %s )' % (name, ' '.join(ty for _ in gs), ' '.join(n for _, _, n in ps))
            body = '@ w %s → %s { %s%s }' % (sig, sub(ret), '' if ret == 'v' else '^ ', call)
            yield name, kind, body


class Checker:
    def __init__(self, nurlc, tmp):
        self.nurlc, self.tmp, self.n = nurlc, tmp, 0

    def compile(self, text, tag):
        """'' when the program compiles and LLVM accepts it, else (stage, message)"""
        base = os.path.join(self.tmp, re.sub(r'\W', '_', tag))
        with open(base + '.nu', 'w', encoding='utf-8') as h:
            h.write(text)
        with open(base + '.ll', 'wb') as out:
            try:
                p = subprocess.run([self.nurlc, '--no-dce', base + '.nu'], stdout=out, stderr=subprocess.PIPE,
                                   cwd=ROOT, timeout=300)
            except subprocess.TimeoutExpired:
                return 'crash', 'nurlc: no end after 300 s'
        err = p.stderr.decode('utf-8', 'replace')
        res = ''
        if p.returncode:
            m = re.search(r'error: (.*)', err)
            res = ('refused', m.group(1)) if m else ('crash', 'nurlc exit %d: %s' % (p.returncode, err[-200:].strip()))
        else:
            v = subprocess.run(['llvm-as', base + '.ll', '-o', os.devnull], capture_output=True)
            if v.returncode:
                res = 'invalid IR', v.stderr.decode('utf-8', 'replace').strip()[:300]
        for x in ('.nu', '.ll'):
            os.unlink(base + x)
        return res

    def generics(self, job):
        """the wrappers of one module at one type: together, or, when that is
        refused, one by one"""
        module, kind, ws = job
        text = '$ `%s`\n%s%s\n@ main → i { ^ 0 }\n' % (
            module, HEAD, '\n'.join(b.replace('@ w ', '@ w%d ' % i, 1) for i, (_, b) in enumerate(ws)))
        if len(ws) > 1 and not self.compile(text, '%s_%s' % (module, kind)):
            return [(module, n if kind != 'no copy' else n + ' no copy', '') for n, _ in ws]
        return [self.generic(module, n, kind, b) for n, b in ws]

    def generic(self, module, name, kind, body):
        head, tail = '$ `%s`\n%s' % (module, HEAD), body + '\n@ main → i { ^ 0 }\n'
        r = self.compile(head + tail, '%s_%s_%s' % (module, name, kind))
        # (a raw function is an unsafe one's to call)
        if r and r[0] == 'refused' and "only an 'unsafe' function" in r[1]:
            r = self.compile(head + 'unsafe ' + tail, '%s_%s_%s' % (module, name, kind))
        if r and r[0] == 'refused' and kind != 'i' and 'fills its value with zero bytes' in r[1]:
            r = ''
        return module, name if kind != 'no copy' else name + ' no copy', r


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--nurlc', default=os.path.join(ROOT, 'build', 'nurlc'))
    ap.add_argument('--jobs', type=int, default=os.cpu_count())
    ap.add_argument('--update', action='store_true')
    ap.add_argument('modules', nargs='*')
    a = ap.parse_args()
    if subprocess.run(['llvm-as', '--version'], capture_output=True).returncode:
        sys.exit('stdlib_generics: no llvm-as')
    mods = a.modules or sorted(os.path.relpath(p, ROOT) for d in ('core', 'std', 'ext', 'net')
                               for p in glob.glob(os.path.join(ROOT, 'stdlib', d, '*.nu')))
    jobs = {}
    for m in mods:
        for n, k, b in wrappers(m):
            jobs.setdefault((m, k), []).append((n, b))
    count = sum(len(ws) for ws in jobs.values())
    jobs = sorted(((m, k, ws) for (m, k), ws in jobs.items()), key=lambda j: -len(j[2]))
    with tempfile.TemporaryDirectory(prefix='stdgen.') as tmp, cf.ThreadPoolExecutor(a.jobs) as ex:
        c = Checker(a.nurlc, tmp)
        res = [x for r in ex.map(c.generics, jobs) for x in r]
    bad, nocopy = 0, set()
    for module, name, r in res:
        if name.endswith(' no copy'):
            if r and r[0] == 'refused':
                nocopy.add(name[:-8])
                continue
        if r:
            bad += 1
            print('%s %s: %s: %s' % (module, name, *r))
    known = set()
    if os.path.exists(LIST):
        with open(LIST, encoding='utf-8') as h:
            known = {l.strip() for l in h if l.strip() and not l.startswith('#')}
    if a.update:
        with open(LIST, 'w', encoding='utf-8') as h:
            h.write('# Generic library functions that refuse a type with no copy (a `% Drop` of its\n'
                    '# own). Written by tools/stdlib_generics.py --update.\n')
            h.writelines(n + '\n' for n in sorted(nocopy))
    elif not a.modules:
        for n in sorted(nocopy - known):
            bad += 1
            print('%s: refuses a type with no copy now (tools/stdlib_no_copy.txt)' % n)
        for n in sorted(known - nocopy):
            bad += 1
            print('%s: takes a type with no copy now; its line goes (--update)' % n)
    print('stdlib_generics: %d generic function(s) at %d types, %d refuse one with no copy: %s'
          % (count // len(TYPES), len(TYPES), len(nocopy), '%d problem(s)' % bad if bad else 'ok'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
