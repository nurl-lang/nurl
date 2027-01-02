#!/usr/bin/env python3
"""The library's containers and handles, each way an element leaves one: does nurlc know
what goes with it?

A container lets go of an element by a dozen functions, and some of them work in memory
managed by hand, where nurlc reads no body: what goes is known from a summary, from types,
or not at all (AGORA-2270). Each program here fills a container with an element whose
release replaces a value that is viewed, has the element leave, and reads the view:

- the element is a closure whose capture has a `% Drop`, a struct that holds one, or a
  value with a `% Drop` itself;
- it leaves by a function of the container's, with the container, or as a copy that is let
  go of (a closure's copy takes what has no copy along, MEMORY.md §7.5);
- in the function that made the container, or in one that it is handed to.

And each container holds a view, whose value is given another, or not, before it is read
out of there. So it is known of each program whether it is wrong, and nothing is run.

    tools/fuzz/containers.py [--nurlc ROOT] [--keep DIR] [PATTERN ...]

Exit 1 when a wrong program is accepted or a right one refused. PATTERN: a regular
expression that the names of the programs to ask match.
"""
import argparse, os, re, shutil, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

from clofuzz import ROOT, nurlc

IMPORTS = {"box_": "core/box", "arc_": "std/arc", "map_": "std/hashmap", "heap_": "std/heap", "lru_": "std/lru",
           "ordmap_": "std/ordmap", "btree_": "std/btree", "deque_": "std/deque", "dict_": "std/dict"}
PRELUDE = """$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }
: Wr { ( Rc ( Vec i ) ) r }
% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }
: Hold { ( @ i ) f i n }
@ writer sink Wr x → ( @ i ) { ^ \\ → i { ^ ( rc_strong [( Vec i )] . x r ) } }
"""
# The element: its type, one that replaces what is viewed when it goes, and another.
ELEMENTS = {
    "closure": ("( @ i )", "( writer @ Wr { ( rc_clone [( Vec i )] r ) } )", "\\ → i { ^ 0 }"),
    "struct": ("Hold", "@ Hold { ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) 1 }", "@ Hold { \\ → i { ^ 0 } 1 }"),
    "drop": ("Wr", "@ Wr { ( rc_clone [( Vec i )] r ) }", "@ Wr { ( rc_new [( Vec i )] ( vec_new [i] ) ) }"),
}
VIEW = ("( Slice i )", "( slice_from_vec [i] v )", "( slice_from_vec [i] u )")
KEY = "\\ i k → i { ^ ( hash_int k ) } \\ i a i b → b { ^ == a b }"
CMP = "\\ i a i b → i { ^ - a b }"
TOP = "\\ $E a $E b → i { ^ 0 }"


def got(call): return "{ : ?$E q " + call + " }"
def own(call): return "{ : $E q " + call + " }"
def read(call): return "?? " + call + " { T x → ( first x ) F → 0 }"


# A container: its type, how one is made, how the element goes in, each way one leaves, and
# each way a view is read out of it. ($E the element's type, $M the element, $O another.)
CONTAINERS = {
    "vec": ("( Vec $E )", "( vec_new [$E] )", "( vec_push [$E] c $M )", {
        "put": "( vec_put [$E] c 0 $O )", "set": ": b q ( vec_set [$E] c 0 $O )", "replace": got("( vec_replace [$E] c 0 $O )"),
        "remove": got("( vec_remove [$E] c 0 )"), "pop": got("( vec_pop [$E] c )"),
        "match": ": i q ?? ( vec_pop [$E] c ) { T x → 1 F → 0 }", "clear": "( vec_clear [$E] c )",
        "truncate": ": b q ( vec_truncate [$E] c 0 )", "retain": "( vec_retain [$E] c \\ $E x → b { ^ F } )",
        "filter": "{ : ( Vec $E ) q ( vec_filter [$E] c \\ $E x → b { ^ T } ) }",
        "clone": "{ : ( Vec $E ) q ( vec_clone [$E] c ) }",
        "extend": "{ : ( Vec $E ) q ( vec_new [$E] ) ( vec_extend [$E] q c ) }",
        "free": "( vec_free [$E] c )", "append": "{ : ( Vec $E ) q ( vec_new [$E] ) ( vec_append [$E] q c ) }"}, {
        "pop": read("( vec_pop [$E] c )"), "get": read("( vec_get [$E] c 0 )"), "at": "( first ( vec_at [$E] c 0 ) )",
        "remove": read("( vec_remove [$E] c 0 )"), "filter": "( first ( vec_at [$E] ( vec_filter [$E] c \\ $E x → b { ^ T } ) 0 ) )"}),
    "box": ("( Box $E )", "( box_new [$E] $M )", "", {
        "set": "( box_set [$E] c $O )", "replace": own("( box_replace [$E] c $O )"), "into": own("( box_into [$E] c )"),
        "clone": "{ : ( Box $E ) q ( box_clone [$E] c ) }", "free": "( box_free [$E] c )"}, {
        "get": "( first ( box_get [$E] c ) )", "into": "( first ( box_into [$E] c ) )"}),
    "rc": ("( Rc $E )", "( rc_new [$E] $M )", "", {
        "set": "( rc_set [$E] c $O )", "replace": own("( rc_replace [$E] c $O )"), "free": "( rc_free [$E] c )"}, {
        "get": "( first ( rc_get [$E] c ) )"}),
    "map": ("( HashMap i $E )", "( map_new [i $E] )", got(f"( map_set [i $E] c 1 $M {KEY} )"), {
        "set": got(f"( map_set [i $E] c 1 $O {KEY} )"), "remove": got(f"( map_remove [i $E] c 1 {KEY} )"),
        "values": "{ : ( Vec $E ) q ( map_values [i $E] c ) }", "clone": "{ : ( HashMap i $E ) q ( map_clone [i $E] c ) }",
        "free": "( map_free [i $E] c )"}, {
        "get": read(f"( map_get [i $E] c 1 {KEY} )"), "remove": read(f"( map_remove [i $E] c 1 {KEY} )"),
        "values": "( first ( vec_at [$E] ( map_values [i $E] c ) 0 ) )"}),
    "heap": ("( Heap $E )", "( heap_new [$E] )", f"( heap_push [$E] c $M {TOP} )", {
        "pop": got(f"( heap_pop [$E] c {TOP} )"), "free": "( heap_free [$E] c )"}, {
        "pop": read(f"( heap_pop [$E] c {TOP} )"), "peek": read("( heap_peek [$E] c )")}),
    "lru": ("( LruCache $E )", "( lru_new [$E] 1 )", got("( lru_put [$E] c `a` $M )"), {
        "put": got("( lru_put [$E] c `a` $O )"), "evict": got("( lru_put [$E] c `b` $O )"),
        "remove": got("( lru_remove [$E] c `a` )"), "oldest": got("( lru_pop_oldest [$E] c )"), "free": "( lru_free [$E] c )"}, {
        "get": read("( lru_get [$E] c `a` )"), "remove": read("( lru_remove [$E] c `a` )"),
        "evict": read("( lru_put [$E] c `b` $O )"), "oldest": read("( lru_pop_oldest [$E] c )")}),
    "ordmap": ("( OrdMap i $E )", "( ordmap_new [i $E] )", got(f"( ordmap_set [i $E] c 1 $M {CMP} )"), {
        "set": got(f"( ordmap_set [i $E] c 1 $O {CMP} )"), "remove": got(f"( ordmap_remove [i $E] c 1 {CMP} )"),
        "free": "( ordmap_free [i $E] c )"}, {
        "get": read(f"( ordmap_get [i $E] c 1 {CMP} )"), "remove": read(f"( ordmap_remove [i $E] c 1 {CMP} )"),
        "at": read("( ordmap_val_at [i $E] c 0 )")}),
    "btree": ("( BTree i $E )", "( btree_new [i $E] )", got(f"( btree_set [i $E] c 1 $M {CMP} )"), {
        "set": got(f"( btree_set [i $E] c 1 $O {CMP} )"), "remove": got(f"( btree_remove [i $E] c 1 {CMP} )"),
        "free": "( btree_free [i $E] c )"}, {
        "get": read(f"( btree_get [i $E] c 1 {CMP} )"), "remove": read(f"( btree_remove [i $E] c 1 {CMP} )"),
        "at": read("( btree_val_at [i $E] c 0 )")}),
    "deque": ("( Deque $E )", "( deque_new [$E] )", "( deque_push_back [$E] c $M )", {
        "pop": got("( deque_pop_front [$E] c )"), "last": got("( deque_pop_back [$E] c )"), "clear": "( deque_clear [$E] c )",
        "free": "( deque_free [$E] c )"}, {
        "pop": read("( deque_pop_front [$E] c )"), "get": read("( deque_get [$E] c 0 )")}),
    "dict": ("( Dict $E )", "( dict_new [$E] )", ": b q0 ( dict_set [$E] c `a` $M )", {
        "set": ": b q ( dict_set [$E] c `a` $O )", "clone": "{ : ( Dict $E ) q ( dict_clone [$E] c ) }"}, {}),
}
# What lends an element: nothing goes. (Not `rc_clone`: for all that is known where the clone
# goes, it may be the last share, and is refused on purpose.)
LENDS = {
    "vec": {"get": got("( vec_get [$E] c 0 )"), "find": got("( vec_find [$E] c \\ $E x → b { ^ T } )"),
            "each": "( vec_each [$E] c \\ $E x → v { } )", "loop": "~ x c { }"},
    "map": {"get": got(f"( map_get [i $E] c 1 {KEY} )"), "each": "( map_each [i $E] c \\ i k $E x → v { } )"},
    "heap": {"peek": got("( heap_peek [$E] c )")},
    "lru": {"get": got("( lru_get [$E] c `a` )"), "peek": got("( lru_peek [$E] c `a` )"), "each": "( lru_each [$E] c \\ s k $E x → v { } )"},
    "ordmap": {"get": got(f"( ordmap_get [i $E] c 1 {CMP} )"), "at": got("( ordmap_val_at [i $E] c 0 )")},
    "btree": {"get": got(f"( btree_get [i $E] c 1 {CMP} )"), "at": got("( btree_val_at [i $E] c 0 )"),
              "each": "( btree_each [i $E] c \\ i k $E x → v { } )"},
    "deque": {"get": got("( deque_get [$E] c 0 )"), "front": got("( deque_front [$E] c )")},
}
SHARED = """    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
"""
LOOK = "( slice_from_vec [i] ( rc_get [( Vec i )] r ) )"


def whole(text):
    """…with what it imports."""
    return "".join(f"$ `stdlib/{m}.nu`\n" for p, m in IMPORTS.items() if f"( {p}" in text) + PRELUDE + text


def programs():
    """(name, source, is it wrong)"""
    for c, (ty, new, fill, leave, views) in CONTAINERS.items():
        for e, (et, mine, other) in ELEMENTS.items():
            def f(s): return s.replace("$E", et).replace("$M", mine).replace("$O", other)
            make = f"    : {f(ty)} c {f(new)}\n    {f(fill)}\n"
            ways = [(op, tx, True) for op, tx in leave.items()] + [(op, tx, False) for op, tx in LENDS.get(c, {}).items()]
            for op, tx, wrong in ways:
                name = f"{c}_{op}_{e}"
                yield (name + "_here", whole("@ main → i {\n" + SHARED + make + f"    : ( Slice i ) w {LOOK}\n    {f(tx)}\n    ^ ( first w )\n}}\n"), wrong)
                sink = "sink " if op in ("free", "into", "append") else ""
                yield (name + "_callee", whole(f"@ go {sink}{f(ty)} c → v {{ {f(tx)} }}\n@ main → i {{\n" + SHARED + make
                                               + f"    : ( Slice i ) w {LOOK}\n    ( go c )\n    ^ ( first w )\n}}\n"), wrong)
            yield (f"{c}_goes_{e}", whole("@ main → i {\n" + SHARED + "    : ~ ( Slice i ) w ( slice_empty [i] )\n    {\n" + make
                                          + f"        = w {LOOK}\n    }}\n    ^ ( first w )\n}}\n"), True)
        et, mine, other = VIEW
        for op, tx in views.items():
            def f(s): return s.replace("$E", et).replace("$M", mine).replace("$O", other)
            sink = "sink " if op == "into" else ""
            make = ("    : ~ ( Vec i ) v ( vec_new [i] )\n    ( vec_push [i] v 7 )\n    : ( Vec i ) u ( vec_new [i] )\n    ( vec_push [i] u 8 )\n"
                    f"    : {f(ty)} c {f(new)}\n    {f(fill)}\n")
            for where in ("here", "callee"):
                go = f"@ go {sink}{f(ty)} c ( Vec i ) u → i {{ ^ {f(tx)} }}\n" if where == "callee" else ""
                use = "( go c u )" if go else f(tx)
                for wrong in (True, False):
                    yield (f"{c}_{op}_view_{where}_{'wrong' if wrong else 'right'}",
                           whole(go + "@ main → i {\n" + make + ("    = v ( vec_new [i] )\n" if wrong else "")
                                 + f"    : i y {use}\n    ( nurl_println_int y )\n    ^ 0\n}}\n"), wrong)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--nurlc", metavar="ROOT", default=ROOT, help="the root of the toolchain to ask (this checkout's)")
    ap.add_argument("--keep", help="directory for the programs that it has wrong")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    ap.add_argument("pattern", nargs="*")
    a = ap.parse_args()
    work = tempfile.mkdtemp(prefix="containers.")
    try:
        todo = [p for p in programs() if not a.pattern or any(re.search(x, p[0]) for x in a.pattern)]

        def ask(p):
            path = f"{work}/{p[0]}.nu"
            with open(path, "w") as f: f.write(p[1])
            return nurlc(a.nurlc, path)

        with ThreadPoolExecutor(a.jobs) as ex: said = list(ex.map(ask, todo))
        holes = [p for p, (ok, _) in zip(todo, said) if ok and p[2]]
        refused = [(p, err) for p, (ok, err) in zip(todo, said) if not ok and not p[2]]
        wrong = sum(p[2] for p in todo)
        print(f"containers: {len(todo)} programs: {wrong} wrong, {len(holes)} of them accepted; "
              f"{len(todo) - wrong} right, {len(refused)} of them refused")
        for p in holes: print(f"  {p[0]}: accepted, and reads what has gone")
        for p, err in refused: print(f"  {p[0]}: refused: {next((l for l in err.splitlines() if 'error' in l), err)[:200]}")
        if a.keep:
            os.makedirs(a.keep, exist_ok=True)
            for p in holes + [p for p, _ in refused]: shutil.copy(f"{work}/{p[0]}.nu", a.keep)
        return 1 if holes or refused else 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
