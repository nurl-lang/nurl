#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Dual-licensed under MIT (LICENSE-MIT) or Apache-2.0 (LICENSE-APACHE) at your option.
"""Two compilers, the same random programs about who owns and who borrows: do
they say the same?

A change to the ownership engine that is meant to change no verdict (a faster
walk, a fact found once, a merge of two such) has no expected output to be held
to but the compiler it started from. This writes typed programs - every name is
bound, every argument has its parameter's type - so that what is refused in them
is mostly refused by the engine: Strings, Vecs, slices, structs that hold views,
options, an enum, an Rc, a struct whose destructor reads a view it holds, closures
and functions handed one, loops, `;` blocks, ways out in the middle,
`inout` and `sink` parameters, functions that call one another. Each is compiled
by this checkout's compiler and by another, and the two are compared: exit
status, every message, the IR.

  verdict  one refuses what the other takes, or refuses it elsewhere or by
           another rule, or the IR differs;
  crash    one of the two, or both, end in another way than taken or refused;
  words    the same findings, but one names another end of a borrow that ends
           in more than one place: `ended at line N — …`. Not a failure.

    python3 tools/fuzz/owndiff.py --base origin/main           # 4 000 programs
    python3 tools/fuzz/owndiff.py --with other/build/nurlc --n 20000 --seed 7
    python3 tools/fuzz/owndiff.py --show 7.12                  # that program

The same seed makes the same programs. One that differs or crashes is kept in --out.
Exit 1 where a verdict differs or a compiler crashes. Whether the other compiler
can compile this checkout's library is for the caller to know: it is given the
same one.
"""
import argparse
import collections
import concurrent.futures as cf
import hashlib
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ownmatrix import ROOT, base_root  # noqa: E402

HEAD = '''$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: K { ( Slice String ) a s b String c ( Vec String ) v }
: W { K k String d }
: H { s p ( Vec s ) q ( Slice s ) r }
: | E { EN ES String EV s EK K }
: D { s t i n }
% Drop D { @ drop sink D d → v { ( nurl_println . d t ) } }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }
@ dv String s → D { ^ @ D { ( string_data s ) 1 } }
@ dp inout D d String s → v { = . d t ( string_data s ) }
@ mv i n → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk n ) ) ( vec_push [String] v ( mk + n 1 ) ) ^ v }

'''
# a letter for each type; a type's fields that a program reaches into
TYPE = {'S': 'String', 't': 's', 'V': '( Vec String )', 'L': '( Slice String )', 'K': 'K', 'W': 'W', 'H': 'H',
        'Q': '( Vec s )', 'M': '( Vec K )', 'O': '?String', 'P': '?s', 'E': 'E', 'R': '( Rc String )', 'C': '( @ v )', 'G': '( @ s )',
        'X': '( @ v inout K )', 'D': 'D', 'Y': '( Vec D )'}
FIELDS = {'D': [('t', 't')], 'K': [('a', 'L'), ('b', 't'), ('c', 'S'), ('v', 'V')], 'W': [('k', 'K'), ('d', 'S')], 'H': [('p', 't'), ('q', 'Q')]}
ELEMENT = [('V', 'S'), ('Q', 't'), ('M', 'K'), ('Y', 'D')]
# a value of a type that needs no other: N is a number
PLAIN = {'S': '( mk N )', 't': '`lit`', 'V': '( mv N )', 'Q': '( vec_new [s] )', 'M': '( vec_new [K] )',
         'L': '( slice_from_vec [String] ( mv N ) )', 'K': '@ K { ( slice_from_vec [String] ( mv N ) ) `lit` ( mk N ) ( mv N ) }',
         'W': '@ W { @ K { ( slice_from_vec [String] ( mv N ) ) `lit` ( mk N ) ( mv N ) } ( mk N ) }',
         'H': '@ H { `lit` ( vec_new [s] ) ( slice_from_vec [s] ( vec_new [s] ) ) }', 'O': '@ ?String { F }', 'P': '@ ?s { F }',
         'E': '@ E { EN }', 'R': '( rc_new [String] ( mk N ) )', 'C': '\\ → v { }', 'G': '\\ → s { ^ `c` }',
         'X': '\\ inout K q → v { }', 'D': '@ D { `lit` N }', 'Y': '( vec_new [D] )'}
# …and ones made of others: <S> is any value of type S, I an index
MADE = {'S': ['( mk N )'] * 2 + ['( vec_at [String] <V> I )', '( slice_at [String] <L> I )'] * 2 + ['( string_from <t> )', '( rc_get [String] <R> )'],
        't': ['( string_data <S> )'] * 4 + ['`lit`', '( vec_at [s] <Q> I )', '( nurl_str_cat <t> `z` )'],
        'V': ['( mv N )'], 'Q': ['( vec_new [s] )'], 'M': ['( vec_new [K] )'],
        'L': ['( slice_from_vec [String] <V> )', '( slice_prefix [String] <L> 1 )'],
        'K': ['@ K { <L> <t> <S> <V> }'] * 2 + ['( vec_at [K] <M> I )'], 'W': ['@ W { <K> <S> }'],
        'H': ['@ H { <t> <Q> ( slice_from_vec [s] <Q> ) }'],
        'O': ['@ ?String { T <S> }', '@ ?String { F }', '( vec_pop [String] <V> )', '( vec_get [String] <V> I )'],
        'P': ['@ ?s { T <t> }', '@ ?s { F }'], 'E': ['@ E { ES <S> }', '@ E { EV <t> }', '@ E { EK <K> }', '@ E { EN }'],
        'R': ['( rc_new [String] <S> )'], 'D': ['@ D { <t> N }', '( dv <S> )'] * 2 + ['( vec_at [D] <Y> I )'], 'Y': ['( vec_new [D] )']}
LET = 'SSStttVVLLKKKWHQMOPERCGXDDY'
PARAM = 'SSttVVLLKKKKWHQMECGXXDD'
RESULT = 'vvvvvStVLKtSD'
STATEMENT = (['let'] * 9 + ['set'] * 6 + ['field'] * 4 + ['push'] * 5 + ['put'] * 4 + ['call'] * 7 + ['print'] * 5 + ['if'] * 3 + ['loop'] * 2
             + ['each', 'defer', 'option', 'enum', 'run', 'run', 'run', 'clear', 'return', 'return', 'leave', 'late', 'late'])


class Program:
    """One program: functions that may call those before them."""

    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.names = 0
        self.closures = 0  # how many closures what is being written is in
        self.fns = []
        self.result = None
        self.text = HEAD + '\n'.join(self.function(k) for k in range(functions)) + '\n@ main → i { ^ 0 }\n'

    def name(self, p='x'):
        self.names += 1
        return f'{p}{self.names}'

    def reach(self, env, t):
        """What names and fields of `env` have type `t`."""
        out = []
        for n, (ty, _) in env.items():
            if ty == t:
                out.append(n)
            for f, ft in FIELDS.get(ty, ()):
                if ft == t:
                    out.append(f'. {n} {f}')
                out += [f'. . {n} {f} {g}' for g, gt in FIELDS.get(ft, ()) if gt == t]
        return out

    def value(self, env, t, d=2):
        """An expression of type `t`, at most `d` made of others."""
        r = self.r
        there = self.reach(env, t)
        if there and r.random() < (0.55 if d > 0 else 0.9):
            return r.choice(there)
        if d <= 0 or t in 'CGX' and self.closures > 1:
            return self.fill(env, PLAIN[t], 0)
        fns = [f for f in self.fns if f[2] == t]
        if fns and r.random() < 0.4:
            return self.call(env, r.choice(fns), d - 1)
        if d > 1 and t in 'StKLV' and r.random() < 0.08:
            return self.fill(env, f'? > ( nurl_argc ) I <{t}> <{t}>', d)
        if t in 'CGX':
            inner, q = dict(env), self.name('q')
            if t == 'X':
                inner[q] = ('K', True)
            around, self.result = self.result, 't' if t == 'G' else 'v'
            self.closures += 1
            body = ' '.join(self.statement(inner, 1, False) for _ in range(r.randrange(1, 3)))
            self.closures -= 1
            self.result = around
            return {'C': f'\\ → v {{ {body} }}', 'X': f'\\ inout K {q} → v {{ {body} }}'}.get(t) or f'\\ → s {{ {body} ^ {self.value(inner, "t", 1)} }}'
        run = [f'( {n} )' for n, v in env.items() if v[0] == 'G'] if t == 't' else []
        return self.fill(env, r.choice(MADE[t] + run), d)

    def fill(self, env, text, d):
        text = re.sub(r'\b[NI]\b', lambda m: str(self.r.randrange(9 if m.group(0) == 'N' else 2)), text)
        return re.sub(r'<(\w)>', lambda m: self.value(env, m.group(1), d - 1), text)

    def call(self, env, fn, d):
        name, params, result = fn
        args = []
        for t, mode in params:
            if mode == 'inout':
                places = [p for p in self.reach(env, t) if env[p.split()[p.count('.')]][1]]
                if not places:
                    return '( nurl_println `x` )' if result == 'v' else self.fill({}, PLAIN[result], 0)
                args.append(self.r.choice(places))
            else:
                args.append(self.value(env, t, d))
        return ' '.join(['(', name] + args + [')'])

    def block(self, env, d, loop):
        inner = dict(env)
        return ' '.join(self.statement(inner, d - 1, loop) for _ in range(self.r.randrange(1, 4)))

    def statement(self, env, d, loop):
        r = self.r
        kind = r.choice(STATEMENT)
        if kind == 'let':
            t, mut = r.choice(LET), r.random() < 0.33
            x, n = self.value(env, t), self.name()
            env[n] = (t, mut)
            return f': {"~ " if mut else ""}{TYPE[t]} {n} {x}'
        if kind == 'set':
            to = [n for n, v in env.items() if v[1]]
            if to:
                n = r.choice(to)
                return f'= {n} {self.value(env, env[n][0])}'
        if kind == 'field':
            to = [(n, v[0]) for n, v in env.items() if v[1] and v[0] in FIELDS]
            if to:
                n, t = r.choice(to)
                f, ft = r.choice(FIELDS[t])
                if ft in FIELDS and r.random() < 0.5:
                    g, gt = r.choice(FIELDS[ft])
                    return f'= . . {n} {f} {g} {self.value(env, gt)}'
                return f'= . {n} {f} {self.value(env, ft)}'
        if kind == 'push':
            t, e = r.choice(ELEMENT)
            return f'( vec_push [{TYPE[e]}] {self.value(env, t, 1)} {self.value(env, e)} )'
        if kind == 'put':
            if r.random() < 0.6:
                return f'( slice_put [String] {self.value(env, "L", 1)} {r.randrange(2)} {self.value(env, "S")} )'
            t, e = r.choice(ELEMENT)
            return f': b {self.name("b")} ( vec_set [{TYPE[e]}] {self.value(env, t, 1)} {r.randrange(2)} {self.value(env, e)} )'
        if kind == 'call' and self.fns:
            fn = r.choice(self.fns)
            x = self.call(env, fn, 2)
            if fn[2] == 'v':
                return x
            n = self.name()
            env[n] = (fn[2], False)
            return f': {TYPE[fn[2]]} {n} {x}'
        if kind == 'run':
            fs = [n for n, v in env.items() if v[0] in 'CX']
            to = [p for p in self.reach(env, 'K') if env[p.split()[p.count('.')]][1]]
            if fs:
                f = r.choice(fs)
                if env[f][0] == 'C':
                    return f'( {f} )'
                if to:
                    k = r.choice(to)
                    # (…then a part of it changes, half of the time: what the closure left there ends)
                    f2, t2 = r.choice([('c', 'S'), ('v', 'V')])
                    return f'( {f} {k} )' + (f' = . {k} {f2} {self.value(env, t2, 1)}' if ' ' not in k and r.random() < 0.5 else '')
        if kind == 'clear':
            return f'( vec_clear [String] {self.value(env, "V", 1)} )'
        if kind == 'late':
            # (what a destructor reads, declared before what it is a view of; a
            # closure or a Vec may hold it, and what it views may be let go)
            d, o, hold = self.name(), self.name(), r.random() < 0.3
            env[d], env[o] = ('Y' if hold else 'D', True), ('S', r.random() < 0.3)
            give = f'( vec_push [D] {d} ( dv {o} ) )' if hold else r.choice([f'= {d} ( dv {o} )', f'( dp {d} {o} )', f'= . {d} t ( string_data {o} )'])
            made = '( vec_new [D] )' if hold else '@ D { `lit` 1 }'
            back = r.choice(['', '', f' = . {d} t `lit`']) if not hold else ''
            return f': ~ {TYPE[env[d][0]]} {d} {made} : {"~ " if env[o][1] else ""}String {o} ( mk 1 ) {give}{back}'
        if kind == 'leave' and loop:
            return f'? > ( nurl_argc ) 1 {{ {r.choice(["break", "continue"])} }} {{ }}'
        if kind == 'return':
            return f'? > ( nurl_argc ) 2 {{ ^ {"v" if self.result == "v" else self.value(env, self.result, 1)} }} {{ }}'
        if d > 0:
            if kind == 'if':
                then = self.block(env, d, loop)
                other = self.block(env, d, loop) if r.random() < 0.5 else ''
                return f'? > ( nurl_argc ) {r.randrange(4)} {{ {then} }} {{ {other} }}'
            if kind == 'loop':
                n = self.name('n')
                return f': ~ i {n} 0 ~ < {n} 3 {{ = {n} + {n} 1 {self.block(env, d, True)} }}'
            if kind == 'each':
                n, over = self.name(), self.reach(env, 'V') + self.reach(env, 'L')
                return f'~ {n} {r.choice(over or ["( mv 4 )"])} {{ {self.block({**env, n: ("S", False)}, d, True)} }}'
            if kind == 'defer':
                return f'; {{ ( nurl_println {self.value(env, "t", 1)} ) }}'
            if kind == 'option':
                t, e = r.choice([('O', 'S'), ('P', 't')])
                n = self.name()
                some = self.block({**env, n: (e, False)}, d, loop)
                return f'?? {self.value(env, t, 1)} {{ T {n} → {{ {some} }} F → {{ {self.block(env, d, loop)} }} }}'
            if kind == 'enum':
                arms = ''
                for variant, t in (('ES', 'S'), ('EV', 't'), ('EK', 'K')):
                    n = self.name()
                    arms += f' {variant} {n} → {{ {self.block({**env, n: (t, False)}, d, loop)} }}'
                return f'?? {self.value(env, "E", 1)} {{ EN → {{ }}{arms} }}'
        return f'( nurl_println {self.value(env, "t")} )'

    def function(self, k):
        r = self.r
        self.result = r.choice(RESULT)
        params = [(t, '' if t in 'CGX' else r.choice(['', '', '', 'inout', 'inout', 'sink'])) for t in r.choices(PARAM, k=r.randrange(4))]
        if r.random() < 0.2:
            # (a closure and what it may leave a view in: a rule of its own)
            params = [('X', ''), ('K', 'inout')] + params[:1]
        env, sig = {}, ''
        for t, mode in params:
            n = self.name('p')
            env[n] = (t, mode == 'inout')
            sig += f'{mode} {TYPE[t]} {n} '.lstrip()
        body = [self.statement(env, 2, False) for _ in range(r.randrange(1, 9))]
        if self.result != 'v':
            body.append(f'^ {self.value(env, self.result)}')
        self.fns = self.fns[-8:] + [(f'f{k}', params, self.result)]
        lines = '\n    '.join(body)
        return f'@ f{k} {sig}→ {TYPE.get(self.result, "v")} {{\n    {lines}\n}}\n'


def source(seed, i):
    """Program `i` of `seed`. One function is often taken, and so has IR to
    compare; of many that call one another nearly every one is refused, for
    more than one thing."""
    return Program(f'{seed}.{i}', (1, 6, 2, 1, 12, 1)[i % 6]).text


def say(compiler, path):
    # (`main` calls none of the functions: with the dead ones left out there would
    # be no IR of theirs to compare)
    try:
        p = subprocess.run([compiler, '--no-dce', path], cwd=ROOT, capture_output=True, timeout=60, env=dict(os.environ, NURL_STDLIB=ROOT))
    except subprocess.TimeoutExpired:
        return 'timeout', '', b''
    return p.returncode, hashlib.sha256(p.stdout).hexdigest(), p.stderr


def findings(err):
    """The messages without which end of a borrow they name."""
    return re.sub(rb'( ended at line )\d+( \xe2\x80\x94 [^\n]*)?', rb'\1', err)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    other = ap.add_mutually_exclusive_group(required=True)
    other.add_argument('--base', metavar='REF', help='the compiler of this commit, built here')
    other.add_argument('--with', dest='other', metavar='NURLC', help='this compiler')
    other.add_argument('--show', metavar='SEED.I', help='print that program')
    ap.add_argument('--n', type=int, default=4000)
    ap.add_argument('--seed', default='1')
    ap.add_argument('--jobs', type=int, default=os.cpu_count())
    ap.add_argument('--out', default=os.path.join(ROOT, 'build', 'owndiff'))
    a = ap.parse_args()
    if a.n < 1:
        ap.error('--n: at least one program')
    if a.show:
        seed, _, i = a.show.rpartition('.')
        print(source(seed, int(i)), end='')
        return 0
    mine = os.path.abspath(os.environ.get('NURLC', os.path.join(ROOT, 'build', 'nurlc')))
    a.out = os.path.abspath(a.out)
    os.makedirs(a.out, exist_ok=True)
    count = collections.Counter()
    with tempfile.TemporaryDirectory() as tmp:
        try:
            theirs = os.path.abspath(a.other) if a.other else os.path.join(base_root(a.base, tmp), 'build', 'nurlc')
            # (copies: a build may put another compiler in the place of either meanwhile)
            theirs = shutil.copy2(theirs, os.path.join(tmp, 'theirs'))
            mine = shutil.copy2(mine, os.path.join(tmp, 'mine'))

            def one(i):
                path = os.path.join(tmp, f'{a.seed}.{i}.nu')
                with open(path, 'w', encoding='utf-8') as f:
                    f.write(source(a.seed, i))
                x, y = say(theirs, path), say(mine, path)
                found = x[2].count(b': error: ')
                if {x[0], y[0]} - {0, 1}:
                    how = 'crash'
                elif x == y:
                    how = 'same'
                else:
                    how = 'words' if x[:2] == y[:2] and findings(x[2]) == findings(y[2]) else 'verdict'
                if how == 'same':
                    os.unlink(path)
                else:
                    path = shutil.move(path, os.path.join(a.out, os.path.basename(path)))
                return how, x[0], found, path
            with cf.ThreadPoolExecutor(a.jobs) as ex:
                for how, code, found, path in ex.map(one, range(a.n)):
                    count[how] += 1
                    count['findings'] += found
                    count['taken'] += code == 0
                    if how in ('verdict', 'crash'):
                        print(f'{how}: {path}')
        finally:
            if a.base:
                subprocess.run(['git', '-C', ROOT, 'worktree', 'remove', '--force', os.path.join(tmp, 'base')], stderr=subprocess.DEVNULL)
    print(f'owndiff: {a.n} programs (seed {a.seed}), {count["taken"]} taken, {count["findings"]} findings in the others: '
          f'{count["verdict"]} with another verdict, {count["words"]} with other words, {count["crash"]} that crash a compiler or run out of time')
    return 1 if count['verdict'] or count['crash'] else 0


if __name__ == '__main__':
    sys.exit(main())
