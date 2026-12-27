// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// reach.nu — which functions of a program a run can enter, read off the
// core IR: the walk of panics.nu's list, and what `certify` leaves out of
// the certificate's term (AGORA-1870).
//
// A package's `main.nu` compiles its whole library, so a program's core IR
// holds functions that no run enters. `reach_cut` takes them out of the
// text the term and `C.Elab`'s words are made of.
//
// The walk takes in more than a run can reach, never less:
//
//   - from `main`, what each `init` line runs before it, and every hook the
//     compiler calls at no statement (`reach_is_hook`), the standard
//     library's too;
//   - from a function: each function it calls, the body of each closure it
//     makes (made is taken as run, so a library function whose body the IR
//     does not hold runs only closures that are reached already), and every
//     impl of a `dyn` method it calls.
//
// Nothing rests on the walk that is not checked after it: a translated
// function that called one left out would have no term, and an assumed one's
// premise is its whole behaviour, what it calls included. What a term never
// shows, a hook, is an entry.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `coreir.nu`

@ __rc_hash String x → i { ^ ( hash_string ( string_data x ) ) }

@ __rc_eq String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

@ reach_put ( HashMap String i ) m s key i v → v {
    : ?i _o ( map_set [String i] m ( string_from key ) v \ String x → i { ^ ( __rc_hash x ) } \ String p String q → b { ^ ( __rc_eq p q ) } )
}

// m[key], or `dflt`.
@ reach_get ( HashMap String i ) m s key i dflt → i {
    ^ ?? ( map_get [String i] m ( string_from key ) \ String x → i { ^ ( __rc_hash x ) } \ String p String q → b { ^ ( __rc_eq p q ) } ) { T x → x F → dflt }
}

// The functions of `ir` by name (the last record of a name), and its `dyn`
// methods by theirs.
: ReachIx {
    ( HashMap String i ) fns
    ( HashMap String i ) virts
}

@ reach_index CoreIR ir → ReachIx {
    : ( HashMap String i ) fns ( map_new [String i] )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        ( reach_put fns ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) k )
        = k + k 1
    }
    : ( HashMap String i ) virts ( map_new [String i] )
    = k 0
    ~ < k ( vec_len [CoreVirt] . ir virts ) {
        ( reach_put virts ( string_data . ( vec_at [CoreVirt] . ir virts k ) callee ) k )
        = k + k 1
    }
    ^ @ ReachIx { fns virts }
}

// Is `fn` code the compiler calls where no statement of the IR shows it: a
// `% Drop` impl (`drop__W`), or a handle's drop, copy, share, trace or
// crossing hook (`Kit_drop`; for an instance of a generic handle's,
// `Kit_drop__i64`, its template's name says so)?
@ reach_is_hook CoreFn fn → b {
    ? ( string_starts_with . fn name `drop__` ) { ^ T } {}
    : String n ? > ( string_len . fn template ) 0 . fn template . fn name
    ^ | | | | ( string_ends_with n `_drop` ) ( string_ends_with n `_clone` ) ( string_ends_with n `_share` ) ( string_ends_with n `_trace` ) ( string_ends_with n `_sendck` )
}

// The functions of `fn` that a run of it can enter next, onto `out` as
// indexes of ir.fns: its callees, the impls of its `dyn` calls, and the
// bodies of its closures.
@ reach_edges CoreIR ir CoreFn fn ReachIx ix ( Vec i ) out → v {
    : i nw ( vec_len [String] . fn words )
    : ~ i k 0
    ~ < + k 1 nw {
        : s w ( string_data ( vec_at [String] . fn words k ) )
        : b call != 0 ( nurl_str_eq w `call` )
        ? | call != 0 ( nurl_str_eq w `closure` ) {
            : s callee ( string_data ( vec_at [String] . fn words + k 1 ) )
            : i g ( reach_get . ix fns callee -1 )
            ? >= g 0 { ( vec_push [i] out g ) } {}
            : i v ? & call < g 0 ( reach_get . ix virts callee -1 ) -1
            ? >= v 0 {
                : CoreVirt cv ( vec_at [CoreVirt] . ir virts v )
                : ~ i q 0
                ~ < q ( vec_len [String] . cv impls ) {
                    : i h ( reach_get . ix fns ( string_data ( vec_at [String] . cv impls q ) ) -1 )
                    ? >= h 0 { ( vec_push [i] out h ) } {}
                    = q + q 1
                }
            } {}
        } {}
        = k + k 1
    }
}

// The walk from the entries. The answer holds each function's parent, on a
// shortest chain from an entry (-1 for an entry, -2 for one not reached);
// `order` gets the reached functions in the order they are reached.
@ reach_walk CoreIR ir ReachIx ix ( Vec i ) order → ( Vec i ) {
    : i nf ( vec_len [CoreFn] . ir fns )
    : ( Vec i ) par ( vec_new [i] )
    : ~ i k 0
    ~ < k nf { ( vec_push [i] par -2 ) = k + k 1 }
    : i mi ( reach_get . ix fns `main` -1 )
    ? >= mi 0 { ( vec_put [i] par mi -1 ) ( vec_push [i] order mi ) } {}
    = k 0
    ~ < k ( vec_len [CoreInit] . ir inits ) {
        : i g ( reach_get . ix fns ( string_data . ( vec_at [CoreInit] . ir inits k ) func ) -1 )
        ? & >= g 0 == ( vec_at [i] par g ) -2 { ( vec_put [i] par g -1 ) ( vec_push [i] order g ) } {}
        = k + k 1
    }
    = k 0
    ~ < k nf {
        ? & == ( vec_at [i] par k ) -2 ( reach_is_hook ( vec_at [CoreFn] . ir fns k ) ) { ( vec_put [i] par k -1 ) ( vec_push [i] order k ) } {}
        = k + k 1
    }
    : ~ i h 0
    ~ < h ( vec_len [i] order ) {
        : i f ( vec_at [i] order h )
        : ( Vec i ) out ( vec_new [i] )
        ( reach_edges ir ( vec_at [CoreFn] . ir fns f ) ix out )
        : ~ i q 0
        ~ < q ( vec_len [i] out ) {
            : i g ( vec_at [i] out q )
            ? == ( vec_at [i] par g ) -2 { ( vec_put [i] par g f ) ( vec_push [i] order g ) } {}
            = q + q 1
        }
        = h + h 1
    }
    ^ par
}

@ __rc_lib String file → b { ^ ( string_starts_with file `stdlib/` ) }

// The program's own functions that no run enters, by name. None where the
// walk cannot answer: a text that is no core IR, a program with no `main`,
// one with a name that has two records, or with a construct that the IR
// does not show (`opaque`) in a function that is reached.
@ __rc_left s core → ( HashMap String i ) {
    : ( HashMap String i ) left ( map_new [String i] )
    ?? ( core_read_strict core ) {
        T ir → {
            : ReachIx ix ( reach_index ir )
            : i nf ( vec_len [CoreFn] . ir fns )
            ? | < ( reach_get . ix fns `main` -1 ) 0 != ( map_len [String i] . ix fns ) nf { ^ left } {}
            : ( Vec i ) order ( vec_new [i] )
            : ( Vec i ) par ( reach_walk ir ix order )
            : ~ i k 0
            ~ < k nf {
                : CoreFn fn ( vec_at [CoreFn] . ir fns k )
                ? == ( vec_at [i] par k ) -2 {
                    ? ! ( __rc_lib . fn file ) { ( reach_put left ( string_data . fn name ) 1 ) } {}
                } {
                    ? ( __rc_opaque fn ) { ^ ( map_new [String i] ) } {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ left
}

@ __rc_opaque CoreFn fn → b {
    : i nw ( vec_len [String] . fn words )
    : ~ i k 0
    ~ < k nw {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . fn words k ) ) `opaque` ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Core IR `core` without the program's own functions that no run enters
// (their `fn` … `endfn` lines; every other line stays as it is), and their
// names, in the order of the IR.
: Reached {
    String core
    ( Vec String ) left
}

@ reach_cut String core → Reached {
    : ( Vec String ) names ( vec_new [String] )
    : ( HashMap String i ) left ( __rc_left ( string_data core ) )
    ? == 0 ( map_len [String i] left ) { ^ @ Reached { ( string_clone core ) names } } {}
    : ( Slice u ) t ( slice_of_str ( string_data core ) )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap n )
    // (the text from `st` on is not written yet)
    : ~ i st 0
    : ~ b cut F
    : ~ i a 0
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        : i nxt ? < z n + z 1 z
        ? cut {
            ? & == - z a 5 ( __rc_at t a `endfn` ) { = cut F = st nxt } {}
        } {
            ? & > - z a 3 ( __rc_at t a `fn	` ) {
                : ~ i e + a 3
                ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
                : String nm ( string_new )
                ( string_push_window nm t + a 3 - e + a 3 )
                ? == 1 ( reach_get left ( string_data nm ) 0 ) {
                    ( string_push_window o t st - a st )
                    ( vec_push [String] names nm )
                    = cut T
                } {}
            } {}
        }
        = a nxt
    }
    ? ! cut { ( string_push_window o t st - n st ) } {}
    ^ @ Reached { o names }
}

// Does t[a …) start with `w`, which the caller knows fits?
@ __rc_at ( Slice u ) t i a s w → b {
    : ( Slice u ) wv ( slice_of_str w )
    : ~ i k 0
    ~ < k ( slice_len [u] wv ) {
        ? != ( slice_byte t + a k ) ( slice_byte wv k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is `name` one of the functions left out?
@ reach_left ( Vec String ) left s name → b {
    : ~ i k 0
    ~ < k ( vec_len [String] left ) {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] left k ) ) name ) { ^ T } {}
        = k + k 1
    }
    ^ F
}
