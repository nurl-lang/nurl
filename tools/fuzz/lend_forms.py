#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Every way a value comes to be lent, given to every way one is taken on.

A value read out of something that goes on owning it - an element of a Vec,
a payload of an enum or an option, a field, a parameter, a call's result over
any of those - is a lend. Whatever takes it on for longer than its owner
lives must copy it, or take it out of its owner, or be refused. SOURCES lists
the ways to get such a value, TARGETS the ways to take one on, KINDS the types
of the value; this builds each combination, in safe code only, and holds it
to one of two verdicts:

  refused  the compiler reports it, and lend_forms.refused lists it;
  clean    it runs to its end with nothing to report under ASan, LSan and
           UBSan, what it took on is the very value it was given (each value
           made has a number of its own), and the caller's two owners still
           hold theirs - or a slot whose value was taken out is empty.

A form that is neither yet is `open` in lend_forms.refused, with its task and
the faults it is known for: those, and no other, are let pass. A form with
`aborted` among them ends its run at the fault before it, so nothing is known of
what it would have done after that, or of its leaks.

One function a combination, all of one kind and source in one program, so the
whole table is a few hundred small programs.

usage: lend_forms.py [--only REGEX] [--jobs N] [--keep DIR] [--write-refused]
  --only REGEX      only the forms `kind.source.target` it matches
  --keep DIR        leave the programs and their reports in DIR, one
                    `kind.source.N` for each time a program was made anew: without
                    a form the compiler refused, or one that ended the run
  --write-refused   rewrite lend_forms.refused from this run of all the forms: the
                    refused ones, and the open ones that still fail as they are
                    listed. Nothing is written while a form fails that is not
                    open, or in another way: that line is for a person to change
environment: NURLC (default build/nurlc), CLANG (default clang)
exit status: the number of forms that fail, at most 255
"""
import argparse
import collections
import concurrent.futures
import itertools
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
NURLC = os.environ.get("NURLC", os.path.join(ROOT, "build", "nurlc"))
CLANG = os.environ.get("CLANG", "clang")
REFUSED = os.path.join(HERE, "lend_forms.refused")

# kind: the type, a value of it, an empty one, the number of `x` (an empty
# one's is 0).
KINDS = {
    "str": ("String", "( txt )", "( string_new )", "^ ( numof x )"),
    "enu": ("Tr", "@ Tr { Node ( txt ) }", "@ Tr { Leaf 0 }",
            "?? x { Leaf n → { ^ n } Node t → { ^ ( numof t ) } Row a → { ^ ( vec_len [Tr] a ) } }"),
    "stc": ("R", "@ R { 1 ( txt ) }", "@ R { 0 ( string_new ) }", "^ ( numof . x s )"),
    "vec": ("( Vec String )", "( mkvs )", "( vec_new [String] )",
            "? == ( vec_len [String] x ) 0 { ^ 0 } { ^ ( numof ( vec_at [String] x 0 ) ) }"),
    "opt": ("?String", "@ ?String { T ( txt ) }", "@ ?String { F }",
            "?? x { T t → { ^ ( numof t ) } F → { ^ 0 } }"),
    # …a type with a destructor of the program's own, which has no copy: what is
    # lent on some runs only can be read or handed back, and nothing else
    "noc": ("Nc", "@ Nc { 1 ( txt ) }", "@ Nc { 0 ( string_new ) }", "^ ( numof . x s )"),
}
# (Helpers of the prelude that put a parameter into an option, which a type with
# no copy cannot do: they are left out for it, and the sources that call them.)
COPIES = re.compile(r"(?:^@|\() (?:wrap|wrapr|mix|either) ", re.M)

PRELUDE = """$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Tr { Leaf i Node String Row ( Vec Tr ) }
: R { i n String s }
: Nc { i n String s }
: ~ i g_ends 0
% Drop Nc { @ drop Nc x → v { = g_ends + g_ends + . x n ( string_len . x s ) } }
: ~ i g_made 0
: ~ i g_last 0
: ~ i g_sum 0
@ txt → String {
    = g_made + g_made 1
    : String t ( string_from `a text long enough for a block of its own ` )
    ( string_push_int t g_made )
    ^ t
}
@ numof String t → i { ^ ? < ( string_len t ) 43 0 ( nurl_str_to_int ( nurl_str_slice ( string_data t ) 42 - ( string_len t ) 42 ) ) }
@ mkvs → ( Vec String ) { : ( Vec String ) a ( vec_new [String] ) ( vec_push [String] a ( txt ) ) ^ a }
: PV { i n V f }
: QV { i n ( Vec V ) v }
: | EV { None One V Two V V }
: RV { i n PV p EV e ?V o }
: SV { i n ?PV o }
@ mk → V { ^ MK }
@ nw → V { ^ NW }
@ num V x → i { LEN }
@ saw V x → v { = g_last ( num x ) = g_sum + g_sum g_last }
@ ate sink V x → i { ^ ( num x ) }
@ mkv → ( Vec V ) { : ( Vec V ) a ( vec_new [V] ) ( vec_push [V] a ( mk ) ) ^ a }
@ mkvv → ( Vec ( Vec V ) ) { : ( Vec ( Vec V ) ) a ( vec_new [( Vec V )] ) ( vec_push [( Vec V )] a ( mkv ) ) ^ a }
@ mkvp → ( Vec PV ) { : ( Vec PV ) a ( vec_new [PV] ) ( vec_push [PV] a ( mkp ) ) ^ a }
@ mkvr → ( Vec RV ) { : ( Vec RV ) a ( vec_new [RV] ) ( vec_push [RV] a ( mkrv ) ) ^ a }
@ mkrv → RV { ^ @ RV { 1 ( mkp ) ( mke ) ( mko ) } }
@ mksv → SV { ^ @ SV { 1 @ ?PV { T ( mkp ) } } }
@ mkve → ( Vec EV ) { : ( Vec EV ) a ( vec_new [EV] ) ( vec_push [EV] a ( mke ) ) ^ a }
@ mkp → PV { ^ @ PV { 1 ( mk ) } }
@ mke → EV { ^ @ EV { Two ( mk ) ( mk ) } }
@ mko → ?V { ^ @ ?V { T ( mk ) } }
@ mkr → !V i { ^ @ !V i { T ( mk ) } }
@ first ( Vec V ) v → V { ^ ( vec_at [V] v 0 ) }
@ ident V x → V { ^ x }
@ wrap V x → ?V { ^ @ ?V { T x } }
@ wrapr V x i k → !V i { ? > k 5 { ^ @ !V i { F k } } {} ^ @ !V i { T x } }
@ mix V x i k → !V i { ? > k 0 { ^ @ !V i { T ( mk ) } } {} ^ @ !V i { T x } }
@ either V a V b i k → ?V { ? > k 0 { ^ @ ?V { T a } } {} ^ @ ?V { T b } }
@ some ( Vec V ) v i k → ?V { ? > k 0 { ^ @ ?V { T ( mk ) } } {} ^ ( vec_get [V] v 0 ) }
@ inner EV e → V { ?? e { None → {} One a → { ^ a } Two a b → { ^ b } } ^ ( nw ) }
"""

# source: a body in which `@@ x` is where the target takes the lent `x` on.
# `pv` is a parameter, a Vec of one value, and `h` one, a value; both are the
# caller's. Of two uses, two targets.
SOURCES = {
    # an element of a Vec
    "loop": ": ( Vec V ) v ( mkv ) ~ s v { @@ s }",
    "looptmp": "~ s ( mkv ) { @@ s }",
    "loop2": ": ( Vec ( Vec V ) ) vv ( mkvv ) ~ r vv { ~ s r { @@ s } }",
    "loopget": ": ( Vec ( Vec V ) ) vv ( mkvv ) ~ r vv { ?? ( vec_get [V] r 0 ) { T s → { @@ s } F → {} } }",
    "loopfld": ": QV w @ QV { 1 ( mkv ) } ~ s . w v { @@ s }",
    "looppf": ": ( Vec PV ) v ( mkvp ) ~ e v { @@ . e f }",
    "loopid": ": ( Vec V ) v ( mkv ) ~ s v { : V q ( ident s ) @@ q }",
    "get": ": ( Vec V ) v ( mkv ) ?? ( vec_get [V] v 0 ) { T s → { @@ s } F → {} }",
    "at": ": ( Vec V ) v ( mkv ) : V s ( vec_at [V] v 0 ) @@ s",
    "atat": ": ( Vec ( Vec V ) ) vv ( mkvv ) : ( Vec V ) a ( vec_at [( Vec V )] vv 0 ) : V s ( vec_at [V] a 0 ) @@ s",
    "atpf": ": ( Vec PV ) v ( mkvp ) : PV e ( vec_at [PV] v 0 ) : V s . e f @@ s",
    "fst": ": ( Vec V ) v ( mkv ) : V s ( first v ) @@ s",
    # a value a join picks
    "joinn": ": V a ( mk ) : V b ( mk ) : V s ? > k 0 a b @@ s",
    "joinl": ": ( Vec V ) v ( mkv ) : V s ? > k 0 ( vec_at [V] v 0 ) ( mk ) @@ s",
    # a payload
    "pl2": ": EV e ( mke ) ?? e { None → {} One a → { @@ a } Two a b → { @@ b } }",
    "pl2tmp": "?? ( mke ) { None → {} One a → { @@ a } Two a b → { @@ b } }",
    "pl12": ": EV e ( mke ) ?? e { None → {} One a → { @@ a } Two a b → { { @@ a } { @@ b } } }",
    "pl2q": ": EV e ( mke ) ?? e { None → {} One a → { @@ a } Two a b → { : V q b @@ q } }",
    "plvec": ": ( Vec EV ) v ( mkve ) ~ e v { ?? e { None → {} One a → { @@ a } Two a b → { @@ b } } }",
    "plat": ": ( Vec EV ) v ( mkve ) ?? ( vec_at [EV] v 0 ) { None → {} One a → { @@ a } Two a b → { @@ b } }",
    "plcall": ": EV e ( mke ) : V s ( inner e ) @@ s",
    "optb": ": ?V e ( mko ) ?? e { T s → { @@ s } F → {} }",
    "optt": "?? ( mko ) { T s → { @@ s } F → {} }",
    "rest": "?? ( mkr ) { T s → { @@ s } F x → {} }",
    # what a call lends on one path and makes on the other
    "mix": ": ( Vec V ) v ( mkv ) ?? ( mix ( vec_at [V] v 0 ) k ) { T s → { @@ s } F x → {} }",
    "mixn": ": ( Vec V ) v ( mkv ) ?? ( mix ( vec_at [V] v 0 ) - 0 k ) { T s → { @@ s } F x → {} }",
    "mixb": ": ( Vec V ) v ( mkv ) : !V i e ( mix ( vec_at [V] v 0 ) k ) ?? e { T s → { @@ s } F x → {} }",
    "mixbn": ": ( Vec V ) v ( mkv ) : !V i e ( mix ( vec_at [V] v 0 ) - 0 k ) ?? e { T s → { @@ s } F x → {} }",
    # …an option of an element: on the spot, bound, under a `: ~` name, joined
    "some": ": ( Vec V ) v ( mkv ) ?? ( some v k ) { T s → { @@ s } F → {} }",
    "somen": ": ( Vec V ) v ( mkv ) ?? ( some v - 0 k ) { T s → { @@ s } F → {} }",
    "someb": ": ( Vec V ) v ( mkv ) : ?V e ( some v k ) ?? e { T s → { @@ s } F → {} }",
    "somebn": ": ( Vec V ) v ( mkv ) : ?V e ( some v - 0 k ) ?? e { T s → { @@ s } F → {} }",
    "somem": ": ( Vec V ) v ( mkv ) : ~ ?V e ( some v - 0 k ) ?? e { T s → { @@ s } F → {} }",
    "somej": ": ( Vec V ) v ( mkv ) : V q ?? ( some v - 0 k ) { T s → s F → ( nw ) } @@ q",
    "somebj": ": ( Vec V ) v ( mkv ) : ?V e ( some v - 0 k ) : V q ?? e { T s → s F → ( nw ) } @@ q",
    "nest": ": ( Vec V ) v ( mkv ) ?? ( wrap ( vec_at [V] v 0 ) ) { T s → { @@ s } F → {} }",
    "nestn": ": ( Vec PV ) v ( mkvp ) ?? ( mix . ( vec_at [PV] v 0 ) f - 0 k ) { T s → { @@ s } F x → {} }",
    "nestj": ": ( Vec V ) v ( mkv ) : V q ?? ( wrap ( vec_at [V] v 0 ) ) { T s → s F → ( nw ) } @@ q",
    "mixj": ": ( Vec V ) v ( mkv ) : V q ?? ( mix ( vec_at [V] v 0 ) - 0 k ) { T s → s F x → ( nw ) } @@ q",
    "nestc": ": ( Vec V ) v ( mkv ) : V q ( ident ( ident ( vec_at [V] v 0 ) ) ) @@ q",
    # a field of what is lent on one path and owned on the other
    "jpf": ": ( Vec PV ) v ( mkvp ) : PV e ? > k 0 ( vec_at [PV] v 0 ) ( mkp ) : V s . e f @@ s",
    "jpfn": ": ( Vec PV ) v ( mkvp ) : PV e ? > k 0 ( mkp ) ( vec_at [PV] v 0 ) : V s . e f @@ s",
    "jpfd": ": ( Vec PV ) v ( mkvp ) : PV e ? > k 0 ( mkp ) ( vec_at [PV] v 0 ) @@ . e f",
    # a field of what a call lends
    "tf": ": ( Vec PV ) v ( mkvp ) @@ . ( vec_at [PV] v 0 ) f",
    "tfq": ": ( Vec PV ) v ( mkvp ) : V s . ( vec_at [PV] v 0 ) f @@ s",
    "tff": ": ( Vec RV ) v ( mkvr ) @@ . . ( vec_at [RV] v 0 ) p f",
    "tffq": ": ( Vec RV ) v ( mkvr ) : V s . . ( vec_at [RV] v 0 ) p f @@ s",
    "tfm": ": ( Vec RV ) v ( mkvr ) ?? . ( vec_at [RV] v 0 ) e { None → {} One a → { @@ a } Two a b → { @@ b } }",
    "tfo": ": ( Vec RV ) v ( mkvr ) ?? . ( vec_at [RV] v 0 ) o { T s → { @@ s } F → {} }",
    "tfi": ": ( Vec PV ) v ( mkvp ) : V s ( ident . ( vec_at [PV] v 0 ) f ) @@ s",
    # a field
    "fld": ": PV p ( mkp ) @@ . p f",
    "fldq": ": PV p ( mkp ) : V s . p f @@ s",
    # a payload of an option in such a field, by a match or by its place; the
    # option bound first; a field of the payload
    "ofl": ": RV w ( mkrv ) ?? . w o { T s → { @@ s } F → {} }",
    "ofq": ": RV w ( mkrv ) ?? . w o { T s → { : V q s @@ q } F → {} }",
    "ofb": ": RV w ( mkrv ) : ?V e . w o ?? e { T s → { @@ s } F → {} }",
    "ofj": ": RV w ( mkrv ) : V q ?? . w o { T s → s F → ( nw ) } @@ q",
    "off": ": SV w ( mksv ) ?? . w o { T s → { @@ . s f } F → {} }",
    "ofel": ": ( Vec RV ) v ( mkvr ) : RV w ( vec_at [RV] v 0 ) ?? . w o { T s → { @@ s } F → {} }",
    "oflo": ": ( Vec RV ) v ( mkvr ) ~ w v { ?? . w o { T s → { @@ s } F → {} } }",
    "ofelq": ": ( Vec RV ) v ( mkvr ) : RV w ( vec_at [RV] v 0 ) : ?V e . w o ?? e { T s → { @@ s } F → {} }",
    "ofat": ": RV w ( mkrv ) @@ . . w o 1",
    "opat": ": ?V e ( mko ) @@ . e 1",
    "opatf": ": SV w ( mksv ) @@ . . . w o 1 f",
    "opatt": ": V s . ( mko ) 1 @@ s",
    # part of a parameter
    "par": "~ s pv { @@ s }",
    "parget": "?? ( vec_get [V] pv 0 ) { T s → { @@ s } F → {} }",
    "parq": ": V q ( vec_at [V] pv 0 ) @@ q",
    # under a name that hides its owner's, or another binding's
    "patget": ": ( Vec V ) s ( mkv ) ?? ( vec_get [V] s 0 ) { T s → { @@ s } F → {} }",
    "letat": ": ( Vec V ) s ( mkv ) ? T { : V s ( vec_at [V] s 0 ) @@ s } {}",
    "letfst": ": ( Vec V ) s ( mkv ) ? T { : V s ( first s ) @@ s } {}",
    "loops": ": ( Vec V ) s ( mkv ) ~ s s { @@ s }",
    "opts": ": ?V s ( mko ) ?? s { T s → { @@ s } F → {} }",
    "flds": ": PV s ( mkp ) ? T { : V s . s f @@ s } {}",
    "pls": ": EV s ( mke ) ?? s { None → {} One s → { @@ s } Two a s → { @@ s } }",
    "patat": ": ( Vec EV ) s ( mkve ) ?? ( vec_at [EV] s 0 ) { None → {} One s → { @@ s } Two a s → { @@ s } }",
    "loopgets": ": ( Vec ( Vec V ) ) s ( mkvv ) ~ s s { ?? ( vec_get [V] s 0 ) { T s → { @@ s } F → {} } }",
    "otherout": ": PV s ( mkp ) ? T { : ( Vec V ) v ( mkv ) ~ s v { @@ s } } {}",
    "otherarm": ": EV e ( mke ) : ( Vec V ) v ( mkv ) ?? e { None → {} One s → { @@ s } Two a s → { ? T { : V s ( vec_at [V] v 0 ) @@ s } {} } }",
    "otherget": ": V s ( mk ) : ( Vec V ) v ( mkv ) ?? ( vec_get [V] v 0 ) { T s → { @@ s } F → {} }",
    "swapint": ": ( Vec V ) v ( mkv ) ?? ( vec_get [V] v 0 ) { T s → { ? T { : i v 3 @@ s } {} } F → {} }",
    "swap": ": ( Vec V ) v ( mkv ) ?? ( vec_get [V] v 0 ) { T s → { ? T { : ( Vec V ) v ( vec_new [V] ) @@ s } {} } F → {} }",
    "same": ": ( Vec V ) v ( mkv ) ? T { : V s ( vec_at [V] v 0 ) ? T { : V s s @@ s } {} } {}",
    "letid": ": V s ( mk ) ? T { : V s ( ident s ) @@ s } {}",
    "letown": ": V s ( mk ) ? T { : V s s @@ s } {}",
    "three": ": ( Vec ( Vec V ) ) s ( mkvv ) ?? ( vec_get [( Vec V )] s 0 ) { T s → { ?? ( vec_get [V] s 0 ) { T s → { @@ s } F → {} } } F → {} }",
    "jpat": ": ( Vec V ) s ( mkv ) ? T { : V q ?? ( vec_get [V] s 0 ) { T s → s F → ( nw ) } @@ q } {}",
    "jpatn": ": ( Vec V ) v ( mkv ) ? T { : V q ?? ( vec_get [V] v 0 ) { T s → s F → ( nw ) } @@ q } {}",
    "jopt": ": ?V s ( mko ) ? T { : V q ?? s { T s → s F → ( nw ) } @@ q } {}",
    "joptn": ": ?V e ( mko ) ? T { : V q ?? e { T s → s F → ( nw ) } @@ q } {}",
    "parpat": "?? ( vec_get [V] pv 0 ) { T pv → { @@ pv } F → {} }",
    "parloop": "~ pv pv { @@ pv }",
    "parlet": "? T { : V pv ( vec_at [V] pv 0 ) @@ pv } {}",
    # what a call hands back of the very binding it is stored in
    "selfid": "{ : V s ( ident oo ) @@ s }",
    "selfopt": "?? ( wrap oo ) { T s → { @@ s } F → {} }",
    "selfoptb": ": ?V e ( wrap oo ) ?? e { T s → { @@ s } F → {} }",
    "selfres": "?? ( wrapr oo k ) { T s → { @@ s } F x → {} }",
    "selfresb": ": !V i e ( wrapr oo k ) ?? e { T s → { @@ s } F x → {} }",
    "selfmix": "?? ( mix oo k ) { T s → { @@ s } F x → {} }",
    "selfmixb": ": !V i e ( mix oo k ) ?? e { T s → { @@ s } F x → {} }",
    "selfmixn": ": !V i e ( mix oo - 0 k ) ?? e { T s → { @@ s } F x → {} }",
    "selfor": "?? ( either oo h k ) { T s → { @@ s } F → {} }",
    "selforb": ": ?V e ( either h oo k ) ?? e { T s → { @@ s } F → {} }",
    # a parameter, and a name that hides one
    "hbase": "? T { @@ h } {}",
    "hid": "? T { : V h ( ident h ) @@ h } {}",
    "hbor": "? T { : V h h @@ h } {}",
    "hown": "? T { : V h ( mk ) @@ h } {}",
    "hpat": ": ( Vec V ) v ( mkv ) ?? ( vec_get [V] v 0 ) { T h → { @@ h } F → {} }",
    "hloop": ": ( Vec V ) v ( mkv ) ~ h v { @@ h }",
    "hat": ": ( Vec V ) v ( mkv ) ? T { : V h ( vec_at [V] v 0 ) @@ h } {}",
    "hopt": ": ?V e ( mko ) ?? e { T h → { @@ h } F → {} }",
    "hpl": ": EV e ( mke ) ?? e { None → {} One h → { @@ h } Two a h → { @@ h } }",
    "hfld": ": PV p ( mkp ) ? T { : V h . p f @@ h } {}",
    "hpar": "?? ( vec_get [V] pv 0 ) { T h → { @@ h } F → {} }",
    "hparat": "? T { : V h ( vec_at [V] pv 0 ) @@ h } {}",
    "hcall": ": EV e ( mke ) ? T { : V h ( inner e ) @@ h } {}",
    "hjoin": ": ( Vec V ) v ( mkv ) ? T { : V h ?? ( vec_get [V] v 0 ) { T h → h F → ( nw ) } @@ h } {}",
}

# target: what `gg` or `go` returns, and its body. `[[ … X … ]]` goes where the
# source has `@@ x`, with the lent `x` for X; the statement that takes it on is
# told of it first, `( saw X )`. NEW: `oo` starts empty; the others that name it
# start it with a value of its own, kept where k is 0. What `go` returns is the
# number of the value it ends with, or the sum of those it gave to `ate`.
NEW = ": ~ V oo ( nw ) "
OWN = ": ~ V oo ( mk ) ( saw oo ) "
TAKES = re.compile(r"= oo X|= \. r f X|= n \+ n \( ate X|: ~? ?V zz X|\^ X|\^ @ \S+ { \w+ X")
TARGETS = {
    # stored in a binding that outlives the owner
    "arm": ("i", NEW + "? > k 0 { [[ = oo X ]] } {} ^ ( num oo )"),
    "loopa": ("i", NEW + ": ~ i n 0 ~ < n 2 { [[ = oo X ]] = n + n 1 } ^ ( num oo )"),
    "flat": ("i", NEW + "[[ = oo X ]] ^ ( num oo )"),
    "ret": ("V", NEW + "[[ = oo X ]] ^ oo"),
    "retblk": ("V", NEW + "{ [[ = oo X ]] } ^ oo"),
    "eat": ("i", NEW + "{ [[ = oo X ]] } ^ ( ate oo )"),
    "eatflat": ("i", NEW + "[[ = oo X ]] ^ ( ate oo )"),
    "push": ("i", NEW + ": ( Vec V ) z ( vec_new [V] ) { [[ = oo X ( vec_push [V] z oo ) ]] } ^ ( num ( vec_at [V] z - ( vec_len [V] z ) 1 ) )"),
    "inout": ("io", "[[ = oo X ]]"),
    "cap": ("i", NEW + ": ( @ v ) f \\ → v { [[ = oo X ]] } ( f ) ^ ( num oo )"),
    "fset": ("i", ": ~ PV r @ PV { 1 ( nw ) } { [[ = . r f X ]] } ^ ( num . r f )"),
    # given another name, and moved on
    "leat": ("i", ": ~ i n 0 [[ : V zz X = n + n ( ate zz ) ]] ^ n"),
    "lleat": ("i", ": ~ i n 0 [[ : V zz X : V yy zz = n + n ( ate yy ) ]] ^ n"),
    "mleat": ("i", ": ~ i n 0 [[ : ~ V zz X = n + n ( ate zz ) ]] ^ n"),
    "deat": ("i", ": ~ i n 0 [[ = n + n ( ate X ) ]] ^ n"),
    "lpush": ("i", ": ( Vec V ) z ( vec_new [V] ) [[ : V zz X ( vec_push [V] z zz ) ]] ^ ( num ( vec_at [V] z - ( vec_len [V] z ) 1 ) )"),
    # handed back
    "lret": ("V", "[[ : V zz X ^ zz ]] ^ ( nw )"),
    "mlret": ("V", "[[ : ~ V zz X ^ zz ]] ^ ( nw )"),
    "dret": ("V", "[[ ^ X ]] ^ ( nw )"),
    "lit": ("PV", "[[ ^ @ PV { 1 X } ]] ^ @ PV { 0 ( nw ) }"),
    "olit": ("?V", "[[ ^ @ ?V { T X } ]] ^ @ ?V { F }"),
    "elit": ("EV", "[[ ^ @ EV { One X } ]] ^ @ EV { None }"),
    # stored in a binding that has a value of its own on the other path
    "mread": ("i", OWN + "? > k 0 { [[ = oo X ]] } {} ^ ( num oo )"),
    "mret": ("V", OWN + "? > k 0 { [[ = oo X ]] } {} ^ oo"),
    "meat": ("i", OWN + "? > k 0 { [[ = oo X ]] } {} ^ ( ate oo )"),
    "mpush": ("i", ": ( Vec V ) z ( vec_new [V] ) " + OWN + "? > k 0 { [[ = oo X ]] } {} ( vec_push [V] z oo ) ^ ( num ( vec_at [V] z 0 ) )"),
    "mlit": ("PV", OWN + "? > k 0 { [[ = oo X ]] } {} ^ @ PV { 1 oo }"),
    "molit": ("?V", OWN + "? > k 0 { [[ = oo X ]] } {} ^ @ ?V { T oo }"),
    "mre": ("i", OWN + "? > k 0 { [[ = oo X ]] } {} = oo ( mk ) ( saw oo ) ^ ( num oo )"),
    "mfs": ("i", ": ~ PV r ( mkp ) " + OWN + "? > k 0 { [[ = oo X ]] } {} = . r f oo ^ ( num . r f )"),
    "mcap": ("i", OWN + ": ( @ v ) f \\ → v { ? > k 0 { [[ = oo X ]] } {} } ( f ) ( f ) ^ ( num oo )"),
    "mflr": ("V", OWN + "[[ ? > k 0 { = oo X } {} ]] ^ oo"),
    "mfle": ("i", OWN + "[[ ? > k 0 { = oo X } {} ]] ^ ( ate oo )"),
    "mflp": ("PV", OWN + "[[ ? > k 0 { = oo X } {} ]] ^ @ PV { 1 oo }"),
    "mloop": ("i", OWN + ": ~ i n 0 ~ < n 3 { ? == n k { [[ = oo X ]] } { ? == n 2 { = oo ( mk ) ( saw oo ) } {} } = n + n 1 } ^ ( ate oo )"),
    "mloopr": ("V", OWN + ": ~ i n 0 ~ < n 3 { ? == n k { [[ = oo X ]] } { ? == n 2 { = oo ( mk ) ( saw oo ) } {} } = n + n 1 } ^ oo"),
    "mq": ("V", OWN + "? > k 0 { [[ = oo X ]] } {} : V z oo ^ z"),
    "mqe": ("i", OWN + "? > k 0 { [[ = oo X ]] } {} : V z oo ^ ( ate z )"),
    "mio": ("io", "? > k 0 { [[ = oo X ]] } {}"),
}
# (A `vec_get` payload given to a `sink` by its own name is taken out of its
# slot, which is left empty.)
TAKEN = {(s, "deat") for s in ("parget", "parpat", "hpar")}
# (Two uses in a row that each end in a return, or in a function's end.)
SKIP = {("pl12", t) for t in ("lret", "mlret", "dret", "lit", "olit", "elit")}
# (`oo` lent out of itself: where it has a value to begin with.)
SKIP |= {(s, t) for s in SOURCES if s.startswith("self") for t in TARGETS if OWN not in TARGETS[t][1] and TARGETS[t][0] != "io"}

PARAMS = "i k ( Vec V ) pv V h"
ARGS = "k pv h"
READ = {
    "V": ": V r ( gg_# %s ) ^ ( num r )" % ARGS,
    "io": ": ~ V r ( mk ) ( saw r ) ( gg_# %s r ) ^ ( num r )" % ARGS,
    "PV": ": PV r ( gg_# %s ) ^ ( num . r f )" % ARGS,
    "?V": "?? ( gg_# %s ) { T r → { ^ ( num r ) } F → { ^ 0 } }" % ARGS,
    "EV": "?? ( gg_# %s ) { None → { ^ 0 } One r → { ^ ( num r ) } Two a b → { ^ 0 } }" % ARGS,
}


def of_kind(text, kind):
    v, mk, nw, ln = KINDS[kind]
    if kind == "noc":
        text = "".join(l for l in text.splitlines(True) if not (l.startswith("@ ") and COPIES.match(l)))
    text = text.replace("MK", mk).replace("NW", nw).replace("LEN", ln)
    return re.sub(r"\bV\b", lambda _: v, text)


def functions(source, target):
    """The functions of one form, named for its target: `go_T`, maybe `gg_T`."""
    ret, body = TARGETS[target]
    marked = re.search(r"\[\[ (.*) \]\]", body).group(1)
    use, n = TAKES.subn(lambda m: "( saw X ) " + m.group(0), marked, count=1)
    assert n == 1, target
    lent = r"@@ (\. \. \. \w+ \w+ \w+ \w+|\. \. \w+ \w+ \w+|\. \. \( [^()]* \) \w+ \w+|\. \( [^()]* \) \w+|\. \w+ \w+|\w+)"
    taken = re.sub(lent, lambda m: re.sub(r"\bX\b", lambda _: m.group(1), use), SOURCES[source])
    body = body.replace("[[ " + marked + " ]]", taken)
    if ret == "i":
        return "@ go_# %s → i { %s }\n" % (PARAMS, body)
    head = "@ gg_# %s%s → %s { %s }\n" % (
        PARAMS, " inout V oo" if ret == "io" else "", "v" if ret == "io" else ret, body)
    return head + "@ go_# %s → i { %s }\n" % (PARAMS, READ[ret])


def runner(source, target):
    """Calls the form. What it took on, and what lent it, must be what it was.
    (With k 0, only one whose binding starts with a value must have one then: the
    others may have taken nothing. What takes the element out finds none the next
    time.)"""
    keeps = OWN in TARGETS[target][1] or target == "mio"
    out = ["@ run_# → v { : V hh ( mk ) : ( Vec V ) pv ( mkv ) : i nh ( num hh ) : i np ( num ( vec_at [V] pv 0 ) )"]
    made = "g_sum" if "= n + n ( ate" in TARGETS[target][1] else "g_last"
    taken = (source, target) in TAKEN
    for nth, k in enumerate((1, 0, 1)):
        has = (k or keeps) and not (nth and taken)
        out.append("= g_sum 0 = g_last 0 ( %s `#` ( go_# %d pv hh ) %s )" % ("want" if has else "still", k, made))
    left = "0" if taken else "np"
    out.append("( still `# pv` ( num ( vec_at [V] pv 0 ) ) %s ) ( still `# h` ( num hh ) nh ) }" % left)
    return " ".join(out) + "\n"


WANT = """@ still s what i n i was → v {
    ? != n was { ( nurl_eprint `lend_forms: ` ) ( nurl_eprint what ) ( nurl_eprint ` is not the value it was: ` ) ( nurl_eprint_int n ) ( nurl_eprint ` for ` ) ( nurl_eprintln_int was ) } {}
}
@ want s what i n i made → v { ( still what n made ) ? == n 0 { ( nurl_eprint `lend_forms: ` ) ( nurl_eprint what ) ( nurl_eprintln ` lost its value` ) } {} }
"""
FINDING = re.compile(r"(?:Address|UndefinedBehavior)Sanitizer: (?!DEADLYSIGNAL|CHECK)([\w-]+)|(runtime error): |lend_forms: .* (is not the value|lost its value)")
# A finding in one word, as lend_forms.refused lists it.
FAULT = {"attempting": "double-free", "runtime error": "undefined", "is not the value": "changed", "lost its value": "lost"}
AGAIN = "again"
LIMIT = 300  # seconds the compiler, the linker and a program may each run
NAMED = re.compile(r"\b(?:run|go|gg)_(\w+)")


def check(kind, source, targets, out):
    """The verdict of each target: `clean`, `refused …`, `faults …` with each
    fault in a word, or why there is none.
    A run that does not reach its end says nothing of the leaks of any form: the
    others are run again without the one it stopped in."""
    verdict, todo, nth = {}, list(targets), itertools.count(1)
    while todo:
        got = run_program(kind, source, todo, out, nth)
        again = [t for t in todo if got.get(t) == AGAIN]
        verdict.update((t, v) for t, v in got.items() if v != AGAIN)
        if len(again) == len(todo):
            verdict.update((t, "NO VERDICT, the run did not reach its end") for t in again)
            break
        todo = again
    return verdict


def run_program(kind, source, targets, out, nth):
    verdict, todo = {}, list(targets)
    while todo:
        base = os.path.join(out, "%s.%s.%d" % (kind, source, next(nth)))
        text = of_kind(PRELUDE + WANT, kind)
        owner = {}
        for t in todo:
            part = of_kind(functions(source, t) + runner(source, t), kind).replace("#", t)
            line = text.count("\n") + 1
            for i in range(part.count("\n")):
                owner[line + i] = t
            text += part
        text += "@ main → i {\n" + "".join("    ( nurl_eprintln `== %s` ) ( run_%s )\n" % (t, t) for t in todo) + "    ( nurl_eprintln `== all` )\n    ^ 0\n}\n"
        with open(base + ".nu", "w") as f:
            f.write(text)
        try:
            with open(base + ".ll", "w") as f:
                c = subprocess.run([NURLC, "--sanitize-address", base + ".nu"], cwd=ROOT, stdout=f, timeout=LIMIT,
                                   stderr=subprocess.PIPE, text=True, env=dict(os.environ, NURL_STDLIB=ROOT))
        except subprocess.TimeoutExpired:
            return dict(verdict, **{t: "NO VERDICT, the compiler did not end in %d s" % LIMIT for t in todo})
        if c.returncode == 0:
            break
        said = {}
        for m in re.finditer(re.escape(os.path.basename(base)) + r"\.nu:(\d+):\d+: error: (.*)", c.stderr):
            said.setdefault(owner.get(int(m.group(1))), m.group(2))
        said.pop(None, None)
        if not said:
            for t in todo:
                verdict[t] = "NO VERDICT, the compiler said: " + c.stderr.strip()[:200].replace("\n", " ")
            return verdict
        for t, m in said.items():
            verdict[t] = "refused " + m
            todo.remove(t)
    if not todo:
        return verdict
    try:
        ld = subprocess.run([CLANG, "-O0", "-fsanitize=address,undefined", "-fsanitize-recover=all", "-Wno-override-module",
                             base + ".ll", RUNTIME, "-lm", "-lpthread", "-ldl", "-o", base + ".x"],
                            capture_output=True, text=True, timeout=LIMIT)
    except subprocess.TimeoutExpired:
        return dict(verdict, **{t: "NO VERDICT, clang did not end in %d s" % LIMIT for t in todo})
    if ld.returncode:
        return dict(verdict, **{t: "NO VERDICT, clang said: " + ld.stderr[:200] for t in todo})
    # (LSan's scan of the dead stack and the registers is off, as in
    # holes/check.sh: a pointer left there hid a leak. A leak is told by the
    # functions it was allocated under, so the unwinder is the slow one.)
    env = dict(os.environ, LSAN_OPTIONS="use_stacks=0:use_registers=0",
               ASAN_OPTIONS="halt_on_error=0:detect_leaks=1:detect_stack_use_after_return=1:fast_unwind_on_malloc=0")
    # (A file, not a pipe: what a run cut off had said is kept.)
    try:
        with open(base + ".err", "w") as f:
            r = subprocess.run([base + ".x"], env=env, stdout=subprocess.DEVNULL, stderr=f, timeout=LIMIT)
    except subprocess.TimeoutExpired:
        return dict(verdict, **{t: "NO VERDICT, the run did not end in %d s" % LIMIT for t in todo})
    finally:
        os.unlink(base + ".x")
    with open(base + ".err", errors="replace") as f:
        err = f.read()
    run, _, leaks = err.partition("LeakSanitizer")
    now, found = None, collections.defaultdict(set)
    for line in run.split("\n"):
        if line == "== all":
            now = "all"
        elif line.startswith("== ") and line[3:] in todo:
            now = line[3:]
        m = FINDING.search(line)
        if m and now and "SUMMARY" not in line:
            said = m.group(1) or m.group(2) or m.group(3)
            found[now].add(FAULT.get(said, said))
    if now != "all":
        # (No verdict for the rest: LSan reports at the end.)
        last = ([l for l in run.split("\n") if l.strip()] or [""])[-1]
        # (The form it stopped in: the sanitizer's fault where that ended it, as
        # a double free does, and `aborted`: the rest of its checks did not run.
        # Whatever else did, a finding on the way there does not stand for them.)
        if now and now in found and re.fullmatch(r"==\d+==ABORTING", last):
            found[now].add("aborted")
        # (Each of the others runs again, one with a finding too: what it leaks
        # has not been looked for.)
        verdict.update((t, faults(found[t]) if t == now and t in found else AGAIN) for t in todo)
        if now and "aborted" not in found.get(now, ()):
            verdict[now] = "stopped before its end, exit status %d: %s" % (r.returncode, " ".join(sorted(found.get(now, ()))) or last[:120])
        return verdict
    # (A scan for leaks that broke off, a signal, or an end nothing here explains
    # says nothing of any form's leaks.)
    if "encountered a fatal error" in leaks or r.returncode < 0 or r.returncode and not found and "leak of" not in leaks:
        last = ([l for l in err.split("\n") if l.strip()] or [""])[-1]
        return dict(verdict, **{t: "NO VERDICT, the scan for leaks did not end, exit status %d: %s" % (r.returncode, last[:120])
                                for t in todo})
    for block in re.split(r"\n(?=(?:Direct|Indirect) leak)", leaks):
        if "leak of" in block:
            m = NAMED.search(block)
            found[m.group(1) if m else "all"].add("leak")
    verdict.update((t, faults(found[t]) if t in found else "clean") for t in todo)
    if "all" in found:
        verdict["?"] = faults(found["all"])
    return verdict


def faults(found):
    return "faults " + " ".join(sorted(found))


def main():
    global RUNTIME
    ap = argparse.ArgumentParser(usage=__doc__)
    ap.add_argument("--only", default="")
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--keep")
    ap.add_argument("--write-refused", action="store_true")
    a = ap.parse_args()
    if a.write_refused and a.only:
        ap.error("--write-refused writes the whole list: not with --only")
    groups = collections.defaultdict(list)
    for k in KINDS:
        for s in SOURCES:
            for t in TARGETS:
                if (s, t) not in SKIP and not (k == "noc" and COPIES.search(SOURCES[s])) and re.search(a.only, "%s.%s.%s" % (k, s, t)):
                    groups[k, s].append(t)
    # `source.target kind…`, one line for the kinds a form is refused in; a
    # line `open source.target kind… : AGORA-N fault…` is a form known to fail
    # so. (A fault is a word of `FAULT`, `leak` or a sanitizer's own.)
    listed, known = set(), {}
    if os.path.exists(REFUSED):
        for line in open(REFUSED):
            w = line.split("#")[0].split()
            if w and w[0] == "open":
                at = w.index(":")
                known.update({(k, w[1]): (w[at + 1], "faults " + " ".join(sorted(w[at + 2:]))) for k in w[2:at]})
            elif w:
                listed.update((k, w[0]) for k in w[1:])
    with tempfile.TemporaryDirectory() as tmp:
        out = a.keep or tmp
        os.makedirs(out, exist_ok=True)
        out = os.path.realpath(out)
        RUNTIME = os.path.join(out, "runtime_san.o")
        subprocess.run([CLANG, "-c", "-O1", "-g", "-fsanitize=address,undefined", "-fno-omit-frame-pointer",
                        os.path.join(ROOT, "stdlib", "runtime.c"), "-o", RUNTIME], check=True, cwd=ROOT)
        with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
            jobs = {g: pool.submit(check, g[0], g[1], ts, out) for g, ts in groups.items()}
            got = {(g[0], g[1] + "." + t): v for g, j in jobs.items() for t, v in j.result().items()}
    count = collections.Counter()
    bad = 0
    for (k, f), v in sorted(got.items()):
        kind = v.split()[0]
        task, usual = known.get((k, f), ("", ""))
        wrong = ""
        if kind == "refused":
            if not a.write_refused and (k, f) not in listed:
                wrong = "newly refused: " + v[8:]
            elif not a.write_refused and task:
                wrong = "refused and open (%s): lend_forms.refused has it twice" % task
        elif kind == "clean":
            if not a.write_refused and (k, f) in listed:
                wrong = "no longer refused: take it out of lend_forms.refused"
            elif not a.write_refused and task:
                wrong = "clean now: take it out of the open ones of %s in lend_forms.refused" % task
        elif kind == "faults" and v == usual:
            kind = "open"
        else:
            wrong = v + (", and %s is open for %s" % (task, usual) if task else "")
            kind = "FAIL"
        count[kind] += 1
        if wrong:
            bad += 1
            print("%s.%s: %s" % (k, f, wrong[:230]))
    print("lend_forms: %d forms: %s" % (len(got), ", ".join("%d %s" % (n, k) for k, n in sorted(count.items()))))
    if a.write_refused and bad:
        print("lend_forms: %s is left as it was" % os.path.relpath(REFUSED, ROOT))
    elif a.write_refused:
        forms, still = collections.defaultdict(list), collections.defaultdict(list)
        for k in KINDS:
            for (k2, f), v in got.items():
                if k2 == k and v.startswith("refused"):
                    forms[f].append(k)
                elif k2 == k and v.startswith("faults"):
                    still[f, known[k, f][0], v[7:]].append(k)
        head = [l for l in open(REFUSED) if l.startswith("#")] if os.path.exists(REFUSED) else []
        with open(REFUSED, "w") as out_f:
            out_f.writelines(head)
            for (f, task, fault), ks in sorted(still.items()):
                out_f.write("open %s %s : %s %s\n" % (f, " ".join(ks), task, fault))
            for f in sorted(forms):
                out_f.write("%s %s\n" % (f, " ".join(forms[f])))
    sys.exit(min(bad, 255))


if __name__ == "__main__":
    main()
