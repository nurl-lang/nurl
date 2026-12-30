#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""ownmatrix.py: who owns a value, over every way to reach it and to hand it on.

A program of the matrix is one safe function: it reaches a value of TYPE by
SOURCE, perhaps VIA something that hands it on (a call that lends its argument
back, a block, a join, a name), hands it to a CONSUMER, does something AFTER
with where it came from, in a CONTEXT, and leaves by an EXIT. Every value
carries a number, so the program knows what each read must give. nurlc may
refuse the function; one it accepts must

  * touch no freed memory and leak nothing (ASan, LSan);
  * read the numbers the source and the consumer imply;
  * run the destructor of every value once, and of no value nobody made.

The functions are independent, so many are compiled into one binary and each
is run in a process of its own: about 100 programs a second on 4 cores.

  ownmatrix.py                          a sample (--count N, --seed S)
  ownmatrix.py --all --via none         every program with no VIA (a million:
                                        three hours); all of them are twelve
  ownmatrix.py --type H,String --source payload --consumer sink
  ownmatrix.py --show TYPE/SOURCE/CONSUMER/AFTER/CONTEXT/EXIT
                                        print that one program
  ownmatrix.py --base REF               the same programs with REF's compiler
                                        too: only what REF has right and this
                                        one has not counts (what CI runs)
  ownmatrix.py --cells FILE             the cells the file names, one a line
  ownmatrix.py --known FILE             cells known to fail: only others count

A cell is TYPE/SOURCE/CONSUMER/AFTER/CONTEXT/EXIT, SOURCE+VIA where there is
one (`param_name2+id`). The verdicts are refused, clean, uaf, leak, value (a
wrong number read), drops (a destructor run twice, never, or on nothing),
badir (LLVM refuses what nurlc accepted), crash (nurlc itself), noinst (the
library's code does not compile for the type), hang. The exit status is 1 when
a cell fails.

A sample goes through every pair of a source and a consumer (20,431) before one
comes twice; the type and the rest are drawn.

With --base a program that REF compiles to a clean run and this compiler
refuses is listed too, but does not fail the run: a refusal may be right.

What the matrix does not have: two values in one expression, more than one VIA
in a row (but for `id2`, two calls), threads; and whether a value handed on is
the one it came from or a copy of it, where both are clean. A clean run says
nothing about those.
"""
import argparse
import collections
import copy
import concurrent.futures as cf
import functools
import hashlib
import itertools
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# ── Types ───────────────────────────────────────────────────────────────
# ty: how the type is written. mk: the body of `@ mk_K i n → TY`. use: the
# body of `@ us_K TY x → i`, the number the value carries. copy: mem_dup
# takes it. drops: its destructor prints (the count is checked).
PRE = '''$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rc.nu`

@ text i n → String {
    : ~ String t ( string_from `a text long enough for the heap` )
    : ~ i k 0
    ~ < k n { ( string_push_str t `x` ) = k + k 1 }
    ^ t
}
@ made i n → v { ( nurl_print `made ` ) ( nurl_println_int n ) }
@ gone i n → v { ( nurl_print `gone ` ) ( nurl_println_int n ) }
: P { String t i n }
: H { i n String t }
% Drop H { @ drop H h → v { ( gone . h n ) } }
: N { i n }
% Drop N { @ drop N h → v { ( gone . h n ) } }
: R { H h i k }
: | E { A String B i }
: | G { Full H Bare i }
: C { ( @ i ) f i k }
: SV { String t s v }
: | E2 { V0 ?String V1 i V2 }
: I2 { E2 e i k }
: O2 { I2 x i k }
'''


class T:
    def __init__(self, key, ty, mk, use, copy=True, drops=False):
        self.key, self.ty, self.mk, self.use, self.copy, self.drops = key, ty, mk, use, copy, drops


LEN = '- ( string_len {} ) 31'
TYPES = [
    T('String', 'String', '^ ( text n )', '^ ' + LEN.format('x')),
    T('s', 's', ': String t ( text n ) ^ ( nurl_str_cat `a text long enough for the heap` ( string_data t ) )',
      '^ - ( nurl_str_len x ) 62'),
    T('VecI', '( Vec i )', ': ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v', '^ ( vec_at [i] x 0 )'),
    T('VecS', '( Vec String )', ': ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( text n ) ) ^ v',
      '^ ' + LEN.format('( vec_at [String] x 0 )')),
    T('P', 'P', '^ @ P { ( text n ) 1 }', '^ ' + LEN.format('. x t')),
    T('H', 'H', '( made n ) ^ @ H { n ( text n ) }', '^ ' + LEN.format('. x t'), copy=False, drops=True),
    T('N', 'N', '( made n ) ^ @ N { n }', '^ . x n', copy=False, drops=True),
    T('R', 'R', '( made n ) ^ @ R { @ H { n ( text n ) } 1 }', '^ ' + LEN.format('. . x h t'), copy=False, drops=True),
    T('E', 'E', '^ @ E { A ( text n ) }', '^ ?? x { A q → ' + LEN.format('q') + ' B q → q }'),
    T('G', 'G', '( made n ) ^ @ G { Full @ H { n ( text n ) } }', '^ ?? x { Full q → ' + LEN.format('. q t') + ' Bare q → q }',
      copy=False, drops=True),
    T('oS', '?String', '^ @ ?String { T ( text n ) }', '^ ?? x { T q → ' + LEN.format('q') + ' F → 0 }'),
    T('oH', '?H', '( made n ) ^ @ ?H { T @ H { n ( text n ) } }', '^ ?? x { T q → ' + LEN.format('. q t') + ' F → 0 }',
      copy=False, drops=True),
    T('ooS', '??String', '^ @ ??String { T @ ?String { T ( text n ) } }',
      '^ ?? x { T q → ?? q { T w → ' + LEN.format('w') + ' F → 0 } F → 0 }'),
    T('rS', '!String i', '^ @ !String i { T ( text n ) }', '^ ?? x { T q → ' + LEN.format('q') + ' F e → e }'),
    T('rH', '!i H', '( made n ) ^ @ !i H { F @ H { n ( text n ) } }', '^ ?? x { T q → q F e → ' + LEN.format('. e t') + ' }',
      copy=False, drops=True),
    T('rHN', '!H N', '( made n ) ^ @ !H N { T @ H { n ( text n ) } }',
      '^ ?? x { T q → ' + LEN.format('. q t') + ' F e → . e n }', copy=False, drops=True),
    T('clo', '( @ i )', ': String t ( text n ) ^ \\ → i { ^ ' + LEN.format('t') + ' }', '^ ( x )'),
    T('C', 'C', ': String t ( text n ) ^ @ C { \\ → i { ^ ' + LEN.format('t') + ' } 1 }', ': ( @ i ) g . x f ^ ( g )'),
    T('slI', '[i', '^ [i | n 7 ]', ': i k 0 ^ . x k'),
    T('slS', '[String', '^ [String | ( text n ) ]', ': i k 0 ^ ' + LEN.format('. x k')),
    # a struct with a view of its own field, and a struct in a struct around
    # an enum that is no handle
    T('SV', 'SV', ': String t ( text n ) : s v ( string_data t ) ^ @ SV { t v }', '^ + ' + LEN.format('. x t') + ' - - ( nurl_str_len . x v ) 31 '
      + LEN.format('. x t')),
    T('O2', 'O2', '^ @ O2 { @ I2 { @ E2 { V0 @ ?String { T ( text n ) } } 1 } 1 }',
      '^ ?? . . x x e { V0 q → ?? q { T w → ' + LEN.format('w') + ' F → 0 } V1 q → q V2 → 0 }'),
    T('RcS', '( Rc String )', '^ ( rc_new [String] ( text n ) )', '^ ' + LEN.format('( rc_get [String] x )')),
]
TBY = {t.key: t for t in TYPES}


def tdecl(t):
    k, ty = t.key, t.ty
    if k == 's':
        return f'''@ mk_s i n → s {{ {t.mk} }}
@ us_s s x → i {{ {t.use} }}
@ eat_s sink s x → i {{ ^ ( us_s x ) }}
@ id_s s x → s {{ ^ x }}
@ pick_s b c s x → s {{ ? c {{ ^ x }} {{}} ^ ( mk_s 5 ) }}
'''
    cp = f'@ dup_{k} {ty} x → {ty} {{ ^ ( mem_dup x ) }}\n' if t.copy and t.key not in ('s', 'slI', 'slS', 'clo', 'C') else ''
    return f'''@ mk_{k} i n → {ty} {{ {t.mk} }}
@ us_{k} {ty} x → i {{ {t.use} }}
@ eat_{k} sink {ty} x → i {{ ^ ( us_{k} x ) }}
@ id_{k} {ty} x → {ty} {{ ^ x }}
@ pick_{k} b c {ty} x → {ty} {{ ? c {{ ^ x }} {{}} ^ ( mk_{k} 5 ) }}
: B_{k} {{ {ty} f i k }}
@ mkb_{k} i n → B_{k} {{ ^ @ B_{k} {{ ( mk_{k} n ) 1 }} }}
@ lendb_{k} B_{k} w → B_{k} {{ ^ w }}
: BB_{k} {{ B_{k} b i k }}
: BR_{k} {{ {ty} f ( Vec String ) rest }}
@ mkbr_{k} i n → BR_{k} {{ : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( text 1 ) ) ^ @ BR_{k} {{ ( mk_{k} n ) v }} }}
@ keep_{k} [A] A x → i {{ : ( Vec A ) v ( vec_new [A] ) ( vec_push [A] v x ) ^ ( vec_len [A] v ) }}
{cp}'''


# ── Sources ─────────────────────────────────────────────────────────────
# A source gives: statements before (pre), the operand's text (expr), what
# wraps the body (open / close: a match's arm, a loop), the numbers the value
# has where c holds and where it does not (idt, idf), and, where the value
# has a place that can be read and given a new value afterwards, its text
# (place) and whether that place may be assigned (asg). `sig` / `call`: a
# parameter the function takes and what the runner hands it.
class S:
    def __init__(self, pre='', expr='', open='', close='', idt=1, idf=None, place=None, asg=False, sig='', call='', need=None,
                 cpre='', cpost='', cint=False, cnew=False):
        self.pre, self.expr, self.open, self.close = pre, expr, open, close
        self.idt, self.idf = idt, idt if idf is None else idf
        self.place, self.asg, self.sig, self.call = place, asg, sig, call
        # (cpre: the caller's own value, `pa`; cpost: where it reads it again, or
        # with cint the number it reads; cnew: it gives it a new value first, and
        # so never reads what the function left there)
        self.need, self.cpre, self.cpost, self.cint, self.cnew = need, cpre, cpost, cint, cnew


def opt_of(t):
    return f'?{t.ty}' if not t.ty.startswith('(') and not t.ty.startswith('[') else f'? {t.ty}'


@functools.lru_cache(None)
def literal(t):
    return re.fullmatch(r'(\( made n \) )?\^ @ .*', t.mk) is not None


def sources(t):
    k, ty, o = t.key, t.ty, opt_of(t)
    mk = f'( mk_{k} 1 )'
    mk2 = f'( mk_{k} 2 )'
    F0 = 'F → { ^ -9 }'

    def lit(n):
        # the type's own literal, as its maker writes it, in place
        return re.sub(r'\bn\b', str(n), t.mk[t.mk.index('^ ') + 2:]) if literal(t) else mk
    made = (lambda n: f'( made {n} ) ') if t.drops else (lambda n: '')
    vec = f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} )'
    d = {
        'fresh': S(expr=mk),
        'local': S(pre=f': {ty} a {mk}', expr='a', place='a'),
        'mut': S(pre=f': ~ {ty} a {mk}', expr='a', place='a', asg=True),
        'name2': S(pre=f': ~ {ty} o {mk} : {ty} a o', expr='a', place='o', asg=True),
        'cursor': S(pre=f': ~ {ty} o {mk} : ~ {ty} a o', expr='a', place='o', asg=True),
        'cursor_set': S(pre=f': ~ {ty} o {mk} : {ty} q {mk2} : ~ {ty} a o = a q', expr='a', idt=2, place='o', asg=True),
        'cursor_maybe': S(pre=f': ~ {ty} o {mk} : ~ {ty} a o ? c {{ = a {mk2} }} {{}}', expr='a', idt=2, idf=1, place='o', asg=True),
        'param': S(expr='a', sig=f'{ty} a', call=mk, place='a', cpre=f': {ty} pa {mk}', cpost='pa'),
        'param_name2': S(pre=f': {ty} b a', expr='b', sig=f'{ty} a', place='a', cpre=f': {ty} pa {mk}', cpost='pa'),
        # (parameters whose caller gives them up: a type with no copy may be
        # taken over by its name, by a second one, or by a join of two)
        'param_over': S(pre=f': {ty} b a', expr='b', sig=f'{ty} a', call=mk, place='a'),
        'params_join': S(expr='? c a o', idt=1, idf=2, sig=f'{ty} a {ty} o', call=f'{mk} {mk2}', place='a'),
        'params_join2': S(pre=f': {ty} b a', expr='? c b o', idt=1, idf=2, sig=f'{ty} a {ty} o', call=f'{mk} {mk2}', place='a'),
        'params_join3': S(pre=f': {ty} b a : {ty} u o', expr='? c b u', idt=1, idf=2, sig=f'{ty} a {ty} o', call=f'{mk} {mk2}',
                          place='a'),
        'params_match': S(pre=': ?i q ? c @ ?i { T 1 } @ ?i { F }', expr='?? q { T k → a F → o }', idt=1, idf=2,
                          sig=f'{ty} a {ty} o', call=f'{mk} {mk2}', place='a'),
        'param_pick': S(expr=f'( pick_{k} c a )', idt=1, idf=5, sig=f'{ty} a', place='a', cpre=f': {ty} pa {mk}', cpost='pa'),
        'sinkp': S(expr='a', sig=f'sink {ty} a', call=mk, place='a'),
        'inoutp': S(expr='a', sig=f'inout {ty} a', place='a', asg=True, cpre=f': ~ {ty} pa {mk}', cpost='pa'),
        'inoutp_new': S(expr='a', sig=f'inout {ty} a', place='a', asg=True, cpre=f': ~ {ty} pa {mk}', cpost='pa', cnew=True),
        'field': S(pre=f': ~ B_{k} w ( mkb_{k} 1 )', expr='. w f', place='. w f', asg=True),
        'field_name': S(pre=f': ~ B_{k} w ( mkb_{k} 1 ) : {ty} a . w f', expr='a', place='. w f', asg=True),
        'field_mut': S(pre=f': ~ B_{k} w ( mkb_{k} 1 ) : ~ {ty} a . w f', expr='a', place='. w f', asg=True),
        'field2': S(pre=f': ~ BB_{k} w @ BB_{k} {{ ( mkb_{k} 1 ) 1 }}', expr='. . w b f', place='. . w b f', asg=True),
        'fieldparam': S(expr='. w f', sig=f'B_{k} w', place='. w f', cpre=f': B_{k} pa ( mkb_{k} 1 )', cpost='. pa f'),
        # (a struct taken over: what is not handed on is released here)
        'fieldsink': S(expr='. w f', sig=f'sink BR_{k} w', call=f'( mkbr_{k} 1 )', place='. w f'),
        'fieldinout': S(expr='. w f', sig=f'inout B_{k} w', place='. w f', asg=True, cpre=f': ~ B_{k} pa ( mkb_{k} 1 )', cpost='. pa f'),
        'fieldinout_new': S(expr='. w f', sig=f'inout B_{k} w', place='. w f', asg=True, cpre=f': ~ B_{k} pa ( mkb_{k} 1 )', cpost='. pa f',
                            cnew=True),
        'fieldtmp': S(expr=f'. ( mkb_{k} 1 ) f'),
        'fieldtmp_name': S(pre=f': {ty} a . ( mkb_{k} 1 ) f', expr='a', place='a'),
        'fieldlent': S(pre=f': B_{k} w ( mkb_{k} 1 )', expr=f'. ( lendb_{k} w ) f', place='. w f'),
        'fieldlent_name': S(pre=f': B_{k} w ( mkb_{k} 1 ) : {ty} a . ( lendb_{k} w ) f', expr='a', place='. w f'),
        'at': S(pre=f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} )', expr=f'( vec_at [{ty}] v 0 )',
                place=f'( vec_at [{ty}] v 0 )'),
        'at_name': S(pre=f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} ) : {ty} a ( vec_at [{ty}] v 0 )',
                     expr='a', place=f'( vec_at [{ty}] v 0 )'),
        'get': S(pre=f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} )', open=f'?? ( vec_get [{ty}] v 0 ) {{ T a → {{',
                 close=f'}} {F0} }}', expr='a', place='a'),
        'pop': S(pre=f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} )', open=f'?? ( vec_pop [{ty}] v ) {{ T a → {{',
                 close=f'}} {F0} }}', expr='a', place='a'),
        'elem': S(pre=f': ( Vec {ty} ) v ( vec_new [{ty}] ) ( vec_push [{ty}] v {mk} )', open='~ a v {', close='}', expr='a', place='a'),
        'slelem': S(pre=f': [{ty} v [{ty} | {mk} ] : i z 0', expr='. v z', place='. v z'),
        'slelem_name': S(pre=f': [{ty} v [{ty} | {mk} ] : i z 0 : {ty} a . v z', expr='a', place='. v z'),
        'payload': S(pre=f': ~ {o} q @ {o} {{ T {mk} }}', open='?? q { T a → {', close=f'}} {F0} }}', expr='a', place='a'),
        'payload_tmp': S(open=f'?? @ {o} {{ T {mk} }} {{ T a → {{', close=f'}} {F0} }}', expr='a', place='a'),
        'payload_field': S(pre=f': W1_{k} w @ W1_{k} {{ @ {o} {{ T {mk} }} 1 }}', open='?? . w q { T a → {', close=f'}} {F0} }}', expr='a',
                           place='a'),
        'pos': S(pre=f': ~ {o} q @ {o} {{ T {mk} }}', expr='. q 1', place='. q 1'),
        'pos_name': S(pre=f': ~ {o} q @ {o} {{ T {mk} }} : {ty} a . q 1', expr='a', place='. q 1'),
        'enum': S(pre=f': EN_{k} q @ EN_{k} {{ V{k} {mk} }}', open=f'?? q {{ V{k} a → {{', close=f'}} W{k} a → {{ ^ a }} }}', expr='a', place='a'),
        # (an enum matched on the spot, one that is a parameter, an option that is one)
        'enum_tmp': S(open=f'?? ( mken_{k} 1 ) {{ V{k} a → {{', close=f'}} W{k} a → {{ ^ a }} }}', expr='a', place='a'),
        'enum_param': S(open=f'?? q {{ V{k} a → {{', close=f'}} W{k} a → {{ ^ a }} }}', expr='a', place='a', sig=f'EN_{k} q',
                        cpre=f': EN_{k} pa ( mken_{k} 1 )', cpost=f'?? pa {{ V{k} a → ( us_{k} a ) W{k} a → 0 }}', cint=True),
        'payload_param': S(open='?? q { T a → {', close=f'}} {F0} }}', expr='a', place='a', sig=f'{o} q',
                           cpre=f': {o} pa @ {o} {{ T {mk} }}', cpost=f'?? pa {{ T a → ( us_{k} a ) F → 0 }}', cint=True),
        # (what a call lends on some runs only: an element, an option of one -
        # matched on the spot, by a name, joined -, an option out of a local)
        'some_at': S(pre=vec, expr=f'( pickat_{k} c v )', idt=1, idf=5, place=f'( vec_at [{ty}] v 0 )'),
        'some_at_name': S(pre=vec + f' : {ty} a ( pickat_{k} c v )', expr='a', idt=1, idf=5, place=f'( vec_at [{ty}] v 0 )'),
        'some': S(pre=vec, open=f'?? ( some_{k} c v ) {{ T a → {{', close=f'}} {F0} }}', expr='a', idt=1, idf=5,
                  place=f'( vec_at [{ty}] v 0 )'),
        'some_name': S(pre=vec + f' : {o} q ( some_{k} c v )', open='?? q { T a → {', close=f'}} {F0} }}', expr='a', idt=1, idf=5,
                       place=f'( vec_at [{ty}] v 0 )'),
        'some_join': S(pre=vec + f' : {o} q ( some_{k} c v ) : {ty} a ?? q {{ T e → e F → {mk2} }}', expr='a', idt=1, idf=5,
                       place=f'( vec_at [{ty}] v 0 )'),
        'some_local': S(pre=f': {o} p @ {o} {{ T {mk} }} : {o} q ( picko_{k} c p )', open='?? q { T a → {', close=f'}} {F0} }}',
                        expr='a', idt=1, idf=5),
        'lend': S(pre=f': ~ {ty} a {mk}', expr=f'( id_{k} a )', place='a', asg=True),
        'lend_name': S(pre=f': ~ {ty} a {mk} : {ty} b ( id_{k} a )', expr='b', place='a', asg=True),
        'pick': S(pre=f': ~ {ty} a {mk}', expr=f'( pick_{k} c a )', idt=1, idf=5, place='a', asg=True),
        'pick_name': S(pre=f': ~ {ty} a {mk} : {ty} b ( pick_{k} c a )', expr='b', idt=1, idf=5, place='a', asg=True),
        'join': S(pre=f': ~ {ty} a {mk} : {ty} b {mk2}', expr='? c a b', idt=1, idf=2, place='a', asg=True),
        'join_fresh': S(pre=f': ~ {ty} a {mk}', expr=f'? c a {mk2}', idt=1, idf=2, place='a', asg=True),
        'join_name': S(pre=f': ~ {ty} a {mk} : {ty} b ? c a {mk2}', expr='b', idt=1, idf=2, place='a', asg=True),
        'join_field': S(pre=f': ~ B_{k} w ( mkb_{k} 1 )', expr=f'? c . w f {mk2}', idt=1, idf=2, place='. w f', asg=True),
        'join_same': S(pre=f': ~ {ty} a {mk}', expr='? c a a', place='a', asg=True),
        # (the name of a join that makes no value of its own, in a block that
        # its owners outlive)
        # (…and made in place: a literal under a name owns for certain, where
        # what a call hands back is asked)
        'join_lits': S(pre=f'{made(1)}: {ty} a {lit(1)} {made(2)}: {ty} d {lit(2)} : {ty} b ? c a d', expr='b', idt=1, idf=2, place='a', need='lit'),
        'join_lits_inner': S(pre=f'{made(1)}: {ty} a {lit(1)} {made(2)}: {ty} d {lit(2)}', open=f'{{ : {ty} b ? c a d', close='}', expr='b', idt=1, idf=2, place='a', need='lit'),
        'join_inner': S(pre=f': ~ {ty} a {mk} : {ty} d {mk2}', open=f'{{ : {ty} b ? c a d', close='}', expr='b', idt=1, idf=2, place='a', asg=True),
        'block': S(pre=f': ~ {ty} a {mk}', expr='{ a }', place='a', asg=True),
        'block_new': S(expr=f'{{ : {ty} a {mk} a }}'),
        'block_field': S(pre=f': ~ B_{k} w ( mkb_{k} 1 )', expr='{ . w f }', place='. w f', asg=True),
        'match_val': S(pre=f': ~ {o} q @ {o} {{ T {mk} }}', expr=f'?? q {{ T a → a F → {mk2} }}'),
        'try': S(pre=f': !{ty} i q @ !{ty} i {{ T {mk} }}' if ty[0] not in '([' else f': ! {ty} i q @ ! {ty} i {{ T {mk} }}', expr='\\ q', need='try'),
        'try_call': S(expr=f'\\ ( mkr_{k} 1 )', need='try'),
        'tmp_dup': S(pre=f': ~ {ty} a {mk}', expr=f'( mem_dup a )', place='a', asg=True, need='copy'),
    }
    return d


# ── Vias ────────────────────────────────────────────────────────────────
# What a source's value goes through on its way to the consumer. Each hands on
# what it is given; whose the result is follows from whose that was.
# (`reset`: a `: ~` name of the source's place, given the value by `=`)
VIAS = ['id', 'id2', 'block', 'name', 'nameid', 'set', 'reset', 'pick', 'or']


def through(s, via, t):
    k, ty, e = t.key, t.ty, s.expr
    r = copy.copy(s)
    if via == 'reset' and s.place is None:
        raise Skip
    bind = {'reset': f' : ~ {ty} vv {s.place} = vv {e}', 'name': f' : {ty} vv {e}', 'nameid': f' : {ty} vv ( id_{k} {e} )', 'set': f' : ~ {ty} vv ( mk_{k} 9 ) = vv {e}'}.get(via)
    if bind:
        r.expr = 'vv'
        if s.open:
            r.open = s.open + bind
        else:
            r.pre = s.pre + bind
        return r
    r.expr = {'id': f'( id_{k} {e} )', 'id2': f'( id_{k} ( id_{k} {e} ) )', 'block': f'{{ {e} }}',
              'pick': f'( pick_{k} c {e} )', 'or': f'? c {e} ( mk_{k} 2 )'}[via]
    if via in ('pick', 'or'):
        r.idf = {'pick': 5, 'or': 2}[via]
    return r


# ── Consumers ───────────────────────────────────────────────────────────
# (stmts, reads, live): the statements that take the operand, which read the
# number at once (`@R@ e` adds e to the reads), and the text of what holds
# the value afterwards ('' for none). `ret`: the function hands the value
# back to its caller, who reads it.
@functools.lru_cache(None)
def consumers(t):
    k, ty, o = t.key, t.ty, opt_of(t)
    us = f'( us_{k} %s )'
    return {
        'let': (f': {ty} z @X@', 'z'),
        'letmut': (f': ~ {ty} z @X@', 'z'),
        'letmut_set': (f': ~ {ty} z @X@ @R@ {us % "z"} @E@ = z ( mk_{k} 7 ) @7@', 'z'),
        'assign': (f': ~ {ty} z ( mk_{k} 7 ) = z @X@', 'z'),
        'assign2': (f': ~ {ty} z ( mk_{k} 7 ) = z @X@ @R@ {us % "z"} @E@ = z ( mk_{k} 8 ) @8@', 'z'),
        'setfield': (f': ~ B_{k} y ( mkb_{k} 7 ) = . y f @X@', '. y f'),
        'inoutset': (f': ~ {ty} z ( mk_{k} 7 ) ( set_@N@ z @X@ )', 'z'),
        'sink': (f'@R@ ( eat_{k} @X@ ) @E@', ''),
        'let_sink': (f': {ty} z @X@ @R@ ( eat_{k} z ) @E@', ''),
        'mut_sink': (f': ~ {ty} z @X@ @R@ ( eat_{k} z ) @E@', ''),
        'in': (f'@R@ {us % "@X@"} @E@', ''),
        'push': (f': ( Vec {ty} ) y ( vec_new [{ty}] ) ( vec_push [{ty}] y @X@ )', f'( vec_at [{ty}] y 0 )'),
        'let_push': (f': {ty} z @X@ : ( Vec {ty} ) y ( vec_new [{ty}] ) ( vec_push [{ty}] y z )', f'( vec_at [{ty}] y 0 )'),
        'lit': (f': B_{k} y @ B_{k} {{ @X@ 1 }}', '. y f'),
        'litarg': (f'@R@ ( usb_{k} @ B_{k} {{ @X@ 1 }} ) @E@', ''),
        'optlit': (f': {o} y @ {o} {{ T @X@ }} @R@ ?? y {{ T q → {us % "q"} F → -8 }} @E@', ''),
        'enumlit': (f': EN_{k} y @ EN_{k} {{ V{k} @X@ }} @R@ ?? y {{ V{k} q → {us % "q"} W{k} q → q }} @E@', ''),
        'sllit': (f': [{ty} y [{ty} | @X@ ] : i yk 0', '. y yk'),
        'generic': (f'@R@ - ( keep_{k} [{ty}] @X@ ) 1 @0@', ''),
        'capture': (f': {ty} z @X@ : ( @ i ) g \\ → i {{ ^ {us % "z"} }} @R@ ( g ) @E@', ''),
        'capture_sink': (f': {ty} z @X@ : ( @ i ) g \\ → i {{ ^ ( eat_{k} z ) }} @R@ ( g ) @E@', ''),
        'capture_mut': (f': ~ {ty} z @X@ : ( @ v ) g \\ → v {{ = z ( mk_{k} 6 ) }} ( g ) @6@', 'z'),
        # Nothing takes the value: alone, in a block, and as what one arm
        # ends in beside an arm that ends in something else.
        'discard': (f'@X@', ''),
        'discard_block': (f'{{ @X@ }}', ''),
        'discard_then': (f'? > ( ck 1 ) 0 {{ @X@ }} {{ = r + r 0 }}', ''),
        'discard_only': (f'? > ( ck 1 ) 0 {{ @X@ }} {{}}', ''),
        'discard_else': (f'? < ( ck 1 ) 0 {{}} {{ @X@ }}', ''),
        'discard_int': (f'? > ( ck 1 ) 0 {{ @X@ }} {{ ( ck 1 ) }}', ''),
        'discard_match': (f'?? @ ?i {{ T 1 }} {{ T dq → @X@ F → {{}} }}', ''),
        'ret': (f'^ @X@', 'RET'),
        'let_ret': (f': {ty} z @X@ ^ z', 'RET'),
        'mut_ret': (f': ~ {ty} z @X@ ^ z', 'RET'),
        'ret_lit': (f'^ @ B_{k} {{ @X@ 1 }}', 'RETB'),
        'ret_opt': (f'^ @ {o} {{ T @X@ }}', 'RETO'),
    }


AFTERS = ['none', 'read', 'set', 'set_read']
CONTEXTS = ['top', 'arm', 'loop', 'closure', 'defer']
EXITS = ['end', 'early', 'break', 'panic']


# (the sources that need a function over a `( Vec T )`)
IN_VEC = ('some_at', 'some_at_name', 'some', 'some_name', 'some_join')


def in_vec(t):
    """Is there a `( Vec T )` of it?  (A result has no spelling there, and a slice
    is no type argument.)"""
    return t.ty[0] not in '!['


def extra(t):
    k, ty, o = t.key, t.ty, opt_of(t)
    if k == 's':
        return ''
    r = f'!{ty} i' if ty[0] not in '([' else f'! {ty} i'
    return f''': W1_{k} {{ {o} q i k }}
: | EN_{k} {{ V{k} {ty} W{k} i }}
@ usb_{k} B_{k} w → i {{ ^ ( us_{k} . w f ) }}
@ mkr_{k} i n → {r} {{ ^ @ {r} {{ T ( mk_{k} n ) }} }}
@ mken_{k} i n → EN_{k} {{ ^ @ EN_{k} {{ V{k} ( mk_{k} n ) }} }}
{'' if not in_vec(t) else f"""@ pickat_{k} b c ( Vec {ty} ) v → {ty} {{ ? c {{ ^ ( vec_at [{ty}] v 0 ) }} {{}} ^ ( mk_{k} 5 ) }}
@ some_{k} b c ( Vec {ty} ) v → {o} {{ ? c {{ ^ ( vec_get [{ty}] v 0 ) }} {{}} ^ @ {o} {{ T ( mk_{k} 5 ) }} }}
"""}@ picko_{k} b c {o} x → {o} {{ ? c {{ ^ x }} {{}} ^ @ {o} {{ T ( mk_{k} 5 ) }} }}
'''


# A raw string (`s`) held by a struct, an option, an enum, a slice or a Vec is
# a view (docs/MEMORY.md §2.13): only these forms can hold one that is owned.
S_SOURCES = ('fresh local mut name2 cursor cursor_set cursor_maybe param param_name2 sinkp lend lend_name pick pick_name join '
             'join_fresh join_name join_same block block_new').split()
S_CONSUMERS = ('let letmut letmut_set assign assign2 sink let_sink mut_sink in capture capture_sink capture_mut discard discard_block '
               'discard_then discard_only discard_else discard_int discard_match ret let_ret mut_ret').split()


# The sources whose value the caller gets back through its own binding.
INOUTS = ('inoutp', 'inoutp_new', 'fieldinout', 'fieldinout_new')


class Skip(Exception):
    pass


def build(cell, name):
    """The function(s) of one cell, the statement that runs it, and the numbers
    a right run reads for c = T and c = F."""
    tk, sk, ck, ak, xk, ek = cell
    t = TBY[tk]
    k, ty, o = t.key, t.ty, opt_of(t)
    sk, _, via = sk.partition('+')
    if k == 's' and (sk not in S_SOURCES or ck not in S_CONSUMERS):
        raise Skip
    s = sources(t)[sk]
    if sk in IN_VEC and not in_vec(t):
        raise Skip
    from_ = (s.idt, s.idf)
    if via:
        s = through(s, via, t)
    cstm, live = consumers(t)[ck]
    if s.need == 'lit' and not literal(t):
        raise Skip
    if s.need == 'copy' and (not t.copy or k in ('s', 'slI', 'slS', 'clo', 'C')):
        raise Skip
    ret = live in ('RET', 'RETB', 'RETO')
    rty = {'RET': ty, 'RETB': f'B_{k}', 'RETO': o}.get(live, 'i')
    if s.need == 'try':
        # A try needs a function that may fail.
        rty = f'!{rty} i' if rty[0] not in '([' else f'! {rty} i'
    if ret and (xk != 'top' or ek not in ('end',) or ak in ('set', 'set_read', 'read')):
        # A return is an exit: what follows it does not run. In a loop, an arm
        # or a closure it is the same exit from another place.
        if ak != 'none' or ek != 'end' or xk in ('closure', 'defer'):
            raise Skip
    if ak != 'none' and s.place is None:
        raise Skip
    if ak in ('set', 'set_read') and not s.asg:
        raise Skip
    if ek == 'break' and xk != 'loop':
        raise Skip
    if ck.startswith('discard') and not s.expr.startswith('('):
        raise Skip
    pre_fn = f'@ set_{name} inout {ty} z sink {ty} x → v {{ = z x }}\n' if ck == 'inoutset' else ''
    cstm = cstm.replace('@N@', name)
    ids = []          # the numbers read, as (when c holds, when not)
    body = cstm.replace('@X@', s.expr)
    me = (s.idt, s.idf)
    last = me
    m = re.search(r'@([678])@', body)
    if m:
        body = body.replace(m.group(0), '')
    # reads inside the consumer
    out, rest = '', body
    while '@R@' in rest:
        a, rest = rest.split('@R@', 1)
        mm = re.search(r'@(E|0)@', rest)
        e, rest = rest[:mm.start()], rest[mm.end():]
        out += a + f'= r + * r 100 ( ck {e} )'
        ids.append(me if mm.group(1) == 'E' else (0, 0))
    body = out + rest
    if m:
        last = (int(m.group(1)),) * 2
    if live and not ret:
        after_live = f' = r + * r 100 ( ck ( us_{k} {live} ) )'
    else:
        after_live = ''
    # the value the place holds after the consumer: itself unless the consumer
    # gave the source a new one (never here)
    pl = ''
    src_id = {'cursor_set': (1, 1), 'cursor_maybe': (1, 1), 'pick': (1, 1), 'pick_name': (1, 1), 'join': (1, 1), 'join_fresh': (1, 1),
              'join_name': (1, 1), 'join_field': (1, 1), 'some_at': (1, 1), 'some_at_name': (1, 1), 'some': (1, 1),
              'some_name': (1, 1), 'some_join': (1, 1), 'params_join': (1, 1), 'params_join2': (1, 1),
              'params_join3': (1, 1), 'params_match': (1, 1),
              'join_inner': (1, 1),
              'join_lits': (1, 1), 'join_lits_inner': (1, 1),
              
              'param_pick': (1, 1)}.get(sk, from_)
    order = []
    if ak == 'read':
        pl = f' = r + * r 100 ( ck ( us_{k} {s.place} ) )'
        order.append(src_id)
    elif ak == 'set':
        pl = f' = {s.place} ( mk_{k} 3 )'
    elif ak == 'set_read':
        pl = f' = {s.place} ( mk_{k} 3 ) = r + * r 100 ( ck ( us_{k} {s.place} ) )'
        order.append((3, 3))
    ids += order
    if after_live:
        ids.append(last)
    ex = {'end': '', 'early': ' ? c { ^ r } {}', 'break': ' ? c { break } {}', 'panic': ' ? c { ( nurl_panic `stop` ) } {}'}[ek]
    if s.need == 'try' and ek == 'early':
        ex = ' ? c { ^ @ !i i { T r } } {}'
    core = f'{s.pre} {s.open} {body}{pl}{after_live}{ex} {s.close}'
    if xk == 'loop':
        core = f': ~ i lk 0 ~ < lk 2 {{ = lk + lk 1 {core} }}'
    elif xk == 'arm':
        core = f'? > ( ck 1 ) 0 {{ {core} }} {{}}'
    elif xk == 'closure':
        if s.sig or s.need == 'try':
            raise Skip
        inner = core
        core = f': ( @ i ) cg \\ → i {{ : ~ i r 0 {inner} ^ r }} = r ( cg )'
    elif xk == 'defer':
        if s.sig or s.need == 'try' or ek != 'end':
            raise Skip
        core = f': ~ i dr 0 ; {{ = dr + dr 1 }} {core}'
    sig = f'b c {s.sig}' if s.sig else 'b c'
    endv = '^ r'
    if s.need == 'try':
        endv = '^ @ !i i { T r }'
    if ret:
        # (every path must hand something back)
        tail = {'RET': f'( mk_{k} 4 )', 'RETB': f'( mkb_{k} 4 )', 'RETO': f'@ {o} {{ T ( mk_{k} 4 ) }}'}[live]
        core = core.replace('{ ^ -9 }', f'{{ ^ {tail} }}').replace('W a → { ^ a }', f'W a → {{ ^ {tail} }}')
        if s.need == 'try':
            raise Skip
        endv = '' if (xk == 'top' and not s.open) else f'^ {tail}'
    elif s.need == 'try':
        core = core.replace('^ -9', '^ @ !i i { T -9 }')
    fn = pre_fn + f'@ {name} {sig} → {rty} {{ : ~ i r 0 {core} {endv} }}\n'
    # the runner: `rn_N c` gives the number read
    arg = s.call or ('pa' if s.cpre else '')
    call = f'( {name} c {arg} )' if (s.sig) else f'( {name} c )'
    if ret:
        rd = {'RET': f': {ty} z {call} = r ( us_{k} z )', 'RETB': f': B_{k} z {call} = r ( us_{k} . z f )',
              'RETO': f': {o} z {call} = r ?? z {{ T q → ( us_{k} q ) F → -7 }}'}[live]
        ids = [me]
    elif s.need == 'try':
        rd = f'= r ?? {call} {{ T q → q F e → -6 }}'
    else:
        rd = f'= r {call}'
    if ek == 'panic':
        rd = f'?? ( recover \\ → v {{ {rd} }} ) {{ T u → {{}} F e → {{ = r -5 }} }}'
    post = ''
    if s.cpost:
        # the caller reads what it still owns: the parameter only lent it
        post = f' = {s.cpost} ( mk_{k} 3 )' if s.cnew else ''
        post += f' = r + * r 100 ( ck {s.cpost if s.cint else f"( us_{k} {s.cpost} )"} )'
    fn += f'@ rn_{name} b c → i {{ : ~ i r 0 {s.cpre} {rd}{post} ^ r }}\n'

    def val(ix):
        seq = [i[ix] for i in ids]
        r = 0
        # (`elem` has a loop of its own, and a `break` leaves only that one)
        left = ix == 0 and (ek == 'early' or (ek == 'break' and sk != 'elem'))
        n = 2 if xk == 'loop' and not ret and not left else 1
        for turn in range(n):
            for v in seq:
                # (a caller's value given a new one in the first turn of the
                # loop is that one in the second)
                r = r * 100 + (3 if turn and v == 1 and sk in INOUTS and ak in ('set', 'set_read') else v)
        if ek == 'panic' and ix == 0:
            r = -5
        if post:
            p = 3 if s.cnew else {'set': 3, 'set_read': 3}.get(ak, 1)
            r = r * 100 + p
        return r
    return fn, (val(0), val(1))


MAIN = '''@ ck i n → i { ^ n }
@ got i n → v { ( nurl_print `= ` ) ( nurl_println_int n ) }
'''


def program(cells):
    """One source with every cell's function; the program's argument picks one."""
    tys = []
    for c in cells:
        if c[0] not in tys:
            tys.append(c[0])
    src = [PRE, MAIN]
    for k in tys:
        src.append(tdecl(TBY[k]))
        src.append(extra(TBY[k]))
    lines = ''.join(src).count('\n')
    where, want, arms = [], [], []
    for i, c in enumerate(cells):
        fn, w = build(c, f'f{i}')
        src.append(fn)
        n = fn.count('\n')
        where.append((lines + 1, lines + n))
        lines += n
        want.append(w)
        arms.append(f'    ? == w {i} {{ ( got ( rn_f{i} T ) ) ( got ( rn_f{i} F ) ) }} {{}}\n')
    src.append('@ main → i {\n    : i w ( nurl_str_to_int ( nurl_argv_get 1 ) )\n' + ''.join(arms) + '    ^ 0\n}\n')
    return ''.join(src), where, want


ERR = re.compile(r'\.nu:(\d+):\d+: error: (.*)')
KIND = re.compile(r'(heap-use-after-free|double-free|attempting free|heap-buffer-overflow|stack-use-after-return|stack-use-after-scope'
                  r'|stack-overflow|SEGV|runtime error|ERROR: AddressSanitizer)')


class Runner:
    """`seen`: what became of the programs of a module, by the module's text.
    The base's runner reads what this checkout's wrote: a module that both
    compilers make is linked and run once. The two texts are the same only where
    no path tells them apart, so the library is `.` and a file is named after
    what it holds."""

    def __init__(self, nurlc, root, tmp, opt, seen=None):
        self.nurlc, self.root, self.tmp, self.opt = nurlc, root, tmp, opt
        self.env = dict(os.environ, NURL_STDLIB='.')
        self.seen = {} if seen is None else seen
        self.reused = 0

    def compile(self, src):
        f = os.path.join(self.tmp, f'm{hashlib.sha256(src.encode()).hexdigest()[:24]}.nu')
        with open(f, 'w') as h:
            h.write(src)
        try:
            p = subprocess.run([self.nurlc, '--sanitize-address', f], capture_output=True, env=self.env, cwd=self.root, timeout=300)
        except subprocess.TimeoutExpired:
            return f, None, b'', 'timeout'
        return f, p.returncode, p.stdout, p.stderr.decode('utf8', 'replace')

    def batch(self, cells):
        """[(cell, verdict, detail)] of one binary's worth of cells."""
        res = {}
        cells = list(cells)
        while cells:
            src, where, want = program(cells)
            f, rc, ll, err = self.compile(src)
            if rc == 0:
                break
            os.unlink(f)
            bad = {}
            for m in ERR.finditer(err):
                ln = int(m.group(1))
                for i, (a, b) in enumerate(where):
                    if a <= ln <= b:
                        bad.setdefault(i, m.group(2))
            if not bad:
                if len(cells) == 1:
                    # (an error in the library: an instance of it that the
                    # type cannot make)
                    if re.search(r'stdlib/\S+\.nu:\d+:\d+: error:', err):
                        return [(cells[0], 'noinst', re.search(r'error: (.*)', err).group(1)[:200])]
                    return [(cells[0], 'crash', (err or 'no message')[:300].replace('\n', ' '))]
                h = len(cells) // 2
                return [(c, *v) for c, v in res.items()] + self.batch(cells[:h]) + self.batch(cells[h:])
            for i, msg in bad.items():
                res[cells[i]] = ('refused', msg)
            cells = [c for i, c in enumerate(cells) if i not in bad]
        if not cells:
            return [(c, *v) for c, v in res.items()]
        b = f[:-3]
        text = hashlib.sha256(ll).digest()
        if text in self.seen:
            os.unlink(f)
            self.reused += len(cells)
            res.update(zip(cells, self.seen[text]))
            return [(c, *v) for c, v in res.items()]
        with open(b + '.ll', 'wb') as h:
            h.write(ll)
        # (llvm-as first: clang does not run the verifier over a module it
        # is given, and compiles one that names a block as a predecessor
        # that is none)
        p = subprocess.run(['llvm-as', b + '.ll', '-o', os.devnull], capture_output=True)
        if not p.returncode:
            p = subprocess.run(['clang', self.opt, '-Wno-override-module', '-fsanitize=address,undefined', b + '.ll',
                                os.path.join(self.root, 'stdlib/runtime_san.o'), '-o', b, '-lm', '-lpthread', '-ldl',
                                '-lsqlite3', '-Wl,--as-needed', '-Wl,--gc-sections'], capture_output=True)
        for x in (b + '.ll', f):
            os.unlink(x)
        if p.returncode:
            e = p.stderr.decode('utf8', 'replace')
            if len(cells) == 1:
                m = re.search(r'error: (.*)', e) or re.search(r'verify as correct!\s*(.*)', e)
                res[cells[0]] = ('badir', m.group(1) if m else e[:200])
                return [(c, *v) for c, v in res.items()]
            h = len(cells) // 2
            return [(c, *v) for c, v in res.items()] + self.batch(cells[:h]) + self.batch(cells[h:])
        for i, c in enumerate(cells):
            res[c] = self.run(b, i, c, want[i])
        os.unlink(b)
        self.seen[text] = [res[c] for c in cells]
        return [(c, *v) for c, v in res.items()]

    def run(self, b, i, cell, want):
        env = dict(self.env, ASAN_OPTIONS='detect_leaks=1:detect_stack_use_after_return=1', LSAN_OPTIONS='use_stacks=0:use_registers=0')
        try:
            r = subprocess.run([b, str(i)], capture_output=True, env=env, timeout=30, stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return 'hang', ''
        so, er = r.stdout.decode('utf8', 'replace'), r.stderr.decode('utf8', 'replace')
        m = KIND.search(er)
        if m:
            return 'uaf', m.group(1)
        got = [int(x) for x in re.findall(r'^= (-?\d+)$', so, re.M)]
        made = collections.Counter(re.findall(r'made (\d+)', so))
        gone = collections.Counter(re.findall(r'gone (-?\d+)', so))
        if made != gone and TBY[cell[0]].drops:
            return 'drops', f'made {sorted(made.elements())} gone {sorted(gone.elements())}'
        if 'LeakSanitizer' in er:
            m = re.search(r'SUMMARY: .*?: (.*)', er)
            return 'leak', m.group(1) if m else ''
        if r.returncode:
            return 'uaf', f'status {r.returncode}: {er[:120]}'.replace('\n', ' ')
        if got != list(want):
            return 'value', f'read {got}, right is {list(want)}'
        return 'clean', ''


def axes_of(a):
    def sel(opt, names):
        if not opt:
            return names
        w = opt.split(',')
        for x in w:
            if x not in names:
                sys.exit(f'ownmatrix.py: no such name {x!r}; one of: {" ".join(names)}')
        return w
    ts = sel(a.type, [t.key for t in TYPES])
    base = list(sources(TYPES[0]))
    # (`reset` binds a name to the source's place: not every source has one)
    no_place = {k for k, x in sources(TYPES[0]).items() if x.place is None}
    vias = [] if a.via is None and a.source else [v for v in sel(a.via, ['none'] + VIAS) if v != 'none']
    plain = a.via is None or 'none' in a.via.split(',')
    every = base + [f'{s}+{v}' for s in base for v in VIAS if v != 'reset' or s not in no_place]
    ss = [f'{s}+{v}' if v else s for s in (sel(a.source, every) if a.source else base) for v in ([''] if plain or '+' in s else []) + vias if not (v and '+' in s)]
    ss = [s for s in ss if not (s.endswith('+reset') and s[:-6] in no_place)]
    cs = sel(a.consumer, list(consumers(TYPES[0])))
    return ts, ss, cs, sel(a.after, AFTERS), sel(a.context, CONTEXTS), sel(a.exit, EXITS)


def exists(c):
    try:
        build(c, 'f')
    except Skip:
        return False
    return True


def sample(axes, count, seed):
    """`count` different cells; all of them where there are not many more. Every
    way to reach a value meets every way to hand it on before one of the pairs
    comes twice: what goes wrong is nearly always wrong for such a pair, with
    most types and in most contexts. Half of the cells keep to the plainest
    context and exit, and half have a type with no copy: those have rules of
    their own, and are seven of the 23 types."""
    size = 1
    for x in axes:
        size *= len(x)
    rng = random.Random(seed)
    if size <= 20 * count:
        cells = [c for c in itertools.product(*axes) if exists(c)]
        return cells if len(cells) <= count else rng.sample(cells, count)
    ts, ss, cs, afters, xs, es = axes
    kinds = [k for k in ([t for t in ts if TBY[t].copy], [t for t in ts if not TBY[t].copy]) if k]
    pairs = list(itertools.product(ss, cs))
    got = {}
    before = -1
    while before < len(got) < count:
        before = len(got)
        rng.shuffle(pairs)
        for s, c in pairs:
            for _ in range(60):
                x, e = (xs[0], es[0]) if rng.random() < 0.5 else (rng.choice(xs), rng.choice(es))
                cell = (rng.choice(rng.choice(kinds)), s, c, rng.choice(afters), x, e)
                if cell not in got and exists(cell):
                    got[cell] = True
                    break
            if len(got) == count:
                break
    return list(got)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for n in ('type', 'source', 'consumer', 'after', 'context', 'exit'):
        ap.add_argument('--' + n)
    ap.add_argument('--via', help='names, or `none`; without --source: all')
    ap.add_argument('--all', action='store_true')
    ap.add_argument('--count', type=int, default=4000)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--batch', type=int, default=60)
    ap.add_argument('--jobs', type=int, default=os.cpu_count())
    ap.add_argument('--nurlc', default=os.path.join(ROOT, 'build', 'nurlc'))
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--opt', default='-O0')
    ap.add_argument('--tsv')
    ap.add_argument('--known')
    ap.add_argument('--base', metavar='REF')
    ap.add_argument('--show')
    ap.add_argument('--cells', help='a file of cells, one a line (the first word)')
    a = ap.parse_args()
    if a.show:
        src, _, want = program([tuple(a.show.split('/'))])
        print(src.rstrip())
        print(f'// right: {want[0][0]} where c holds, {want[0][1]} where not')
        return 0
    if a.cells:
        cells = [tuple(ln.split()[0].split('/')) for ln in open(a.cells) if ln.strip()]
    else:
        axes = axes_of(a)
        cells = [c for c in itertools.product(*axes) if exists(c)] if a.all else sample(axes, a.count, a.seed)
    cells.sort()
    known = set()
    if a.known:
        known = {ln.split()[0] for ln in open(a.known) if ln.strip() and ln[0] != '#'}
    tmp = tempfile.mkdtemp(prefix='ownmatrix.')
    try:
        ensure_san(a.root)
        # (one thread builds the base's compiler while this one's programs run)
        building = cf.ThreadPoolExecutor(1).submit(base_root, a.base, tmp) if a.base else None
        run = Runner(a.nurlc, a.root, tmp, a.opt)
        mine = run_all(run, cells, a)
        apart = alone(run, mine, a)
        if a.tsv:
            with open(a.tsv, 'w') as out:
                for n, (v, d) in sorted(mine.items()):
                    out.write(f'{n}\t{v}\t{d}\n')
        base = building.result() if building else None
        theirs, again = {}, None
        if base:
            again = Runner(os.path.join(base, 'build', 'nurlc'), base, tmp, a.opt, run.seen if same_runtime(a.base) else None)
            theirs = run_all(again, cells, a)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
        if a.base:
            subprocess.run(['git', '-C', ROOT, 'worktree', 'prune'], capture_output=True)
    count = collections.Counter(v for v, _ in mine.values())
    fails = [(n, v, d) for n, (v, d) in sorted(mine.items()) if v not in OK and n not in known]
    if base:
        fixed = sum(1 for n, (v, _) in mine.items() if v in OK and theirs[n][0] not in OK)
        fails = [(n, f'{theirs[n][0]}>{v}', d) for n, v, d in fails if theirs[n][0] in OK]
        refused = [(n, d) for n, (v, d) in sorted(mine.items()) if v == 'refused' and theirs[n][0] == 'clean']
        for n, d in refused[:40]:
            print(f'newly refused {n}  {d}')
        if len(refused) > 40:
            print(f'… {len(refused) - 40} more')
    for n, v, d in apart:
        print(f'{v:7} {n}  alone, and refused beside others, a fault of this tool: {d}')
    for n, v, d in fails[:200]:
        print(f'{v:7} {n}  {d}')
    if len(fails) > 200:
        print(f'… {len(fails) - 200} more (--tsv FILE writes them all)')
    print(f'ownmatrix: {len(mine)} programs: ' + ', '.join(f'{n} {v}' for v, n in count.most_common()))
    if base:
        print(f'{again.reused} programs are the same module by both compilers, and ran once')
        print(f'against {a.base}: {len(fails)} right there and wrong here, {fixed} the other way, {len(refused)} newly refused')
    elif fails:
        print(f'{len(fails)} to act on')
    if fails:
        print(f'one of them alone: tools/fuzz/ownmatrix.py --show {fails[0][0]}')
    return 1 if fails or apart else 0


OK = ('clean', 'refused')


def run_all(run, cells, a):
    chunks = [cells[i:i + a.batch] for i in range(0, len(cells), a.batch)]
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        return {'/'.join(c): (v, d) for got in ex.map(run.batch, chunks) for c, v, d in got}


def alone(run, got, a):
    """The programs refused beside others that nurlc accepts alone, of a few:
    one that two programs of a batch make together, a name both declare, hides
    what either does."""
    if a.batch < 2:
        return []
    no = sorted(n for n, (v, _) in got.items() if v == 'refused')
    few = random.Random(a.seed).sample(no, min(len(no), 60))
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        res = ex.map(lambda n: run.batch([tuple(n.split('/'))]), few)
        return [(n, v, got[n][1]) for n, r in zip(few, res) for _, v, _ in r if v != 'refused']


def ensure_san(root):
    """stdlib/runtime_san.o, built by nurl.sh as every sanitizer build has it."""
    src = os.path.join(root, 'build', 'ownmatrix_san.nu')
    os.makedirs(os.path.dirname(src), exist_ok=True)
    with open(src, 'w') as f:
        f.write('@ main → i { ^ 0 }\n')
    p = subprocess.run([os.path.join(root, 'nurl.sh'), src, src[:-3]], capture_output=True, env=dict(os.environ, NURL_SAN='1'))
    for x in (src, src[:-3], src[:-3] + '.ll'):
        if os.path.exists(x):
            os.unlink(x)
    if p.returncode:
        sys.exit('ownmatrix.py: no sanitizer build here:\n' + (p.stdout + p.stderr).decode('utf8', 'replace')[-800:])


def same_runtime(ref):
    """Is the runtime that a program links with the one of `ref`?"""
    return not subprocess.run(['git', '-C', ROOT, 'diff', '--quiet', ref, '--', 'stdlib/*.c', 'stdlib/*.h'], capture_output=True).returncode


def base_root(ref, tmp):
    """A checkout of `ref` with its compiler, built from its own snapshot: a
    program this checkout refuses may be one the base's compiler has in it."""
    d = os.path.join(tmp, 'base')

    def sh(*cmd, **kw):
        p = subprocess.run(cmd, stderr=subprocess.PIPE, **kw)
        if p.returncode:
            sys.exit(f'ownmatrix.py: {" ".join(cmd[:4])} … failed for {ref}:\n' + p.stderr.decode('utf8', 'replace')[-800:])

    def link(o, ll, out):
        sh('clang', o, '-Wno-override-module', ll, os.path.join(tmp, 'rt.o'), '-o', out, '-lm', '-lpthread', '-ldl', '-lsqlite3',
           '-Wl,--as-needed')
    sh('git', '-C', ROOT, 'worktree', 'add', '-q', '--detach', d, ref)
    os.makedirs(os.path.join(d, 'build'), exist_ok=True)
    sh('clang', '-O1', '-DNURL_HAVE_SQLITE3', '-c', os.path.join(d, 'stdlib', 'runtime.c'), '-o', os.path.join(tmp, 'rt.o'))
    first, ll = os.path.join(tmp, 'first'), os.path.join(tmp, 'base.ll')
    link('-O0', os.path.join(d, 'compiler', 'nurlc_lastgood.ll'), first)
    with open(ll, 'wb') as f:
        sh(first, os.path.join(d, 'compiler', 'nurlc.nu'), stdout=f, env=dict(os.environ, NURL_STDLIB=d))
    # (-O1 takes one clang 78 s, and what it compiles here less than that)
    link('-O0', ll, os.path.join(d, 'build', 'nurlc'))
    sh('clang', '-O1', '-g', '-fsanitize=address,undefined', '-DNURL_HAVE_SQLITE3', '-c', os.path.join(d, 'stdlib', 'runtime.c'),
       '-o', os.path.join(d, 'stdlib', 'runtime_san.o'))
    return d


if __name__ == '__main__':
    sys.exit(main())
