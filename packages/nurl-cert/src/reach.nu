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
    : String o ( __rc_cut core left names )
    ^ @ Reached { o names }
}

// `core` without the functions that `what` holds with 1 (their names go onto
// `cut`; a global one of them makes at start is there with `-` for what makes
// it and for its type, AGORA-1644), and with `open` for the statements of one it holds with 2, `open
// threads` with 3.
@ __rc_cut String core ( HashMap String i ) what ( Vec String ) cut → String {
    : ( Slice u ) t ( slice_of_str ( string_data core ) )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap n )
    // (the text from `st` on is not written yet; `in`: what is done with the
    // function the line is in)
    : ~ i st 0
    : ~ i in 0
    : ~ i a 0
    ~ < a n {
        : i z ( core_line_end t a n )
        : i nxt ( core_line_next t z n )
        : i hd ( core_line_fn t a z )
        ? != in 0 {
            ? == hd 1 {
                = st ? == in 1 nxt a
                = in 0
            } {}
        } {
            ? & == hd 7 > - z a 5 {
                : i e ( __rc_col t z + a 5 )
                : i f ( __rc_col t z + e 1 )
                : String mk ( string_new )
                ? < e z { ( string_push_window mk t + e 1 - f + e 1 ) } {}
                ? == 1 ( reach_get what ( string_data mk ) 0 ) {
                    ( string_push_window o t st - + e 1 st )
                    ( string_push_str o `-	-` )
                    = st z
                } {}
            } {}
            ? & == hd 2 > - z a 3 {
                : ~ i e + a 3
                ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
                : String nm ( string_new )
                ( string_push_window nm t + a 3 - e + a 3 )
                = in ( reach_get what ( string_data nm ) 0 )
                ? == in 1 {
                    ( string_push_window o t st - a st )
                    ( vec_push [String] cut nm )
                } {
                    ? > in 1 {
                        ( string_push_window o t st - nxt st )
                        ( string_push_str o ? == in 2 `open\n` `open threads\n` )
                    } {}
                }
            } {}
        }
        = a nxt
    }
    ? == in 0 { ( string_push_window o t st - n st ) } {}
    ^ o
}

// Where the column that starts at t[a …) ends in the line that ends at `z`.
@ __rc_col ( Slice u ) t i z i a → i {
    : ~ i e a
    ~ & < e z != ( slice_byte t e ) 9 { = e + e 1 }
    ^ ? < e z e z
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

// What `reach_open` answers: the core IR, and the functions it cut.
: Opened {
    String core
    ( Vec String ) cut
    // beside each of `cut`, the function it calls or hands on that is cut
    // too; empty for one of `left`
    ( Vec String ) via
    // …and how it is above that one: 0 it calls it or hands it on, 1 it only
    // reads a global that it makes at start, 2 it calls a closure that may be it
    ( Vec i ) how
}

// Core IR `core` without the functions `left`, which have no term and no
// stub, and without what is above them (AGORA-1644): every function that
// calls one, makes a closure of one or can dispatch to one, or calls a closure
// that may be one and that changes what it is handed (AGORA-2264). What is above a
// function with no term has none either. `main` stays, with `open` in the
// place of its statements (`open threads` where `main`, a function that is
// cut, or what they call can start a thread): its stub says nothing of what it calls. None
// where there is no `main`.
@ reach_open String core ( Vec String ) left → ?Opened {
    : CoreIR ir ?? ( core_read_strict ( string_data core ) ) { T x → x F _ → { ^ @ ?Opened { F } } }
    : ReachIx ix ( reach_index ir )
    : i nf ( vec_len [CoreFn] . ir fns )
    : i mi ( reach_get . ix fns `main` -1 )
    ? < mi 0 { ^ @ ?Opened { F } } {}
    // who can enter each function: the edges turned round
    : ( Vec ( Vec i ) ) from ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k nf { ( vec_push [( Vec i )] from ( vec_new [i] ) ) = k + k 1 }
    = k 0
    ~ < k nf {
        : ( Vec i ) out ( vec_new [i] )
        ( reach_edges ir ( vec_at [CoreFn] . ir fns k ) ix out )
        : ~ i q 0
        ~ < q ( vec_len [i] out ) {
            ( vec_push [i] ( vec_at [( Vec i )] from ( vec_at [i] out q ) ) k )
            = q + q 1
        }
        = k + k 1
    }
    // (a function that reads a global set at start is above what makes it:
    // with no term for that, the global has no type to be read at)
    ( __rc_readers ir ix from )
    ( __rc_closure_callers ir from )
    : ( Vec b ) gone ( vec_new [b] )
    : ( Vec i ) to ( vec_new [i] )
    : ( Vec i ) work ( vec_new [i] )
    = k 0
    ~ < k nf {
        : b l ( reach_left left ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) )
        ( vec_push [b] gone l )
        ( vec_push [i] to -1 )
        ? l { ( vec_push [i] work k ) } {}
        = k + k 1
    }
    // (`main` stays, but as a stub that says nothing: what calls it has no
    // more of a term than what calls one that is cut)
    ? ! ( vec_at [b] gone mi ) { ( vec_put [b] gone mi T ) ( vec_push [i] work mi ) } {}
    : ~ i h 0
    ~ < h ( vec_len [i] work ) {
        : ( Vec i ) fr ( vec_clone [i] ( vec_at [( Vec i )] from ( vec_at [i] work h ) ) )
        : ~ i q 0
        ~ < q ( vec_len [i] fr ) {
            : i g ( vec_at [i] fr q )
            ? ! ( vec_at [b] gone g ) {
                ( vec_put [b] gone g T )
                ( vec_put [i] to g ( vec_at [i] work h ) )
                ( vec_push [i] work g )
            } {}
            = q + q 1
        }
        = h + h 1
    }
    : ( HashMap String i ) what ( map_new [String i] )
    = k 0
    ~ < k nf {
        ? & ( vec_at [b] gone k ) != k mi { ( reach_put what ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) 1 ) } {}
        = k + k 1
    }
    : b threads ( __rc_threads ir ix gone mi )
    ( reach_put what `main` ? threads 3 2 )
    : ( Vec String ) cut ( vec_new [String] )
    : String o ( __rc_cut core what cut )
    : ( Vec String ) via ( vec_new [String] )
    : ( Vec i ) how ( vec_new [i] )
    = k 0
    ~ < k ( vec_len [String] cut ) {
        : i ck ( reach_get . ix fns ( string_data ( vec_at [String] cut k ) ) 0 )
        : i t ( vec_at [i] to ck )
        // (an edge of its own to it, or none but the global)
        : ( Vec i ) out ( vec_new [i] )
        ? >= t 0 { ( reach_edges ir ( vec_at [CoreFn] . ir fns ck ) ix out ) } {}
        : ~ b calls < t 0
        : ~ i q 0
        ~ & ! calls < q ( vec_len [i] out ) {
            ? == ( vec_at [i] out q ) t { = calls T } {}
            = q + q 1
        }
        : b code & ! calls ( string_starts_with . ( vec_at [CoreFn] . ir fns t ) name `__closure_` )
        ( vec_push [i] how ? calls 0 ? code 2 1 )
        ( vec_push [String] via ? < t 0 ( string_new ) ( string_clone . ( vec_at [CoreFn] . ir fns t ) name ) )
        = k + k 1
    }
    ^ @ ?Opened { T @ Opened { o cut via how } }
}

// Is a number of a summary's word `v` (`0 2`, `1.b`) one of `lo` to `hi` - 1?
@ __rc_names_one s v i lo i hi → b {
    : ( Slice u ) t ( slice_of_str v )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        : ~ i d -1
        ~ & < k n & >= ( slice_byte t k ) 48 <= ( slice_byte t k ) 57 {
            = d + * ? < d 0 0 d 10 - ( slice_byte t k ) 48
            = k + k 1
        }
        ? & >= d lo < d hi { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Is a word of summary `sm` of closure code `fn` one of a change to one of its
// parameters, or of a view or a value left in one, that the callers of its type
// read off its codes? A change to one it takes `inout` the type says itself
// (`.inout .replace`); what it does to a capture, its own value says. The words
// count the parameters from 0; `escapes` has the number of the variable too,
// and the captures are numbered first.
@ __rc_acts CoreFn fn CoreSum sm → b {
    : ~ i np 0
    : ~ i nc 0
    : [s chs [s | `drops` `mutates` `reallocs` `ireallocs` `replaces`]
    ~ v . fn vars {
        ? == . v kind 3 { = nc + nc 1 } {}
        ? == . v kind 0 {
            ? == 0 & . v flags 2 {
                ~ k chs {
                    : i w ( core_sum_key sm k )
                    ? & >= w 0 ( __rc_names_one ( string_data ( vec_at [String] . sm vals w ) ) np + np 1 ) { ^ T } {}
                }
            } {}
            = np + np 1
        } {}
    }
    ? == np 0 { ^ F } {}
    : [s ks [s | `thru` `sink` `keeps` `stores` `escapes`]
    ~ k ks {
        : i w ( core_sum_key sm k )
        ? >= w 0 {
            : s val ( string_data ( vec_at [String] . sm vals w ) )
            ? ( __rc_names_one val 0 np ) { ^ T } {}
            ? & ( string_eq ( string_from k ) ( string_from `escapes` ) ) ( __rc_names_one val nc + nc np ) { ^ T } {}
        } {}
    }
    : i vk ( core_sum_key sm `vkeeps` )
    : i vh ( core_sum_key sm `vholds` )
    ^ | & >= vk 0 > ( string_len ( vec_at [String] . sm vals vk ) ) 1 & >= vh 0 > ( string_len ( vec_at [String] . sm vals vh ) ) 1
}

// The closure type of closure code `fn`, as nurlc writes the type its literal
// is bound at (tolean.nu's __code_ty).
@ __rc_code_ty CoreFn fn → String {
    : String o ( string_from `{ ` )
    ( string_push_str o ( string_data . fn ret ) )
    ( string_push_str o ` (i8*` )
    : ~ i k 0
    ~ < k ( vec_len [i] . fn vids ) {
        : CoreVar v ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec k ) )
        ? == . v kind 0 {
            ( string_push_str o `, ` )
            ( string_push_str o ( string_data . v ty ) )
            ? != 0 & . v flags 2 { ( string_push_str o ` addrspace(0)*` ) } {}
        } {}
        = k + k 1
    }
    ( string_push_str o `)*, i8* }` )
    ^ o
}

// (AGORA-2264) Onto `from`, beside each closure code that changes what it is
// handed, or leaves something in it (`__rc_acts`), every function that calls a
// closure of its type. What such a type's codes do is read off their records: of
// one that is left out nothing would be, and the call would pass for a read.
@ __rc_closure_callers CoreIR ir ( Vec ( Vec i ) ) from → v {
    // the codes of each such type
    : ( HashMap String i ) of ( map_new [String i] )
    : ( Vec ( Vec i ) ) codes ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        ? ( string_starts_with . fn name `__closure_` ) {
            // (one without a record: nothing is known of it)
            : i si ( core_sum_index ir ( string_data . fn name ) )
            : b acts ? < si 0 T ( __rc_acts fn ( vec_at [CoreSum] . ir sums si ) )
            ? acts {
                : String ty ( __rc_code_ty fn )
                : ~ i at ( reach_get of ( string_data ty ) -1 )
                ? < at 0 {
                    = at ( vec_len [( Vec i )] codes )
                    ( vec_push [( Vec i )] codes ( vec_new [i] ) )
                    ( reach_put of ( string_data ty ) at )
                } {}
                ( vec_push [i] ( vec_at [( Vec i )] codes at ) k )
            } {}
        } {}
        = k + k 1
    }
    ? == 0 ( vec_len [( Vec i )] codes ) { ^ } {}
    = k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        : i nw ( vec_len [String] . fn words )
        : ~ i w 0
        ~ < + w 2 nw {
            ? ( string_eq ( vec_at [String] . fn words w ) ( string_from `callind` ) ) {
                : i at ( reach_get of ( string_data ( __rc_ty_at fn ( string_data ( vec_at [String] . fn words + w 2 ) ) ) ) -1 )
                ? >= at 0 {
                    : ( Vec i ) cs ( vec_at [( Vec i )] codes at )
                    : ~ i q 0
                    ~ < q ( vec_len [i] cs ) {
                        ( vec_push [i] ( vec_at [( Vec i )] from ( vec_at [i] cs q ) ) k )
                        = q + q 1
                    }
                } {}
            } {}
            = w + w 1
        }
        = k + k 1
    }
}

// The closure type of the variable that word `w` (`v<k>`) of `fn` names, without
// the key of its interface; empty where it names none.
@ __rc_ty_at CoreFn fn s w → String {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? | < n 2 != ( slice_byte t 0 ) 118 { ^ ( string_new ) } {}
    : ~ i id 0
    : ~ i j 1
    ~ < j n {
        : i c ( slice_byte t j )
        ? | < c 48 > c 57 { ^ ( string_new ) } {}
        = id + * id 10 - c 48
        = j + j 1
    }
    : i at ( core_var_pos fn id )
    ? < at 0 { ^ ( string_new ) } {}
    : String ty ( string_clone . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec at ) ) ty )
    : i from ? ( string_starts_with ty `send:take:` ) 10 ? | | ( string_starts_with ty `send:` ) ( string_starts_with ty `take:` ) ( string_starts_with ty `lent:` ) 5 0
    ^ ( string_substr ty from - ( string_len ty ) from )
}

// Onto `from`, beside what makes each global set at start, every function that
// reads it (`g:<name>`, or a place under it).
@ __rc_readers CoreIR ir ReachIx ix ( Vec ( Vec i ) ) from → v {
    : ( HashMap String i ) made ( map_new [String i] )
    : ~ i k 0
    ~ < k ( vec_len [CoreInit] . ir inits ) {
        : CoreInit gi ( vec_at [CoreInit] . ir inits k )
        : i mk ( reach_get . ix fns ( string_data . gi func ) -1 )
        ? >= mk 0 { ( reach_put made ( string_data . gi global ) mk ) } {}
        = k + k 1
    }
    ? == 0 ( map_len [String i] made ) { ^ } {}
    = k 0
    ~ < k ( vec_len [CoreFn] . ir fns ) {
        : CoreFn fn ( vec_at [CoreFn] . ir fns k )
        : i nw ( vec_len [String] . fn words )
        : ~ i w 0
        ~ < w nw {
            : String wd ( string_clone ( vec_at [String] . fn words w ) )
            ? ( string_starts_with wd `g:` ) {
                : ( Slice u ) t ( string_bytes wd )
                : i n ( slice_len [u] t )
                : ~ i e 2
                ~ & < e n != ( slice_byte t e ) 47 { = e + e 1 }
                : String g ( string_new )
                ( string_push_window g t 2 - e 2 )
                : i mk ( reach_get made ( string_data g ) -1 )
                ? >= mk 0 { ( vec_push [i] ( vec_at [( Vec i )] from mk ) k ) } {}
            } {}
            = w + w 1
        }
        = k + k 1
    }
}

// Can `main` (index `mi`), a function of `gone`, or what one of them enters
// start a thread?
@ __rc_threads CoreIR ir ReachIx ix ( Vec b ) gone i mi → b {
    : ( Vec b ) seen ( vec_clone [b] gone )
    ( vec_put [b] seen mi T )
    : ( Vec i ) work ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [b] seen ) {
        ? ( vec_at [b] seen k ) { ( vec_push [i] work k ) } {}
        = k + k 1
    }
    : ~ i h 0
    ~ < h ( vec_len [i] work ) {
        : CoreFn fn ( vec_at [CoreFn] . ir fns ( vec_at [i] work h ) )
        ? ( __rc_spawns fn ) { ^ T } {}
        : ( Vec i ) out ( vec_new [i] )
        ( reach_edges ir fn ix out )
        = k 0
        ~ < k ( vec_len [i] out ) {
            : i g ( vec_at [i] out k )
            ? ! ( vec_at [b] seen g ) { ( vec_put [b] seen g T ) ( vec_push [i] work g ) } {}
            = k + k 1
        }
        = h + h 1
    }
    ^ F
}

// Does `fn` start a thread, or stand for one that does (`open threads`)?
@ __rc_spawns CoreFn fn → b {
    : i nw ( vec_len [String] . fn words )
    : ~ i k 0
    ~ < k nw {
        : s w ( string_data ( vec_at [String] . fn words k ) )
        ? != 0 ( nurl_str_eq w `thread_spawn_owned` ) { ^ T } {}
        ? & & == k 0 > nw 1 != 0 ( nurl_str_eq w `open` ) { ^ != 0 ( nurl_str_eq ( string_data ( vec_at [String] . fn words 1 ) ) `threads` ) } {}
        = k + k 1
    }
    ^ F
}
