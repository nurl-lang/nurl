#!/usr/bin/env python3
"""own_parts.py: whose is a part that a value was given, or was asked for?

Four families, each a cross of its own axes; a program is one point:

  * literal.VALUE.OWN.LENT.SHAPE.USE - a returned literal with a field of its
    own (a closure, an option or a struct of one, a slice) beside one it was
    lent. A struct is dropped whole: its caller owns all of it, or none
    (AGORA-1494);
  * nested.VALUE.WRAP.FIELD.LENT.SHAPE.USE - the lent one stands in a literal
    inside that literal: an option, a struct, an enum's variant (AGORA-1221);
  * field.TYPE.BODY - a copy that borrows its struct is given a field: once,
    twice, in an arm, a loop, a closure's body, before a panic; written back,
    handed back, stored (AGORA-1749);
  * payload.TYPE.SOURCE.USE - a payload read by its number, which is there on
    one run and not on the other: `. o 1`, `. r 2` (AGORA-1501).

Right is: refused, for one of the reasons in REFUSED, or run without a word
from the sanitizers (ASan, LSan) and with as many destructors as values made.

  own_parts.py [--nurlc NURLC] [--root ROOT] [--jobs N] [--only REGEX]
               [--sample N --seed S]
  own_parts.py --show NAME      print a program
  own_parts.py --list           the names

There are some 17,000; --sample draws from them. KNOWN lists, by its task, what
is known to go wrong: a finding once a whole pattern is right, until it goes.
"""
import argparse, collections, concurrent.futures, itertools, os, random, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SANITIZE = {"LSAN_OPTIONS": "use_stacks=0:use_registers=0", "ASAN_OPTIONS": "detect_leaks=1"}

KNOWN = [
    (r"^literal\..*\.enum\.", "AGORA-1707"),
    (r"^nested\.nc\.en\.(num|param)\.(name|call|second)\.", "AGORA-1805"),
    (r"^field\.(nc|p|opt|optp|vec|en|res|nest)\.(param|param2|paramret|clocap)$", "AGORA-1503"),
    (r"^payload\.en\..*\.bindeat$", "AGORA-1503"),
    (r"^payload\.clo\.(error|callerror)\.", "AGORA-1512"),
    (r"^payload\.res\w+\..*\.push$", "AGORA-1517"),
]
REFUSED = ["is used after it was moved", "is used after it was taken out of", "cannot be copied", "is made in the call and released with it", "borrows part of its argument",
           "borrows from", "now would read freed memory", "views a value that has ended", "a view of a value that has ended", "may be a copy of a value another binding keeps", "takes over a part of", "views a value that is released before it leaves", "hands back a view"]

STR, VEC, PANIC = "$ `stdlib/core/string.nu`", "$ `stdlib/core/vec.nu`", "$ `stdlib/std/panic.nu`"
TEXT = "( string_from `a text long enough for the heap` )"
MAKE_VEC = "@ mkv → ( Vec i ) { : ( Vec i ) w ( vec_new [i] ) ( vec_push [i] w 5 ) ^ w }"
MAKE_CLO = "@ mkc i k → ( @ i ) { : ( Vec i ) w ( mkv ) ^ \\ → i { ^ + k ( vec_len [i] w ) } }"


def number(x): return "( nurl_println_int %s )" % x


# ── literal ──────────────────────────────────────────────────────────
VALUES = {"S": ("String", TEXT, "( string_len %s )"), "V": ("( Vec i )", "( mkv )", "( vec_len [i] %s )")}
KINDS = {  # the own field's type, how it is read, another value of it
    "clo": ("( @ i )", ": ( @ i ) g %s " + number("( g )"), "\\ → i { ^ 7 }"), "opt": ("?( @ i )", "?? %s { T g → " + number("( g )") + " F → {} }", "@ ?( @ i ) { F }"),
    "cs": ("Cs", number("( ccs %s )"), "( mkcs k )"), "sli": ("[i", number(". %s length"), "[i | 9]"), "sls": ("[String", number(". %s length"), "[String | ( string_from `x` )]"),
}
OWN = {
    "none": ("clo", "", "\\ → i { ^ 1 }"), "number": ("clo", "", "\\ → i { ^ k }"), "param": ("clo", "", "\\ → i { ^ LEN }"), "local": ("clo", ": ( Vec i ) w ( mkv )", "\\ → i { ^ ( vec_len [i] w ) }"),
    "call": ("clo", "", "( mkc k )"), "lent": ("clo", "", "f"), "name": ("clo", ": ( @ i ) l ( mkc k )", "l"), "part": ("clo", "", ". hh f"), "join": ("clo", "", "? c ( mkc k ) f"),
    "some": ("opt", "", "@ ?( @ i ) { T \\ → i { ^ k } }"), "somecall": ("opt", "", "@ ?( @ i ) { T ( mkc k ) }"), "f": ("opt", "", "@ ?( @ i ) { F }"),
    "struct": ("cs", "", "@ Cs { \\ → i { ^ k } 1 }"), "structcall": ("cs", "", "( mkcs k )"), "structlent": ("cs", "", "hh"),
    "slice": ("sli", "", "[i | 1 2]"), "slicecall": ("sli", "", "( mks )"), "strings": ("sls", "", "[String | ( string_from `an element` )]"),
}
LENT = {"name": ("", "p"), "part": ("", ". x a"), "second": (": TYPE sn p", "sn"), "call": ("", "( id p )"), "callpart": ("", "( id . x a )"), "copy": ("", "( mem_dup p )")}
SHAPES = {
    "ret": ("R", "^ @ R { X Y 1 }"), "swap": ("Q", "^ @ Q { Y X 1 }"), "option": ("?R", "^ @ ?R { T @ R { X Y 1 } }"), "nest": ("O", "^ @ O { @ R { X Y 1 } 1 }"),
    "enum": ("E", "^ @ E { Two X Y }"), "falls": ("R", "@ R { X Y 1 }"), "bound": ("R", ": R zz @ R { X Y 1 } ^ zz"), "arm": ("R", "^ ? c @ R { X Y 1 } @ R { NEW Y2 2 }"),
}


def literal(v, o, l, s, use):
    ty, new, length = VALUES[v]
    kind, before, own = OWN[o]
    kty, read, other = KINDS[kind]
    lb, lx = LENT[l]
    rt, body = SHAPES[s]
    body = re.sub(r"\bY\b", lambda _: own, body.replace("NEW", new).replace("Y2", other).replace("X", lx)).replace("LEN", length % "p")
    parts = lambda r: number(length % (r + " a")) + " " + read % (r + " c")
    call = "( mm c 3 x %s f h )" % ("p" if use == "after" else new)
    took = {"R": ": R r CALL " + parts(". r"), "Q": ": Q r CALL " + parts(". r"), "O": ": O r CALL " + parts(". . r r"), "?R": "?? CALL { T r → { %s } F → {} }" % parts(". r"),
            "E": "?? CALL { Two a b → { %s %s } None → {} }" % (number(length % "a"), read % "b")}[rt].replace("CALL", call)
    return [STR, VEC, "$ `stdlib/core/mem.nu`", ": Cs { ( @ i ) f i n }", ": Tw { %s a i n }" % ty, ": R { %s a %s c i n }" % (ty, kty), ": Q { %s c %s a i n }" % (kty, ty), ": O { R r i n }",
            ": | E { None Two %s %s }" % (ty, kty), MAKE_VEC, MAKE_CLO, "@ mks → [i { ^ [i | 1 2 3] }", "@ mkcs i k → Cs { ^ @ Cs { ( mkc k ) 1 } }", "@ ccs Cs x → i { : ( @ i ) g . x f ^ ( g ) }",
            "@ id %s a → %s { ^ a }" % (ty, ty), "@ mm b c i k Tw x %s p ( @ i ) f Cs hh → %s { %s %s %s }" % (ty, rt, lb.replace("TYPE", ty), before, body),
            "@ go b c → v {", "    : Tw x @ Tw { %s 1 } : %s p %s : ( @ i ) f ( mkc 1 ) : Cs h ( mkcs 2 )" % (new, ty, new), "    { %s }" % took,
            "    %s : i q ( f ) %s" % (number("+ %s ( ccs h )" % (length % ". x a")), number("q")), "    %s" % (number(length % "p") if use == "after" else ""), "}", "@ main → i { ( go T ) ( go F ) ^ 0 }"]


# ── nested ───────────────────────────────────────────────────────────
HELD = {
    "wak": ("Waker", "( waker_new )", "( waker_wake %s )", "$ `stdlib/std/waker.nu`"), "arc": ("( Arc i )", "( arc_new [i] 3 )", number("( arc_get [i] %s )"), "$ `stdlib/std/arc.nu`"),
    "rc": ("( Rc i )", "( rc_new [i] 3 )", number("( rc_get [i] %s )"), "$ `stdlib/std/rc.nu`"), "str": ("String", TEXT, number("( string_len %s )"), ""), "vec": ("( Vec i )", "( mkv )", number("( vec_len [i] %s )"), ""),
    "clo": ("( @ i )", "( mkc 3 )", "( cc %s )", ""), "cs": ("Cs", "@ Cs { ( mkc 3 ) }", "( cc . %s f )", ""), "nc": ("K", "( mkk )", number(". %s n"), ""), "view": ("Vw", "@ Vw { `abc` ( mkv ) }", "( nurl_println . %s t )", ""),
}
WRAPS = {  # the field's type, the literal, how it is read
    "opt": ("?T", "@ ?T { T X }", "?? %s { T q → { USE<q> } F → {} }"), "res": ("!T i", "@ !T i { T X }", "?? %s { T q → { USE<q> } F e → {} }"), "in": ("In", "@ In { X 1 }", "USE<. %s h>"),
    "optin": ("?In", "@ ?In { T @ In { X 1 } }", "?? %s { T q → { USE<. q h> } F → {} }"), "en": ("En", "@ En { Has X }", "?? %s { Has q → { USE<q> } No → {} }"), "plain": ("T", "X", "USE<%s>"),
    "inin": ("In2", "@ In2 { @ In { X 1 } 2 }", "USE<. . %s a h>"),
}
BESIDE = {"vec": ("( Vec i )", "( mkv )", "( mkv )"), "str": ("String", TEXT, TEXT), "clo": ("( @ i )", "( mkc 4 )", "( mkc 5 )"), "slice": ("[i", "[i | 1 2]", "[i | 3]"), "num": ("i", "7", "8"), "param": ("( Vec i )", "v", "( mkv )")}
NLENT = {"name": ("", "p"), "part": ("", ". x h"), "second": (": TYPE sn p", "sn"), "call": ("", "( id p )")}
NSHAPES = {"ret": ("R", "^ @ R { W F 1 }"), "swap": ("Q", "^ @ Q { F W 1 }"), "option": ("?R", "^ @ ?R { T @ R { W F 1 } }"), "arm": ("R", "^ ? c @ R { W F 1 } @ R { W2 F2 2 }")}


def nested(h, w, f, l, s, use):
    ty, new, read, imports = HELD[h]
    in_type = lambda t: re.sub(r"([?!])T\b", lambda m: m[1] + ty, t)
    wt, lit, wr = WRAPS[w]
    ft, own, own2 = BESIDE[f]
    lb, lx = NLENT[l]
    rt, body = NSHAPES[s]
    put = lambda x: x if lit == "X" else in_type(lit).replace(" X ", " %s " % x)
    words = {"W": put(lx), "W2": put(new), "F": own, "F2": own2}
    body = re.sub(r"(?<= )(W2|F2|W|F)(?= )", lambda m: words[m[1]], body)
    used = re.sub(r"USE<([^>]*)>", lambda m: read % m[1], wr % ". r w")
    call = "( mm c %s x v )" % ("p" if use == "after" else new)
    took = ("?? %s { T r → { %s } F → {} }" % (call, used)) if rt == "?R" else ": %s r %s %s" % (rt, call, used)
    wt = ty if wt == "T" else in_type(wt)
    return [STR, VEC] + [imports] * bool(imports) + [
        ": Cs { ( @ i ) f }", ": K { String s i n } % Drop K { @ drop K k → v {} }", ": Vw { s t ( Vec i ) o }", ": In { %s h i n }" % ty, ": In2 { In a i n }", ": | En { No Has %s }" % ty,
        ": R { %s w %s f i n }" % (wt, ft), ": Q { %s f %s w i n }" % (ft, wt), MAKE_VEC, MAKE_CLO, "@ mkk → K { ^ @ K { ( string_from `a text of the K` ) 4 } }", "@ cc ( @ i ) g → v { %s }" % number("( g )"),
        "@ id %s a → %s { ^ a }" % (ty, ty), "@ mm b c %s p In x ( Vec i ) v → %s { %s %s }" % (ty, rt, lb.replace("TYPE", ty), body),
        "@ go b c → v {", "    : %s p %s : In x @ In { %s 1 } : ( Vec i ) v ( mkv )" % (ty, new, new), "    { %s }" % took, "    %s %s %s" % (read % "p" if use == "after" else "", read % ". x h", number("( vec_len [i] v )")), "}",
        "@ main → i { ( go T ) ( go F ) ^ 0 }"]


# ── field ────────────────────────────────────────────────────────────
COUNT = [": ~ i born 0 : ~ i gone 0", "@ balance → i { ? != born gone { ( nurl_print `destructors: ` ) ( nurl_print_int gone ) ( nurl_print `, values: ` ) ( nurl_println_int born ) } {} ^ ? == born gone 0 3 }"]
FTYPES = {
    "nc": ("E", "( me %s )", "( rd %s )"), "p": ("P", "( mp %s )", ". %s n"), "opt": ("?E", "@ ?E { T ( me %s ) }", "?? %s { T q → ( rd q ) F → 0 }"), "optp": ("?P", "@ ?P { T ( mp %s ) }", "?? %s { T q → . q n F → 0 }"),
    "vec": ("( Vec E )", "( mv %s )", "( vec_len [E] %s )"), "str": ("String", "( ms %s )", "( string_len %s )"), "en": ("N", "@ N { Has ( me %s ) }", "?? %s { Has q → ( rd q ) No → 0 }"),
    "res": ("!E P", "@ !E P { T ( me %s ) }", "?? %s { T q → ( rd q ) F z → . z n }"), "clo": ("( @ i )", "( mc %s )", "( cc %s )"), "cs": ("C", "@ C { ( mc %s ) }", "( cc . %s f )"), "nest": ("W", "@ W { ( me %s ) 2 }", "( rd . %s e )"),
    "sl": ("[String", "( mks %s )", ". %s length"),
}
AT = ": ~ R c ( vec_at [R] a 0 )"
RAW = "unsafe @ f ( Vec R ) a → v { : *R p ( vec_data [R] a ) %s }"
BODIES = {  # what `f` does, and what it is given
    "back": (RAW % ": ~ R c . p 0 = . c r SEVEN = . p 0 c", "vec"), "back2": (RAW % ": ~ R c . p 0 = . c r SEVEN = . c r EIGHT = . p 0 c", "vec"),
    "arm": (RAW % ": ~ R c . p 0 ? > . c k 0 { = . c r SEVEN } {} = . p 0 c", "vec"), "arm0": (RAW % ": ~ R c . p 0 ? > . c k 5 { = . c r SEVEN } {} = . p 0 c", "vec"),
    "armback": (RAW % ": ~ R c . p 0 ? > . c k 0 { = . c r SEVEN = . p 0 c } {}", "vec"), "loop": (RAW % ": ~ i j 0 ~ < j 2 { : ~ R c . p 0 = . c r SEVEN = . p 0 c = j + j 1 }", "vec"),
    "loopin": (RAW % ": ~ R c . p 0 : ~ i j 0 ~ < j 2 { = . c r SEVEN = j + j 1 } = . p 0 c", "vec"), "at": ("@ f ( Vec R ) a → v { %s = . c r SEVEN ( nurl_println_int . c k ) }" % AT, "vec"),
    "param": ("@ f R a → i { : ~ R c a = . c r SEVEN ^ . c k }", "param"), "param2": ("@ f R a → i { : ~ R c a = . c r SEVEN = . c r EIGHT ^ . c k }", "param"), "paramret": ("@ f R a → R { : ~ R c a = . c r SEVEN ^ c }", "result"),
    "own": ("@ f sink R a → i { : ~ R c a = . c r SEVEN = . c r EIGHT ^ . c k }", "taken"), "inout": ("@ f inout R a → v { = . a r SEVEN = . a r EIGHT }", "inout"),
    "cloat": ("@ f ( Vec R ) a → v { : ( @ v ) h \\ → v { %s = . c r SEVEN ( nurl_println_int . c k ) } ( h ) ( h ) }" % AT, "vec"), "cloparam": ("@ f R a → i { : ( @ i R ) h \\ R q → i { : ~ R c q = . c r SEVEN = . c r EIGHT ^ . c k } ^ + ( h a ) ( h a ) }", "param"),
    "clocap": ("@ f R a → i { : ( @ i ) h \\ → i { : ~ R c a = . c r SEVEN ^ . c k } ^ + ( h ) ( h ) }", "param"), "cloret": ("@ f R a → R { : ( @ R R ) h \\ R q → R { : ~ R c q = . c r SEVEN ^ c } ^ ( h a ) }", "result"),
    "cloretat": ("@ f ( Vec R ) a → v { : ( @ R ) h \\ → R { %s = . c r SEVEN ^ c } { : R x ( h ) ( nurl_println_int . x k ) } }" % AT, "vec"), "push": ("@ f ( Vec R ) a → v { %s = . c r SEVEN ( vec_push [R] a c ) }" % AT, "vec"),
    "clopush": ("@ f ( Vec R ) a → v { : ( @ v ) h \\ → v { %s = . c r SEVEN ( vec_push [R] a c ) } ( h ) }" % AT, "vec"), "cloown": ("@ f sink R a → i { : ~ R c a : ( @ i ) h \\ → i { = . c r SEVEN ^ . c k } ^ + ( h ) ( h ) }", "taken"),
    "panic": ("@ f ( Vec R ) a → v { ?? ( recover \\ → v { ( f2 a ) } ) { T _ → {} F e → {} } }\n@ f2 ( Vec R ) a → v { : ~ i j 0 ~ < j 3 { %s = . c r SEVEN ? == j 1 { ( nurl_panic `x` ) } {} = . c r EIGHT = j + j 1 } }" % AT, "vec"),
    "panicown": ("@ f ( Vec R ) a → v { ?? ( recover \\ → v { %s ? > . c k 0 { = c @ R { SEVEN 1 } } {} = . c r EIGHT ( nurl_panic `x` ) } ) { T _ → {} F e → {} } }" % AT, "vec"),
}


def field(t, b):
    ty, make, read = FTYPES[t]
    body, how = BODIES[b]
    five = "@ R { %s 1 }" % (make % 5)
    r = lambda x: number(read % (". %s r" % x))
    use = {"vec": ": ( Vec R ) a ( vec_new [R] ) ( vec_push [R] a %s ) ( f a ) : R z ( vec_at [R] a 0 ) %s" % (five, r("z")), "param": ": R a %s : i j ( f a ) %s %s" % (five, number("j"), r("a")),
           "result": ": R a %s { : R c ( f a ) %s } %s" % (five, r("c"), r("a")), "taken": ": i j ( f %s ) %s" % (five, number("j")), "inout": ": ~ R a %s ( f a ) %s" % (five, r("a"))}[how]
    return [STR, VEC, PANIC] + COUNT + [
        ": P { i n } % Drop P { @ drop P e → v { = gone + gone 1 } }", ": E { String s P p }", ": | N { No Has E }", ": W { E e i z }", ": C { ( @ i ) f }", "@ mp i n → P { = born + born 1 ^ @ P { n } }", "@ ms i n → String { ^ %s }" % TEXT,
        "@ me i n → E { ^ @ E { ( ms n ) ( mp n ) } }", "@ rd E e → i { ^ + . . e p n ( string_len . e s ) }", "@ mv i n → ( Vec E ) { : ( Vec E ) v ( vec_new [E] ) ( vec_push [E] v ( me n ) ) ^ v }", "@ mks i n → [String { ^ [String | ( ms n ) ( ms n )] }",
        "@ mc i n → ( @ i ) { : ( Vec i ) w ( vec_new [i] ) ( vec_push [i] w n ) ^ \\ → i { ^ ( vec_len [i] w ) } }", "@ cc ( @ i ) g → i { ^ ( g ) }", ": R { %s r i k }" % ty, body.replace("SEVEN", make % 7).replace("EIGHT", make % 8),
        "@ go → v { %s }" % use, "@ main → i { ( go ) ^ ( balance ) }"]


# ── payload ──────────────────────────────────────────────────────────
PTYPES = {"b": ("B", "( mb %s )"), "resb": ("!i B", "@ !i B { F ( mb %s ) }"), "resab": ("!A B", "@ !A B { T ( ma %s ) }"), "optb": ("?B", "@ ?B { T ( mb %s ) }"), "struct": ("S", "@ S { ( mb %s ) 1 }"), "str": ("String", "( ms %s )"),
          "resstr": ("!i String", "@ !i String { F ( ms %s ) }"), "mix": ("M", "@ M { ( ms %s ) ( mb 9 ) }"), "en": ("N", "@ N { Has ( mb %s ) }"), "clo": ("( @ i )", "( mc %s )"), "vec": ("( Vec i )", "( mv %s )")}
SOURCES = {"call": ("", ". ( mko n ) 1"), "name": (": ?PT o ( mko n )", ". o 1"), "mutable": (": ~ ?PT o ( mko n )", ". o 1"), "param": ("", ". p 1"), "sink": ("", ". q 1"), "field": (": H h @ H { ( mko n ) 1 }", ". . h f 1"), "callfield": ("", ". . ( mkh n ) f 1"),
           "error": (": !i PT o ( mkr n )", ". o 2"), "callerror": ("", ". ( mkr n ) 2"), "ok": (": !PT i o ( mks n )", ". o 1"), "callok": ("", ". ( mks n ) 1")}
USES = {"eat": number("( eat X )"), "see": number("( see X )"), "bind": ": PT z X " + number("( see z )"), "bindeat": ": PT z X " + number("( eat z )"), "mbindeat": ": ~ PT z X " + number("( eat z )"), "push": ": ( Vec PT ) v ( vec_new [PT] ) ( vec_push [PT] v X )",
        "ret": "", "literal": ": Wr w @ Wr { X 1 } " + number(". w i"), "store": ": ~ Wr w @ Wr { ( mk 7 ) 1 } = . w f X", "assign": ": ~ PT z ( mk 7 ) = z X", "discard": ": PT _z X"}


def payload(t, s, u):
    ty, make = PTYPES[t]
    before, x = SOURCES[s]
    w = lambda text: re.sub(r"\bPT\b", lambda _: ty, text)
    go = "@ go i n ?PT p sink ?PT q → PT { %s ^ %s }" % (before, x) if u == "ret" else "@ go i n ?PT p sink ?PT q → v { %s %s }" % (before, USES[u].replace("X", x))
    call = "{ : PT r ( go n p ( mko n ) ) ( nurl_println_int ( see r ) ) }" if u == "ret" else "( go n p ( mko n ) )"
    return [STR, VEC, PANIC] + COUNT + [": A { i n } % Drop A { @ drop A e → v { = gone + gone 1 } }", ": B { i n } % Drop B { @ drop B e → v { = gone + gone 1 } }", ": S { B b i k }", ": M { String s B b }", ": | N { No Has B }"] + [w(line) for line in (
        ": H { ?PT f i k }", ": Wr { PT f i i }", "@ ma i n → A { = born + born 1 ^ @ A { n } }", "@ mb i n → B { = born + born 1 ^ @ B { n } }", "@ ms i n → String { ^ %s }" % TEXT, "@ mv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }",
        "@ mc i n → ( @ i ) { : ( Vec i ) v ( mv n ) ^ \\ → i { ^ ( vec_len [i] v ) } }", "@ mk i n → PT { ^ %s }" % (make % "n"), "@ mko i n → ?PT { ? > n 0 { ^ @ ?PT { T ( mk n ) } } {} ^ @ ?PT { F } }", "@ mkr i n → !i PT { ? > n 0 { ^ @ !i PT { F ( mk n ) } } {} ^ @ !i PT { T 3 } }",
        "@ mks i n → !PT i { ? > n 0 { ^ @ !PT i { T ( mk n ) } } {} ^ @ !PT i { F 3 } }", "@ mkh i n → H { ^ @ H { ( mko n ) 1 } }", "@ eat sink PT x → i { ^ 1 }", "@ see PT x → i { ^ 2 }", go, "@ all i n → v { : ?PT p ( mko n ) %s }" % call,
        "@ main → i { ?? ( recover \\ → v { ( all 0 ) } ) { T _ → {} F e → {} } ( all 5 ) ^ ( balance ) }")]


FAMILIES = {"literal": (literal, (VALUES, OWN, LENT, SHAPES, ("after", "temp"))), "nested": (nested, (HELD, WRAPS, BESIDE, NLENT, NSHAPES, ("after", "temp"))), "field": (field, (FTYPES, BODIES)), "payload": (payload, (PTYPES, SOURCES, USES))}


def names(): return [".".join((f,) + p) for f, (_, axes) in FAMILIES.items() for p in itertools.product(*axes)]


def program(name):
    f, *point = name.split(".")
    return "\n".join(FAMILIES[f][0](*point)) + "\n"


def known(name): return next((task for pattern, task in KNOWN if re.search(pattern, name)), None)


class Runner:
    def __init__(self, a, tmp):
        self.nurlc, self.root, self.tmp = a.nurlc, a.root, tmp
        self.runtime = os.path.join(tmp, "runtime.o")
        subprocess.run(["clang", "-c", "-O1", "-w", "-g", "-fsanitize=address", os.path.join(a.root, "stdlib", "runtime.c"), "-o", self.runtime], check=True)

    def run(self, name):
        """(name, what became of it, what was said)"""
        f = os.path.join(self.tmp, name)
        with open(f + ".nu", "w", encoding="utf-8") as fh: fh.write(program(name))
        try:
            p = subprocess.run([self.nurlc, "--sanitize-address", f + ".nu"], capture_output=True, env=dict(os.environ, NURL_STDLIB=self.root), timeout=120)
            if p.returncode:
                said = " ".join(re.findall(r"error: (.*)", p.stderr.decode(errors="replace"))[:1]) or p.stderr.decode(errors="replace")[-200:]
                return name, "refused" if any(w in said for w in REFUSED) else "WRONG", said
            with open(f + ".ll", "wb") as fh: fh.write(p.stdout)
            q = subprocess.run(["clang", "-w", "-O0", "-fsanitize=address", f + ".ll", self.runtime, "-o", f, "-lm", "-lpthread", "-ldl"], capture_output=True)
            if q.returncode: return name, "WRONG", "clang: " + q.stderr.decode(errors="replace")[:200]
            r = subprocess.run([f], capture_output=True, timeout=60, env=dict(os.environ, **SANITIZE))
            bad = re.search(r"SUMMARY: \w+: (.*)", r.stderr.decode(errors="replace"))
            if bad: return name, "WRONG", bad[1][:160]
            return (name, "WRONG", "it ends with %d: %s" % (r.returncode, r.stdout.decode(errors="replace")[-80:].strip())) if r.returncode else (name, "right", "")
        except subprocess.TimeoutExpired:
            return name, "WRONG", "it hangs"
        finally:
            for s in ("", ".ll", ".nu"):
                if os.path.exists(f + s): os.remove(f + s)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--nurlc", default=os.path.join(ROOT, "build", "nurlc"))
    ap.add_argument("--root", default=ROOT)
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    ap.add_argument("--only", default="", help="only names this regular expression finds")
    ap.add_argument("--sample", type=int, default=0, help="this many, drawn with --seed")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--show")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--tsv", help="every program's outcome, a line each")
    a = ap.parse_args()
    a.nurlc, a.root = os.path.abspath(a.nurlc), os.path.abspath(a.root)
    if a.show:
        print(program(a.show), end="")
        return 0
    todo = [n for n in names() if re.search(a.only, n)]
    if a.sample and a.sample < len(todo): todo = sorted(random.Random(a.seed).sample(todo, a.sample))
    if a.list:
        print("\n".join(todo))
        return 0
    with tempfile.TemporaryDirectory(prefix="own_parts.") as tmp, concurrent.futures.ThreadPoolExecutor(a.jobs) as ex:
        got = list(ex.map(Runner(a, tmp).run, todo))
    if a.tsv:
        with open(a.tsv, "w") as fh: fh.write("".join("%s\t%s\t%s\n" % (n, k, " ".join(w.split())) for n, k, w in got))
    found = [(n, w) for n, k, w in got if k == "WRONG" and not known(n)]
    if not a.sample:
        for pattern, task in KNOWN:
            under = [k for n, k, _ in got if re.search(pattern, n)]
            if under and "WRONG" not in under: found.append((pattern, "it is right now: take it out of KNOWN (%s)" % task))
    for n, w in found: print("%s\n    %s" % (n, " ".join(w.split())))
    c = collections.Counter("known" if k == "WRONG" else k for n, k, _ in got if not (k == "WRONG" and not known(n)))
    print("own_parts: %d programs, %d right, %d refused, %d wrong as known, %d finding(s)" % (len(todo), c["right"], c["refused"], c["known"], len(found)))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
