#!/usr/bin/env python3
"""handback.py: whose is what a function hands back?

A function reaches a value - a part of its parameter, or one it made - and
hands it back in some way: at once, through a call, a block, a join, a second
name, a name pointed elsewhere, with `^` or by falling off its end. The way must
not matter (AGORA-1577):

  * a part of a parameter is lent: what the caller pushes into the result is
    there when it looks at the original;
  * a value the function made is the caller's, and so is a part of a parameter
    the function takes over (`sink`, or handed to one on another path);
  * on the runs of a condition that choose another parameter, that one is lent;
  * nothing is freed twice, used after it was freed, or leaked (ASan, LSan).

`main` cannot see from the result whether it was lent or copied, and neither
do the sanitizers: a copy is clean, and what is pushed into it is lost. So each
program pushes and then looks at the original.

The second family (TYPE.literal.FIELDS.SHAPE) hands back a literal: a struct,
bare, in an option, in an enum or in a join's arm, whose fields are named each
in its own way. A struct is dropped whole: one with a field that is its own owns
them all (what it was given lent is copied, a parameter named whole is taken
over), and one with none is a lend.

The third family (TYPE.name.FIRST-SECOND-THIRD.given) hands back a `: ~` name
that begins as one value and is given a second under one condition and a third
under another, each the function's own or lent to it (AGORA-1603). On every path
the result is whose the value is that the name holds then; where that is, on some
path, a value one of the function's locals owns, it is the caller's on all.

The fourth family (TYPE.wrapped.VALUE.RESULT-in-function, …-in-closure) hands
back a result made around one name `y` - a struct, an option, either side of a
result, an enum - in a function and in a closure (AGORA-2023). A function lends
what `y` borrows; a closure's caller owns every result, so the closure copies it.

  handback.py [--nurlc NURLC] [--root ROOT] [--jobs N] [--only TEXT]
  handback.py --show NAME      print the program with that function in it
  handback.py --list           the names

One type, `nocopy`, has a `% Drop` and cannot be copied. What would have to be
copied is refused then, and so is some of what is only lent: handback.refused
names all of it. A function refused that is not in there is a finding, and with
--refused, so is one in there that is not refused any more. A destructor runs
once for each value made, which the program counts itself.

  handback.py --refused        compile those of handback.refused too
  handback.py --write          …and write the file anew

A name is TYPE.SOURCE.ACCESS.WAY, TYPE.literal.FIELDS.SHAPE,
TYPE.name.VALUES.given or TYPE.wrapped.VALUE.RESULT-in-PLACE. Functions are compiled some 20 at a time, and each is run
in a process of its own where the program, run whole, is not right. A program that is refused is a finding.
KNOWN lists, by its task, what is refused though it is right, or known to go
wrong: a finding once it is right, until the entry goes.
"""
import argparse, concurrent.futures, itertools, os, re, subprocess, sys, tempfile

AT_ONCE = 20  # functions in a program
SANITIZE = {"LSAN_OPTIONS": "use_stacks=0:use_registers=0", "ASAN_OPTIONS": "detect_stack_use_after_return=1"}
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

# a type that can grow: its name, a new value, a push into %s, its length
TYPES = {
    "vec": ("( Vec i )", "( vec_new [i] )", "( vec_push [i] %s 1 )", "( vec_len [i] %s )"),
    "string": ("String", "( string_new )", "( string_push_char %s 65 )", "( string_len %s )"),
    "record": ("Rc", "@ Rc { ( vec_new [i] ) 1 }", "( vec_push [i] . %s v 1 )", "( vec_len [i] . %s v )"),
    "nested": ("( Vec String )", "( vec_new [String] )", "( vec_push [String] %s ( string_from `text` ) )", "( vec_len [String] %s )"),
    "enum": ("Eg", "@ Eg { Fu ( vec_new [i] ) }", "?? %s { Fu a → ( vec_push [i] a 1 ) Nu → {} }", "?? %s { Fu a → ( vec_len [i] a ) Nu → -1 }"),
    "maybe": ("?( Vec i )", "@ ?( Vec i ) { T ( vec_new [i] ) }", "?? %s { T a → ( vec_push [i] a 1 ) F → {} }", "?? %s { T a → ( vec_len [i] a ) F → -1 }"),
    # (what owns nothing but a closure: how often it was called with T, by any name)
    "closure": ("Cs", "( mkcs )", "( clpush %s )", "( cllen %s )"),
    # (one with a `% Drop` and so no copy: what would have to be copied is refused)
    "nocopy": ("Nc", "( mknc )", "( vec_push [i] . %s v 1 )", "( vec_len [i] . %s v )"),
}


def sources(v, new, length):
    """where the value is: the parameter's type, how main makes it, how long
    the part is now, and the ways to reach it (what comes before, the value,
    what comes after)"""
    n = length
    out = {
        "whole": (v, new, n % "o", {"name": ("", "p", ""), "second": (": %s b p" % v, "b", "")}),
        "field": ("Bx", "@ Bx { %s 1 }" % new, n % ". o v",
                  {"read": ("", ". p v", ""), "second": (": Bx b p", ". b v", ""), "bound": (": %s b . p v" % v, "b", "")}),
        "element": ("( Vec Bx )", "( mkbs )", n % ". ( vec_at [Bx] o 0 ) v",
                    {"at": ("", ". ( vec_at [Bx] p 0 ) v", ""), "second": (": Bx b ( vec_at [Bx] p 0 )", ". b v", ""),
                     "get": ("?? ( vec_get [Bx] p 0 ) { T b → {", ". b v", "} F → {} }"), "loop": ("~ b p {", ". b v", "}")}),
        "inner": ("( Vec %s )" % v, "( mkvv )", n % ("( vec_at [%s] o 0 )" % v),
                  {"at": ("", "( vec_at [%s] p 0 )" % v, ""), "second": (": %s b ( vec_at [%s] p 0 )" % (v, v), "b", ""),
                   "get": ("?? ( vec_get [%s] p 0 ) { T b → {" % v, "b", "} F → {} }")}),
        "payload": ("En", "@ En { Has %s }" % new, "?? o { Has a → %s No → -1 }" % (n % "a"),
                    {"arm": ("?? p { Has a → {", "a", "} No → {} }"), "second": (": En b p ?? b { Has a → {", "a", "} No → {} }")}),
        "option": ("Ob", "@ Ob { @ ?%s { T %s } 1 }" % (v, new), "?? . o v { T a → %s F → -1 }" % (n % "a"),
                   {"arm": ("?? . p v { T a → {", "a", "} F → {} }"), "second": (": Ob b p ?? . b v { T a → {", "a", "} F → {} }")}),
        # made by the function: `o` is not touched
        "made": (v, new, n % "o",
                 {"call": ("", "( mk )", ""), "local": (": %s l ( mk )" % v, "l", ""), "mutable": (": ~ %s l ( mk )" % v, "l", ""),
                  "second": (": %s l ( mk ) : %s b l" % (v, v), "b", ""), "field": (": Bx l @ Bx { ( mk ) 1 }", ". l v", ""),
                  "element": (": ( Vec %s ) l ( mkvv )" % v, "( vec_at [%s] l 0 )" % v, ""),
                  "payload": (": ?%s l @ ?%s { T ( mk ) } ?? l { T a → {" % (v, v), "a", "} F → {} }"),
                  "lent_part": (": Bx l @ Bx { ( mk ) 1 }", "( part l )", ""), "enum_part": (": Eb l @ Eb { Hasb @ Bx { ( mk ) 1 } } ?? l { Hasb b → {", ". b v", "} Nob → {} }"),
                  "in_block": ("", "{ : %s l ( mk ) l }" % v, ""), "in_block_part": ("", "{ : Bx l @ Bx { ( mk ) 1 } . l v }", ""),
                  "in_block_lent": ("", "{ : Bx l @ Bx { ( mk ) 1 } ( part l ) }", ""), "in_arm": (": ?%s l @ ?%s { T ( mk ) }" % (v, v), "?? l { T a → a F → ( mk ) }", ""),
                  "in_arm_part": (": Eb l @ Eb { Hasb @ Bx { ( mk ) 1 } }", "?? l { Hasb b → . b v Nob → ( mk ) }", "")}),
    }
    # an `inout` parameter's field, whose value the function takes out and
    # replaces: what it took out is its own to give
    out["replaced"] = ("Bx", "@ Bx { %s 1 }" % new, n % ". o v",
                       {"bound": (": %s b . p v = . p v ( mk )" % v, "b", ""), "mutable": (": ~ %s b . p v = . p v ( mk )" % v, "b", ""), "second": (": %s a . p v = . p v ( mk ) : %s b a" % (v, v), "b", "")})
    if v == "Rc":  # a copy of the struct, changed: in what it owns nothing of, and in what it owns
        out["whole"][3]["changed"] = (": ~ Rc b p = . b n 5", "b", "")
        out["made"][3]["given_part"] = (": ~ Rc l p = . l v ( vec_new [i] )", "l", "")
    return out


# a parameter the function takes over: declared so, or handed to a `sink` on a
# path that is not run
TAKEN = {"taken": ("sink ", ""), "given": ("", "? == LEN 9 { ( eat p ) ^ ( mk ) } {} ")}
# …and one it may write to, which lends as any other does
MODES = dict(TAKEN, inout=("inout ", ""))


def all_sources(t):
    v, new, push, length = TYPES[t]
    out = sources(v, new, length)
    for how in TAKEN:
        if how == "given" and t != "vec": continue
        for src in ("whole", "field", "element", "inner", "payload", "option"):
            param, make, _, accesses = out[src]
            out[how + "_" + src] = (param, make, "0", accesses)
    for src in ("whole", "field", "element", "inner", "payload", "option", "replaced"): out["inout_" + src] = out[src]
    del out["replaced"]
    return out


# ways to hand X back; `y` is another parameter, `c` a condition. BOTH: with
# `c` false the result is not X (the letter: whose it is then)
WAYS = {
    "ret": "^ X", "call": "^ ( id X )", "calls": "^ ( id ( id X ) )", "bound": ": V r X ^ r", "bound_call": ": V r ( id X ) ^ r",
    "call_changed": "^ ( again X )", "call_below": "^ ( below X )", "mutable": ": ~ V r X ^ r", "block": "^ { X }", "blocks": "^ { { X } }", "block_call": "^ { ( id X ) }",
    "join": "^ ? c X y", "join_bound": ": V r ? c X y ^ r", "join_mutable": ": ~ V r ? c X y ^ r", "match_mutable": ": ~ V r ?? ( may c ) { T _n → X F → y } ^ r", "join_call": "^ ? c ( id X ) y", "match": "^ ?? ( may c ) { T _n → X F → y }", "join_blocks": "^ ? c { { X } } { y }",
    "pick": "^ ( pick c X y )", "pick_bound": ": V r ( pick c X y ) ^ r", "early": "? ! c { ^ y } {} ^ X",
    "assigned": ": ~ V r y ? c { = r X } {} ^ r", "assigned_call": ": ~ V r y ? c { = r ( id X ) } {} ^ r",
    "second_of_assigned": ": ~ V r y ? c { = r X } {} : V q r ^ q", "join_fresh": "^ ? c X ( mk )", "early_fresh": "? ! c { ^ ( mk ) } {} ^ X",
    "assigned_fresh": ": ~ V r X ? c {} { = r ( mk ) } ^ r", "join_local": ": V m ( mk ) ^ ? c X m", "join_local_bound": ": V m ( mk ) : V r ? c X m ^ r", "join_local_mutable": ": V m ( mk ) : ~ V r ? c X m ^ r",
    "assigned_through": ": ~ V r y ? c { = r X } {} ^ ( id r )", "made_through": ": ~ V r ( mk ) ? c { = r X } {} ^ ( id r )", "made": ": ~ V r ( mk ) ? c { = r X } {} ^ r",
    "block_join": "^ { ? c X y }", "block_join_local": "^ { : V m ( mk ) ? c X m }", "block_join_name": "^ { : V m X ? c m y }", "block_join_match": "^ { : V m ( mk ) ?? ( may c ) { T _n → X F → m } }",
    "arm_join_local": "^ ? c { : V m ( mk ) ? c X m } { y }", "defer_join": "; { ( nurl_print `` ) } ^ ? c X y", "defer_join_local": ": V m ( mk ) ; { ( nurl_print `` ) } ^ ? c X m",
    "early_literal": "? ! c { ^ NEW } {} ^ ( id X )", "early_named": "? ! c { : V m ( mk ) ^ m } {} ^ ( id X )",
    # (falling off the end: only where nothing comes after X)
    "falls": "X", "falls_call": "( id X )", "falls_block": "{ X }", "falls_block_call": "{ ( id X ) }", "falls_join": "? c X y",
    "falls_block_join": "{ ? c X y }", "falls_block_join_local": "{ : V m ( mk ) ? c X m }", "falls_join_local": ": V m ( mk ) ? c X m",
    "falls_arm": "? c { X } { y }", "falls_arm_call": "? c { ( id X ) } { y }", "falls_arm_block": "? c { { X } } { y }",
    "falls_arm_block_call": "? c { { ( id X ) } } { y }", "falls_arms": "? c { ? c { { X } } { y } } { y }", "falls_match": "?? ( may c ) { T _n → { { X } } F → y }",
}
KNOWN = {r"\.made\.in_block(_\w+)?\.assigned_call$": "AGORA-1641", r"\.(inout_)?whole\.changed\.falls_arms$": "AGORA-1646",
         r"\.(inout_)?(element|option)\.second\.(falls_)?(block|defer)_join$": "AGORA-1646",
         r"^(?!nocopy)\w+\.inout_field\.second\.(falls_)?(block|defer)_join$": "AGORA-1646",
         r"^maybe\.(inout_)?element\.at\.(join|falls_arm|falls_arm_block)_call$": "AGORA-1646",
         r"^closure\.made\.in_block_lent\.(join|falls_arm|falls_arm_block)_call$": "AGORA-1822"}
# Right, and dearer than it need be: a struct or an enum of a program's own around
# what is the caller's, on every run or on some, takes a copy of it (AGORA-2048;
# an option or a result lends it). Nothing else is let pass there.
COPIES = re.compile(r"\.wrapped\.(param_field|param_or_local|local_or_param|param_or_fresh|param_twice)\.(struct|nested|enum|early)-in-function$")
FRESH = {"join_fresh", "early_fresh", "assigned_fresh", "join_local", "join_local_bound", "join_local_mutable", "made_through", "made", "early_literal", "early_named",
         "block_join_local", "block_join_match", "defer_join_local", "falls_block_join_local", "falls_join_local"}

# the fields of a literal, by where the value is: what comes before, the value,
# and whether it is lent (`x` is a Tw of the caller's, `p` and `q` its values,
# `g` a `sink`)
FIELDS = {
    "part": ("", ". x a", True), "name": ("", "p", True), "second": (": V r p", "r", True), "third": (": V r p : V t r", "t", True), "mutable": (": ~ V m p", "m", True),
    "call": ("", "( id p )", True), "call_part": ("", "( id . x a )", True), "bound_call": (": V k ( id p )", "k", True),
    "join": ("", "? c p q", True), "join_bound": (": V j ? c p q", "j", False), "assigned": (": ~ V w ( mk ) ? c { = w p } {}", "w", False),
    "local": (": V l ( mk )", "l", False), "second_local": (": V l ( mk ) : V n l", "n", False), "taken": ("", "g", False), "second_taken": (": V h g", "h", False),
    "fresh": ("", "( mk )", False),
}
# (one field and values of its own, or two fields)
SHAPES = {
    "first": ("Th", "^ @ Th { X ( mk ) ( mk ) }"), "last": ("Th", "^ @ Th { ( mk ) ( mk ) X }"), "option": ("?Tw", "^ @ ?Tw { T @ Tw { X ( mk ) } }"),
    "enum": ("Et", "^ @ Et { Two @ Tw { X ( mk ) } }"), "arm": ("Tw", "^ ? c @ Tw { X ( mk ) } @ Tw { ( mk ) X }"), "bound": ("Tw", ": Tw z @ Tw { X ( mk ) } ^ z"),
    "pair": ("Tw", "^ @ Tw { X Y }"), "pair_own": ("Th", "^ @ Th { X Y ( mk ) }"), "variant": ("Ev", "^ @ Ev { Both X ( mk ) }"),
    "variant_last": ("Ev", "^ @ Ev { Both ( mk ) X }"), "variant_pair": ("Ev", "^ @ Ev { Both X Y }"), "variant_pair_own": ("Ev", "^ @ Ev { All X Y ( mk ) }"),
    "variant_option": ("?Ev", "^ @ ?Ev { T @ Ev { Both X ( mk ) } }"), "variant_field": ("Fv", "^ @ Fv { @ Ev { Both X ( mk ) } 1 }"),
    # (a struct is kept in a box, which is the literal's own)
    "variant_box": ("Ev", "^ @ Ev { Box @ Tw { ( mk ) ( mk ) } X }"), "variant_box_lent": ("Ev", "^ @ Ev { Box x X }"), "variant_bound": ("Ev", ": Ev z @ Ev { Both X ( mk ) } ^ z"),
}
TWO = {"pair", "pair_own", "variant_pair", "variant_pair_own"}
# (two names of one value, which goes into one field only)
SAME = [{"local", "second_local"}, {"taken", "second_taken"}]


def literals(t):
    """name -> (type, "literal", the function's text)"""
    out, v = {}, TYPES[t][0]
    for shape, (result, text) in SHAPES.items():
        for one in FIELDS:
            for two in FIELDS if shape in TWO else [None]:
                if two == one or {one, two} in SAME: continue
                both = [one] + ([two] if two else [])
                befores = [FIELDS[f][0] for f in both]
                if {"second", "third"} == set(both): befores = [FIELDS["third"][0]]
                body = re.sub(r"\bV\b", lambda _: v, " ".join(befores + [text.replace("X", FIELDS[one][1]).replace("Y", FIELDS[two][1] if two else "")]))
                out["%s.literal.%s.%s" % (t, "-".join(both), shape)] = (t, "literal", "@ h%%d b c Tw x %s p %s q sink %s g → %s { %s }" % (v, v, v, result, body))
    return out


def lends(name):
    """is the literal a lend of the caller's values, every field of it?"""
    t, _, fields, shape = name.split(".")
    # (one a join chose is copied into a literal, and lent where there is no copy)
    return shape in ("pair", "variant_pair") and all(FIELDS[f][2] or t == "nocopy" and f == "join_bound" for f in fields.split("-"))


def literal_program(t, names, texts):
    v, new, push, length = TYPES[t]
    lines = prelude(t) + [f % k for k, f in enumerate(texts)]
    show = lambda r, fields: " ".join("%s ( nurl_println_int %s )" % (push % (". %s %s" % (r, f)), length % (". %s %s" % (r, f))) for f in fields)
    lines += ["@ run i k b c → v {", "    : Tw x @ Tw { ( mk ) ( mk ) } : %s p ( mk ) : %s q ( mk )" % (v, v)]
    for k, name in enumerate(names):
        _, _, fields, shape = name.split(".")
        # (a parameter named whole beside a value of the literal's own is taken over)
        # (…and so is one with no copy by any name of it, wherever the literal is)
        used = set(fields.split("-"))
        taken = {"name", "second", "third"} & used if t == "nocopy" else "name" in used and shape not in ("arm", "bound", "variant_bound", "variant_field")
        p = "( mk )" if taken and not lends(name) else "p"
        call = "( h%d c x %s q ( mk ) )" % (k, p)
        each = lambda fields: " ".join("%s ( nurl_println_int %s )" % (push % f, length % f) for f in fields)
        ev = "?? %%s { Both a b → { %s } All a b c → { %s } Box t b → { %s } Neither → {} }" % (each("ab"), each("abc"), each([". t a", ". t b", "b"]))
        use = {"Th": ": Th r CALL " + show("r", "abc"), "Tw": ": Tw r CALL " + show("r", "ab"), "?Tw": "?? CALL { T r → { %s } F → {} }" % show("r", "ab"),
               "Et": "?? CALL { Two r → { %s } None → {} }" % show("r", "ab"),
               "Ev": ev % "CALL", "?Ev": "?? CALL { T r → { %s } F → {} }" % (ev % "r"), "Fv": ": Fv r CALL " + ev % ". r v"}[SHAPES[shape][0]]
        lines += ["    ? == k %d { { %s } } {}" % (k, use.replace("CALL", call))]
    lines += ["    " + " ".join("( nurl_println_int %s )" % (length % o) for o in (". x a", ". x b", "p", "q")), "}"] + ENTRY
    return "\n".join(lines) + "\n"

# what a `: ~` name may hold: what comes before, the value, what comes after, and
# whose it is (`x`, `p` and `f` are the caller's; "" is the function's own)
GIVEN = {
    "fresh": ("", "( mk )", "", ""), "local": (": V l ( mk )", "l", "", ""), "field": (": Tw w @ Tw { ( mk ) ( mk ) }", ". w a", "", ""),
    "payload": (": ?V o @ ?V { T ( mk ) } ?? o { T u → {", "u", "} F → { ^ ( mk ) } }", ""), "element": (": ( Vec V ) e ( mkvv )", "( vec_at [V] e 0 )", "", ""),
    "call_field": (": Tw s @ Tw { ( mk ) ( mk ) }", "( id . s a )", "", ""), "param": ("", "p", "", "p"), "second": (": V n p", "n", "", "p"), "part": ("", ". x a", "", "x"),
    "call": ("", "( id p )", "", "p"), "caller_element": ("", "( vec_at [V] f 0 )", "", "f"), "join": ("", "? c p ( mk )", "", "p if c"),
}


def given(t):
    """name -> (type, "name", the function's text)"""
    out, v = {}, TYPES[t][0]
    for vals in itertools.product(GIVEN, repeat=3):
        if vals.count("local") > 1: continue  # (moved twice)
        used = sorted(set(vals), key=list(GIVEN).index)
        used.sort(key=lambda g: g == "payload")
        text = " ".join([GIVEN[g][0] for g in used] + [": ~ V m %s ? c { = m %s } {} ? d { = m %s } {} ^ m" % tuple(GIVEN[g][1] for g in vals)]
                        + [GIVEN[g][2] for g in used])
        out["%s.name.%s.given" % (t, "-".join(vals))] = (t, "name", "@ h%%d b c b d Tw x %s p ( Vec %s ) f → %s { %s }" % (v, v, v, re.sub(r"\bV\b", lambda _: v, text)))
    return out


def given_program(t, names, texts):
    v, new, push, length = TYPES[t]
    lines = prelude(t) + [f % k for k, f in enumerate(texts)]
    lines += ["// push twice; the lengths of the result, then of the three it may be lent from",
              "@ once i k b c b d → v {", "    : Tw x @ Tw { ( mk ) ( mk ) } : %s p ( mk ) : ( Vec %s ) f ( mkvv )" % (v, v)]
    for k in range(len(texts)):
        lines += ["    ? == k %d {" % k, "        { : %s r ( h%d c d x p f ) %s ( nurl_println_int %s ) }" % (v, k, push % "r", length % "r"),
                  "        %s" % push % ("( h%d c d x p f )" % k), "    } {}"]
    lines += ["    " + " ".join("( nurl_println_int %s )" % (length % o) for o in (". x a", "p", "( vec_at [%s] f 0 )" % v)), "}",
              "@ run i k b c → v { ( once k c T ) ( once k c F ) }"] + ENTRY
    return "\n".join(lines) + "\n"


# how `y` comes by its value, and whose that is with `c` and without it: `p` and `x`
# are parameters, `kp`, `kx` and `kf` are captured; "" is its own
WRAPPED = {
    "own": (": V y ( mk )", "", ""), "second": (": V l ( mk ) : V y l", "", ""), "cursor": (": V l ( mk ) : ~ V y l", "", ""),
    "call": (": V l ( mk ) : V y ( id l )", "", ""), "cursor_call": (": V l ( mk ) : ~ V y ( id l )", "", ""), "call_call": (": V l ( mk ) : V y ( id ( id l ) )", "", ""),
    "call_second": (": V l ( mk ) : V m ( id l ) : V y m", "", ""), "second_call": (": V l ( mk ) : V m l : V y ( id m )", "", ""),
    "pick": (": V l ( mk ) : V m ( mk ) : V y ( pick c l m )", "", ""), "join": (": V l ( mk ) : V m ( mk ) : V y ? c l m", "", ""),
    "join_call": (": V l ( mk ) : V y ? c ( id l ) ( mk )", "", ""), "assigned": (": V l ( mk ) : ~ V y l ? c { = y ( mk ) } {}", "", ""),
    "assigned_call": (": V l ( mk ) : ~ V y ( mk ) ? c { = y ( id l ) } {}", "", ""), "field": (": Bx l @ Bx { ( mk ) 1 } : V y . l v", "", ""),
    "part_call": (": Bx l @ Bx { ( mk ) 1 } : V y ( part l )", "", ""), "element": (": ( Vec V ) l ( mkvv ) : V y ( vec_at [V] l 0 )", "", ""), "block": (": V l ( mk ) : V y { l }", "", ""),
    "param": (": V y p", "p", "p"), "param_call": (": V y ( id p )", "p", "p"), "param_second": (": V l p : V y l", "p", "p"), "param_cursor": (": ~ V y p", "p", "p"),
    "param_field": (": V y . x a", "x", "x"), "param_part": (": V y ( id . x a )", "x", "x"),
    "param_or_local": (": V l ( mk ) : V y ( pick c p l )", "p", ""), "local_or_param": (": V l ( mk ) : V y ( pick c l p )", "", "p"),
    "param_or_fresh": (": V y ( fresh c p )", "p", ""), "param_twice": (": V l ( mk ) : V m ( pick c p l ) : V y ( id m )", "p", ""),
    "captured": (": V y kp", "kp", "kp"), "captured_call": (": V y ( id kp )", "kp", "kp"), "captured_field": (": V y . kx a", "kx", "kx"),
    "captured_element": (": V y ( vec_at [V] kf 0 )", "kf", "kf"), "captured_or_local": (": V l ( mk ) : V y ( pick c kp l )", "kp", ""),
}
# (the result's type, how it is made, and what is done with its part `%s`)
RESULTS = {
    "struct": ("Bx", "^ @ Bx { y 1 }", ": Bx r CALL { USE }", ". r v"), "option": ("?V", "^ @ ?V { T y }", "?? CALL { T a → { USE } F → {} }", "a"),
    "ok": ("!V i", "^ @ !V i { T y }", "?? CALL { T a → { USE } F _e → {} }", "a"), "err": ("!i V", "^ @ !i V { F y }", "?? CALL { T _n → {} F a → { USE } }", "a"),
    "nested": ("?Bx", "^ @ ?Bx { T @ Bx { y 1 } }", "?? CALL { T a → { USE } F → {} }", ". a v"), "enum": ("En", "^ @ En { Has y }", "?? CALL { Has a → { USE } No → {} }", "a"),
    "early": ("?Bx", "? != 0 ( nurl_argc ) { ^ @ ?Bx { T @ Bx { y 1 } } } {} ^ @ ?Bx { F }", "?? CALL { T a → { USE } F → {} }", ". a v"),
    "arm": ("?V", "^ ? != 0 ( nurl_argc ) @ ?V { T y } @ ?V { F }", "?? CALL { T a → { USE } F → {} }", "a"),
}


def wrapped(t):
    """name -> (type, "wrapped", the function's or the closure's text)"""
    out, v = {}, TYPES[t][0]
    for val, (before, _, _) in WRAPPED.items():
        for res, (ty, text, _, _) in RESULTS.items():
            for place in ("function", "closure"):
                if place == "function" and val.startswith("captured"): continue
                head = "@ h%d b c V p Tw x" if place == "function" else ": ( @ TY b V Tw ) h%d \\ b c V p Tw x"
                body = "%s → TY { %s %s }" % (head, before, text)
                out["%s.wrapped.%s.%s-in-%s" % (t, val, res, place)] = (t, "wrapped", re.sub(r"\bV\b", lambda _: v, body.replace("TY", ty)))
    return out


def wrapped_program(t, names, texts):
    v, new, push, length = TYPES[t]
    here = [n.endswith("-in-function") for n in names]
    lines = prelude(t) + ["@ fresh b c %s a → %s { ? c { ^ a } {} ^ ( mk ) }" % (v, v)] + [f % k for k, f in enumerate(texts) if here[k]]
    lines += ["// push twice; the lengths of the result, then of the five it may be lent from",
              "@ once i k b c → v {", "    : %s p ( mk ) : Tw x @ Tw { ( mk ) ( mk ) }" % v, "    : %s kp ( mk ) : Tw kx @ Tw { ( mk ) ( mk ) } : ( Vec %s ) kf ( mkvv )" % (v, v)]
    for k, name in enumerate(names):
        _, _, use, part = RESULTS[name.split(".")[3].split("-")[0]]
        use = use.replace("CALL", "( h%d c p x )" % k)
        lines += ["    ? == k %d {" % k] + (["        " + texts[k] % k] if not here[k] else [])
        lines += ["        { %s }" % use.replace("USE", "%s ( nurl_println_int %s )" % (push % part, length % part)), "        { %s }" % use.replace("USE", push % part), "    } {}"]
    lines += ["    " + " ".join("( nurl_println_int %s )" % (length % o) for o in ("p", ". x a", "kp", ". kx a", "( vec_at [%s] kf 0 )" % v)), "}",
              "@ run i k b c → v { ( once k c ) }"] + ENTRY
    return "\n".join(lines) + "\n"


SHOWS = {"join_local_mutable", "block_join", "block_join_local", "block_join_name", "block_join_match", "arm_join_local", "defer_join", "defer_join_local", "falls_block_join", "falls_block_join_local"}


def functions():
    """name -> (type, source, the function's text)"""
    out = {}
    for t, (v, new, push, length) in TYPES.items():
        for src, (param, _, _, accesses) in all_sources(t).items():
            mode, first = MODES.get(src.split("_")[0], ("", ""))
            first = first.replace("LEN", length % "y")
            for acc, (before, x, after) in accesses.items():
                for way, text in WAYS.items():
                    falls = way.startswith("falls")
                    if falls and after: continue
                    body = re.sub(r"\bV\b", lambda _: v, re.sub(r"\bX\b", lambda _: x, text.replace("NEW", new)))
                    out["%s.%s.%s.%s" % (t, src, acc, way)] = (t, src, "@ h%%d b c %s%s p %s y → %s { %s%s %s %s %s}" % (
                        mode, param, v, v, first, before, body, after, "^ y " if after else ""))
        if t in ("vec", "string"): out.update(literals(t) | wrapped(t))
        if t == "nocopy": out.update(literals(t))
        if t in ("vec", "record"): out.update(given(t))
    return out


# `main` runs function number argv[1] with c = argv[2]; without arguments all of
# them, each with both, a line `;` after each
ENTRY = ["@ main → i {", "    ? == ( nurl_argc ) 1 {", "        : ~ i n 0",
         "        ~ < n %d { ( run n T ) ( balance ) ( nurl_println `;` ) ( run n F ) ( balance ) ( nurl_println `;` ) = n + n 1 }" % AT_ONCE, "        ^ 0", "    } {}",
         "    : i k ( nurl_str_to_int ( nurl_argv 1 ) )", "    ( run k != 0 ( nurl_str_eq ( nurl_argv 2 ) `T` ) ) ( balance )", "    ^ 0", "}"]


def prelude(t):
    """the types, and the functions values go through"""
    v, new, _, _ = TYPES[t]
    return ["$ `stdlib/core/string.nu`", "$ `stdlib/core/vec.nu`",
             ": ~ i born 0 : ~ i gone 0", ": Nc { ( Vec i ) v i n }", "%% Drop Nc { @ drop Nc x → v { = gone + gone 1 } }".replace("%%", "%"),
             "@ mknc → Nc { = born + born 1 ^ @ Nc { ( vec_new [i] ) 1 } }",
             "// a destructor runs once for each value made",
             "@ balance → v { ? != born gone { ( nurl_print `destructors run: ` ) ( nurl_print_int gone ) ( nurl_print `, values made: ` ) ( nurl_println_int born ) } {} }",
             ": Rc { ( Vec i ) v i n }", ": | Eg { Nu Fu ( Vec i ) }", ": Cs { ( @ i b ) f }",
             "@ mkcs → Cs { : ( Vec i ) v ( vec_new [i] ) ^ @ Cs { \\ b more → i { ? more { ( vec_push [i] v 1 ) } {} ^ ( vec_len [i] v ) } } }",
             "@ clpush Cs x → v { : ( @ i b ) g . x f : i _n ( g T ) }", "@ cllen Cs x → i { : ( @ i b ) g . x f ^ ( g F ) }", ": Bx { %s v i n }" % v, ": | En { No Has %s }" % v, ": | Eb { Nob Hasb Bx }", ": Ob { ?%s v i n }" % v,
             ": Tw { %s a %s b }" % (v, v), ": Th { %s a %s b %s c }" % (v, v, v), ": | Et { None Two Tw }", ": | Ev { Neither Both %s %s All %s %s %s Box Tw %s }" % ((v,) * 6), ": Fv { Ev v i n }",
             "@ mk → %s { ^ %s }" % (v, new),
             "@ may b c → ?i { ? c { ^ @ ?i { T 1 } } {} ^ @ ?i { F } }",
             "@ id %s a → %s { ^ a }" % (v, v),
             "@ again %s a → %s { : ~ %s r a ^ r }" % (v, v, v), "@ part Bx b → %s { ^ . b v }" % v,
             "@ pick b c %s a %s z → %s { ? c { ^ a } {} ^ z }" % (v, v, v),
             "@ mkbs → ( Vec Bx ) { : ( Vec Bx ) r ( vec_new [Bx] ) ( vec_push [Bx] r @ Bx { %s 1 } ) ^ r }" % new,
             "@ mkvv → ( Vec %s ) { : ( Vec %s ) r ( vec_new [%s] ) ( vec_push [%s] r %s ) ^ r }" % (v, v, v, v, new)]


def program(t, src, names, texts):
    """one program of functions of one type and source"""
    if src == "literal": return literal_program(t, names, texts)
    if src == "name": return given_program(t, names, texts)
    if src == "wrapped": return wrapped_program(t, names, texts)
    v, new, push, length = TYPES[t]
    param, make, now, _ = all_sources(t)[src]
    o = make if src.split("_")[0] in TAKEN else "o"
    lines = prelude(t) + ["@ eat sink %s a → v {}" % param]
    lines += [f % k for k, f in enumerate(texts)]
    lines += ["// push twice; the lengths of the result, the original and the other parameter",
              "@ run i k b c → v {", "    : %s%s o %s" % ("~ " * src.startswith("inout_"), param, make), "    : %s y %s" % (v, new)]
    for k in range(len(texts)):
        lines += ["    ? == k %d {" % k,
                  "        { : %s r ( h%d c %s y ) %s ( nurl_println_int %s ) }" % (v, k, o, push % "r", length % "r"),
                  "        %s" % push % ("( h%d c %s y )" % (k, o)), "    } {}"]
        if o != "o": lines[-1:] = ["        { : %s a %s : %s r ( h%d c a y ) }" % (param, o, v, k), "    } {}"]
    lines += ["    ( nurl_println_int %s )" % now, "    ( nurl_println_int %s )" % (length % "y"), "}"] + ENTRY + [
              "@ below %s a → %s { ^ a }" % (v, v)]
    return "\n".join(lines) + "\n"


def expected(name, c):
    """what the program may print: the result's length after one push, then the
    original's and the other parameter's after two"""
    _, src, acc, way = name.split(".")
    if src == "literal":
        if not lends(name): return ["1 1 1 0 0 0 0" if SHAPES[way][0] == "Th" or way in ("variant_pair_own", "variant_box", "variant_box_lent") else "1 1 0 0 0 0"]
        # (two names of one value: the second push is one into the same value)
        a, b = ("x" if "part" in f else "q" if f in ("join", "join_bound") and not c else "p" for f in acc.split("-"))
        return ["1 %d %d 0 %d %d" % ((2 if a == b else 1,) + tuple((a + b).count(o) for o in "xpq"))]
    if src == "wrapped":
        own, whose = "1 0 0 0 0 0", WRAPPED[acc][1:]
        lent = "1 " + " ".join("2" if o == whose[not c] else "0" for o in ("p", "x", "kp", "kx", "kf"))
        # (…copied in the literal of a join's arm)
        return [own] if way.endswith("-in-closure") or way.startswith("arm-") or COPIES.search(name) else [lent]
    if src == "name":
        first, second, third = (GIVEN[g][3] for g in acc.split("-"))
        whose = [{"p if c": "p" if c else ""}.get(g, g) for g in (third, second if c else first)]
        per_path = " ".join("1 " + " ".join("2" if o == w else "0" for o in "xpf") for w in whose)
        # (a name for what a local still owns, on some path: the result is the
        # caller's own on every path, so what the others lend is copied)
        vals = acc.split("-")
        return [per_path] + ["1 0 0 0 1 0 0 0"] * (vals[0] == "local" or not {"field", "element", "call_field", "payload"}.isdisjoint(vals))
    if src.split("_")[0] in TAKEN: src = "made"
    if src.startswith("inout_"): src = src[len("inout_"):]
    if src == "replaced": src = "made"
    other = not c and ("y" in re.findall(r"\w+", WAYS[way]) or way in FRESH)
    # (a result that on the other runs is part of a value the function
    # releases, or lent out of one by a call, may be the caller's on every run:
    # then the other parameter is copied, and on both runs the same is done)
    # (`^ ( id r )` of a name that holds a value of the function's own on the
    # other runs: what the call lends out of it is copied)
    if way == "made_through" and not other and src != "made": return ["1 2 0", "1 0 0"]
    # (a join at the end of a block, or under a `;`, or one that a `: ~` name is
    # given, moves nothing out of its arms: where one may show a local's value,
    # what the other lends is copied)
    if way in SHOWS and (src in ("made",) or "( mk )" in WAYS[way] or way == "block_join_name"):
        return ["1 0 2", "1 0 0"] if other and way not in FRESH else ["1 0 0"] if other or src == "made" else ["1 2 0", "1 0 0"]
    if other: return ["1 0 0"] if way in FRESH else ["1 0 2", "1 0 0"] if src == "made" else ["1 0 2"]
    return ["1 0 0"] if src == "made" else ["1 2 0"]


REFUSED = os.path.join(HERE, "handback.refused")


def read_refused():
    """names of handback.refused: a line has TYPE.SOURCE.ACCESS and its ways"""
    out = set()
    if os.path.exists(REFUSED):
        for line in open(REFUSED):
            if not line.startswith("#"): out.update("%s.%s" % (line.split()[0], way) for way in line.split()[1:])
    return out


def write_refused(names):
    ways = {}
    for n in names: ways.setdefault(n.rsplit(".", 1)[0], []).append(n.rsplit(".", 1)[1])
    order = list(WAYS) + list(SHAPES)
    with open(REFUSED, "w") as fh:
        fh.write("# What nurlc refuses of handback.py's functions over a type that cannot be copied\n"
                 "# (written by `handback.py --only nocopy. --write`): where the value is, then the ways\n"
                 "# (of a literal: how its fields are named, then the literals).\n")
        for k, v in ways.items(): fh.write("%s %s\n" % (k, " ".join(sorted(v, key=order.index))))


def known(name):
    return next((task for pattern, task in KNOWN.items() if re.search(pattern, name)), None)


class Runner:
    def __init__(self, a, tmp):
        self.nurlc, self.root, self.tmp, self.log = a.nurlc, a.root, tmp, []
        self.refused, self.tsv = 0, a.tsv
        self.listed, self.met = read_refused(), []
        self.runtime = os.path.join(tmp, "runtime.o")
        # (each program is linked with a runtime of its own build: sanitized)
        subprocess.run(["clang", "-c", "-O1", "-g", "-w", "-fsanitize=address", os.path.join(a.root, "stdlib/runtime.c"), "-o", self.runtime], check=True)

    def build(self, group, names, texts, n):
        t, src = group
        f = os.path.join(self.tmp, "p%d" % n)
        with open(f + ".nu", "w") as fh: fh.write(program(t, src, names, texts))
        # (…and the program too: only a function nurlc marks is sanitized, the
        # runtime alone sees no read of freed memory in the code of the program)
        p = subprocess.run([self.nurlc, "--sanitize-address", f + ".nu"], capture_output=True, cwd=self.root, env=dict(os.environ, NURL_STDLIB=self.root))
        if p.returncode: return None, p.stderr.decode(errors="replace")
        with open(f + ".ll", "wb") as fh: fh.write(p.stdout)
        q = subprocess.run(["clang", "-w", "-O0", "-fsanitize=address", f + ".ll", self.runtime, "-o", f, "-lm", "-lpthread", "-ldl"], capture_output=True)
        if q.returncode: return None, "clang: " + q.stderr.decode(errors="replace")
        return f, ""

    def all_right(self, exe, names):
        """does the program, run whole, print what it should and end clean?"""
        if any(map(known, names)): return False
        try:
            r = subprocess.run([exe], capture_output=True, timeout=60, env=SANITIZE)
        except subprocess.TimeoutExpired:
            return False
        got = [" ".join(x.split()) for x in r.stdout.decode(errors="replace").split(";")]
        return not r.returncode and all(got[2 * k + (not c)] in expected(name, c) for k, name in enumerate(names) for c in (True, False))

    def group(self, job):
        """findings of one program's functions, and how many were run"""
        n, group, names, texts = job
        exe, err = self.build(group, names, texts, n)
        if exe is None:
            if len(names) == 1 and known(names[0]):
                self.refused += 1
                return [], 1
            if len(names) == 1 and names[0].startswith("nocopy.") and "error: " in err and not err.startswith("clang: "):
                self.met.append(names[0])
                if names[0] in self.listed:
                    self.refused += 1
                    return [], 1
            if len(names) == 1: return [(names[0], "refused: " + "\n".join(re.findall(r"error: .*", err)[:1] or [err[:300]]))], 0
            found, ran = [], 0  # (which of them?)
            for k, (name, text) in enumerate(zip(names, texts)):
                f, r = self.group(("%s_%d" % (n, k) if isinstance(n, str) else n * 1000 + k, group, [name], [text]))
                found += f
                ran += r
            return found, ran
        found = [(n, "it is not refused any more: --write handback.refused") for n in names if n in self.listed]
        if not self.tsv and not found and self.all_right(exe, names):
            for s in ("", ".ll", ".nu"): os.remove(exe + s)
            return [], len(names)
        for k, name in enumerate(names):
            self.log.append("%s\t-\tbuilt" % name)
            before = len(found)
            for c in (True, False):
                if not c and group[1] not in ("literal", "name", "wrapped") and not re.search(r"\bc\b", WAYS[name.split(".")[3]]): continue
                try:
                    r = subprocess.run([exe, str(k), "T" if c else "F"], capture_output=True, timeout=60, env=SANITIZE)
                except subprocess.TimeoutExpired:
                    found.append((name, "c = %s: it hangs" % c))
                    continue
                got, want = " ".join(r.stdout.decode(errors="replace").split()), expected(name, c)
                bad = re.search(r"SUMMARY: \w+: (.*)", r.stderr.decode(errors="replace"))
                self.log.append("%s\t%s\t%s" % (name, "TF"[not c], bad[1][:60] if bad else got))
                if bad: found.append((name, "c = %s: %s" % (c, bad[1][:120])))
                elif r.returncode: found.append((name, "c = %s: it ends with %d" % (c, r.returncode)))
                elif got not in want: found.append((name, "c = %s: lengths %s, not %s (the result, the original, the other parameter)" % (c, got, " or ".join(want))))
            if known(name):
                right = len(found) == before
                del found[before:]
                if right: found.append((name, "it is right now: take it out of KNOWN (%s)" % known(name)))
                else: self.refused += 1
        for s in ("", ".ll", ".nu"):
            os.remove(exe + s)
        return found, len(names)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--nurlc", default=os.path.join(ROOT, "build", "nurlc"))
    ap.add_argument("--root", default=ROOT)
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    ap.add_argument("--only", default="", help="only names that hold this text")
    ap.add_argument("--show")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--tsv", help="every run's outcome, a line each")
    ap.add_argument("--refused", action="store_true", help="compile what handback.refused names too")
    ap.add_argument("--write", action="store_true", help="write handback.refused anew (with --only nocopy.)")
    a = ap.parse_args()
    a.nurlc, a.root = os.path.abspath(a.nurlc), os.path.abspath(a.root)
    fns = {n: f for n, f in functions().items() if a.only in n}
    if a.show:
        if a.show not in fns: ap.error("no function %r (--list)" % a.show)
        t, src, text = fns[a.show]
        print(program(t, src, [a.show], [text]), end="")
        return 0
    if a.list:
        print("\n".join(fns))
        return 0
    groups, listed = {}, read_refused()
    left = 0 if a.refused or a.write else len(listed & set(fns))
    for n, (t, src, text) in fns.items():
        if not left or n not in listed: groups.setdefault((t, src), []).append((n, text))
    # (those known to be wrong by themselves: the others then run at once)
    alone = lambda f: known(f[0]) or f[0] in listed
    jobs = [(g, some[k:k + AT_ONCE]) for g, fs in groups.items() for some in ([f for f in fs if not alone(f)], [f for f in fs if alone(f)])
            for k in range(0, len(some), AT_ONCE)]
    with tempfile.TemporaryDirectory(prefix="handback.") as tmp, concurrent.futures.ThreadPoolExecutor(a.jobs) as ex:
        r = Runner(a, tmp)
        res = list(ex.map(r.group, [(i, g, [n for n, _ in fs], [x for _, x in fs]) for i, (g, fs) in enumerate(jobs, 1)]))
    if a.write: write_refused([n for n in fns if n in set(r.met)])
    found = [f for fs, _ in res for f in fs if not (a.write and (f[1].startswith("refused: ") and f[0] in r.met or "--write" in f[1]))]
    if a.tsv:
        with open(a.tsv, "w") as fh: fh.write("".join(x + "\n" for x in sorted(r.log)))
    for name, what in found: print("%s\n    %s" % (name, what))
    print("handback: %d functions, %d run, %d refused or wrong as expected%s, %d finding(s)" % (
        len(fns), sum(n for _, n in res) - r.refused, r.refused, ", %d listed as refused and not compiled" % left if left else "", len(found)))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
