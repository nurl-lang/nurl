// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// panics.nu — F.defined, step 1 (AGORA-1023): the list of the places a
// program can stop with an error, with no reasoning about values.
//
// Read off the value-carrying core IR (`nurlc --emit-core=values`). A
// place is listed when a function `main` reaches can run it:
//
//   - a division or a remainder (by zero; signed: the least value by -1),
//     a shift (by the width or more), a conversion of a float to an integer
//     (out of range): the checks codegen writes inline (`fn` flag bit 3);
//   - a closure capture's taken check (flag bit 3 in a closure body), and
//     any other check that flag reports and no statement shows;
//   - a call into the runtime or a foreign function that can start a panic
//     (`nurl_panic`, `nurl_panic_index`, …), by nurlc's own answer
//     (`nurlc --may-panic=<names>`, given as the answers file); a callee it
//     gave no answer for is listed, as one that may;
//   - a construct the IR does not show (`opaque`).
//
// What `main` reaches: its calls, the bodies of the closures a reached
// function makes (made is taken as run), the impls of a `dyn` call, the
// functions `init` runs before main, and the program's own hooks the
// compiler calls at no statement (`<T>_drop`, `_clone`, `_share`,
// `_trace`, `_sendck` outside the standard library). Each of these over-
// approximates: the list may hold a place no run reaches, never miss one a
// run does. A place whose operand is a constant that cannot fail (a divisor
// that is neither 0 nor -1, a shift amount below the width) is not listed.
//
// A `recover` frame is not followed: a panic it catches is still listed.
// Running out of memory or stack is outside the claim, and said so.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `coreir.nu`

: PanicPoint {
    i fn
    String file
    i line
    String kind
}

@ __pp_hash String x → i { ^ ( hash_string ( string_data x ) ) }

@ __pp_eq String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

@ __pp_put ( HashMap String i ) m s key i v → v {
    : ?i _o ( map_set [String i] m ( string_from key ) v \ String x → i { ^ ( __pp_hash x ) } \ String p String q → b { ^ ( __pp_eq p q ) } )
}

// m[key], or `dflt`.
@ __pp_get ( HashMap String i ) m s key i dflt → i {
    ^ ?? ( map_get [String i] m ( string_from key ) \ String x → i { ^ ( __pp_hash x ) } \ String p String q → b { ^ ( __pp_eq p q ) } ) { T x → x F → dflt }
}

@ __pp_is s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

@ __pp_nst CoreFn fn → i { ^ - ( vec_len [i] . fn wstart ) 1 }

// The integer `w` spells from byte `a`, if it is one.
@ __pp_num s w i a → ?i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    : ~ i k a
    : ~ b neg F
    ? & < k n == ( slice_byte t k ) 45 { = neg T = k + k 1 } {}
    ? >= k n { ^ @ ?i { F } } {}
    : ~ i v 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ @ ?i { F } } {}
        = v - * v 10 - c 48
        = k + k 1
    }
    ^ @ ?i { T ? neg v - 0 v }
}

// The id of the variable operand `w` names (`v12`, `v12/val`), or -1.
@ __pp_opid s w → i {
    ? | < ( nurl_str_len w ) 2 != ( nurl_str_get w 0 ) 118 { ^ -1 } {}
    : i cut ( nurl_str_find w `/` )
    ? >= cut 0 { ^ -1 } {}
    ^ ?? ( __pp_num w 1 ) { T x → x F → -1 }
}

// The type of variable `id` of `fn`, "" if it has none.
@ __pp_vty CoreFn fn i id → s {
    : i r ( core_var fn id )
    ? < r 0 { ^ `` } {}
    ^ ( string_data . ( vec_at [CoreVar] . fn vars r ) ty )
}

// Constant `x` as type `ty` holds it: its low bits, signed for an `i<w>`.
@ __pp_as s ty i x → i {
    : i w ( __pp_width ty )
    ? | == w 0 >= w 64 { ^ x } {}
    : i m - << 1 w 1
    : i y & x m
    ? & ( __pp_is_signed ty ) >= y << 1 - w 1 { ^ - y << 1 w } {}
    ^ y
}

@ __pp_is_signed s ty → b { ^ & > ( nurl_str_len ty ) 0 == ( nurl_str_get ty 0 ) 105 }

// The type of the place operand `w` names: a variable's (`v3`), or a
// field's through its struct (`v3/a/b`); "" when not found (a path
// through a pointer, `*`, a variable of no type).
@ __pp_placety CoreIR ir CoreFn fn s w → String {
    ? | < ( nurl_str_len w ) 2 != ( nurl_str_get w 0 ) 118 { ^ ( string_new ) } {}
    : i cut ( nurl_str_find w `/` )
    : s base ? < cut 0 w ( nurl_str_slice w 0 cut )
    : i id ?? ( __pp_num base 1 ) { T x → x F → -1 }
    ? < id 0 { ^ ( string_new ) } {}
    : ~ String ty ( string_from ( __pp_vty fn id ) )
    ? < cut 0 { ^ ty } {}
    : String path ( string_from ( nurl_str_slice w + cut 1 - ( nurl_str_len w ) + cut 1 ) )
    : ( Slice u ) pt ( slice_of_str ( string_data path ) )
    : i n ( slice_len [u] pt )
    : ~ i a 0
    ~ <= a n {
        : ~ i z a
        ~ & < z n != ( slice_byte pt z ) 47 { = z + z 1 }
        : String fld ( string_new )
        ( string_push_window fld pt a - z a )
        : i r ( core_ty_index ir ( string_data ty ) )
        ? < r 0 { ^ ( string_new ) } {}
        : CoreTy ct ( vec_at [CoreTy] . ir tys r )
        : ~ i fx -1
        : ~ i q 0
        ~ < q ( vec_len [String] . ct fnames ) {
            ? ( string_eq ( vec_at [String] . ct fnames q ) fld ) { = fx q } {}
            = q + q 1
        }
        ? | < fx 0 >= fx ( vec_len [String] . ct ftys ) { ^ ( string_new ) } {}
        = ty ( string_clone ( vec_at [String] . ct ftys fx ) )
        = a + z 1
    }
    ^ ty
}

@ __pp_width s ty → i {
    ? | ( __pp_is ty `i64` ) ( __pp_is ty `u64` ) { ^ 64 } {}
    ? | ( __pp_is ty `i32` ) ( __pp_is ty `u32` ) { ^ 32 } {}
    ? | ( __pp_is ty `i16` ) ( __pp_is ty `u16` ) { ^ 16 } {}
    ? | ( __pp_is ty `i8` ) ( __pp_is ty `u8` ) { ^ 8 } {}
    ^ 0
}

// (a float's type as the IR spells it: `f32`/`f64`, or LLVM's `float`,
// `double`)
@ __pp_isfloat s ty → b { ^ | & > ( nurl_str_len ty ) 1 == ( nurl_str_get ty 0 ) 102 ( __pp_is ty `double` ) }

// Is `ty` a float, or a struct whose first field is one (at any depth): a
// cast of it to an integer converts that field, checked inline?
@ __pp_firstfloat CoreIR ir s ty → b {
    : ~ String t ( string_from ty )
    : ~ i d 0
    ~ < d 16 {
        ? ( __pp_isfloat ( string_data t ) ) { ^ T } {}
        ? | == 0 ( string_len t ) != ( string_get t 0 ) 37 { ^ F } {}
        : i r ( core_ty_index ir ( string_data t ) )
        ? < r 0 { ^ F } {}
        : CoreTy ct ( vec_at [CoreTy] . ir tys r )
        ? == 0 ( vec_len [String] . ct ftys ) { ^ F } {}
        = t ( string_clone ( vec_at [String] . ct ftys 0 ) )
        = d + d 1
    }
    ^ F
}

// The variables of `fn` bound to a constant (`let <v> scalar 0 :: const
// <type> <value>`) and their values: ids in `ids`, values in `vals`.
@ __pp_consts CoreFn fn ( Vec i ) ids ( Vec i ) vals → v {
    : i ns ( __pp_nst fn )
    : ~ i k 0
    ~ < k ns {
        ? & & ( __pp_is ( core_word fn k 0 ) `let` ) ( __pp_is ( core_word fn k 2 ) `scalar` ) ( __pp_is ( core_vword fn k 0 ) `const` ) {
            : i id ?? ( __pp_num ( core_word fn k 1 ) 0 ) { T x → x F → -1 }
            ?? ( __pp_num ( core_vword fn k 2 ) 0 ) {
                T x → {
                    ? >= id 0 {
                        ( vec_push [i] ids id )
                        ( vec_push [i] vals x )
                    } {}
                }
                F → {}
            }
        } {
            // a conversion of one (`# u64 56`): a value from 0 to 2^31 - 1
            // is the same number in every integer type
            ? & & ( __pp_is ( core_word fn k 0 ) `let` ) ( __pp_is ( core_word fn k 2 ) `scalar` ) ( __pp_is ( core_vword fn k 0 ) `conv` ) {
                : i id ?? ( __pp_num ( core_word fn k 1 ) 0 ) { T x → x F → -1 }
                ?? ( __pp_constof ids vals ( core_word fn k 4 ) ) {
                    T x → {
                        // (only a value the target type holds unchanged: one
                        // below 2^(w-1) for a target of width w, and below 2^31)
                        : i tw ( __pp_width ( core_vword fn k 1 ) )
                        // (a target that is no integer - an `f64`, width 0 -
                        // takes none: no shift by a negative amount)
                        : ~ i lim 0
                        ? > tw 0 { = lim ? >= tw 32 2147483648 << 1 - tw 1 } {}
                        ? & & & & >= id 0 > tw 0 >= x 0 < x lim ( __pp_is ( core_word fn k 3 ) `1` ) {
                            ( vec_push [i] ids id )
                            ( vec_push [i] vals x )
                        } {}
                    }
                    F → {}
                }
            } {}
        }
        = k + k 1
    }
}

// The constant operand `w` holds, if it is a variable bound to one once.
// (A variable bound twice, by two `let`s, is not taken as either.)
@ __pp_constof ( Vec i ) ids ( Vec i ) vals s w → ?i {
    : i id ( __pp_opid w )
    ? < id 0 { ^ @ ?i { F } } {}
    : ~ i hits 0
    : ~ i v 0
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        ? == ( vec_at [i] ids k ) id { = hits + hits 1 = v ( vec_at [i] vals k ) } {}
        = k + k 1
    }
    ? != hits 1 { ^ @ ?i { F } } {}
    ^ @ ?i { T v }
}

// The position of `word` among statement k's words, or -1.
@ __pp_find_word CoreFn fn i k s word → i {
    : i n ( core_nwords fn k )
    : ~ i j 0
    ~ < j n {
        ? ( __pp_is ( core_word fn k j ) word ) { ^ j } {}
        = j + j 1
    }
    ^ -1
}

@ __pp_point ( Vec PanicPoint ) pts i f CoreFn fn i line s kind → v {
    ( vec_push [PanicPoint] pts @ PanicPoint { f ( string_clone . fn file ) line ( string_from kind ) } )
}

// The kind a runtime entry's panic is, by its name.
@ __pp_rt_kind s nm → String {
    ? ( __pp_is nm `nurl_panic` ) { ^ ( string_from `an explicit panic (nurl_panic)` ) } {}
    ? ( __pp_is nm `nurl_panic_index` ) { ^ ( string_from `an index past the end (nurl_panic_index)` ) } {}
    ? ( __pp_is nm `nurl_panic_index_u` ) { ^ ( string_from `an index past the end (nurl_panic_index_u)` ) } {}
    : String w ( string_from `a call to ` )
    ( string_push_str w nm )
    ( string_push_str w `, which can start a panic` )
    ^ w
}

// Function f's own places (into `pts`) and the functions it reaches (into
// `out`, as indexes of ir.fns). `fidx`: the functions by name; `virt`: a
// dyn method's index in ir.virts; `ans`: nurlc's answers (1 can panic, 0
// cannot; a name with none is taken as one that can).
@ __pp_scan CoreIR ir i f ( HashMap String i ) fidx ( HashMap String i ) virt ( HashMap String i ) ans ( Vec PanicPoint ) pts ( Vec i ) out → v {
    : CoreFn fn ( vec_at [CoreFn] . ir fns f )
    : ( Vec i ) cids ( vec_new [i] )
    : ( Vec i ) cvals ( vec_new [i] )
    ( __pp_consts fn cids cvals )
    : i ns ( __pp_nst fn )
    : ~ i line . fn line
    : ~ i inl 0
    : ~ b unk F
    : ~ i k 0
    ~ < k ns {
        : s w0 ( core_word fn k 0 )
        ? ( __pp_is w0 `line` ) {
            = line ?? ( __pp_num ( core_word fn k 1 ) 0 ) { T x → x F → line }
        } {
            : i jc ( __pp_find_word fn k `call` )
            ? >= jc 0 {
                : s callee ( core_word fn k + jc 1 )
                : i g ( __pp_get fidx callee -1 )
                ? >= g 0 { ( vec_push [i] out g ) } {
                    : i vi ( __pp_get virt callee -1 )
                    ? >= vi 0 {
                        : CoreVirt cv ( vec_at [CoreVirt] . ir virts vi )
                        : ~ i q 0
                        ~ < q ( vec_len [String] . cv impls ) {
                            : i h ( __pp_get fidx ( string_data ( vec_at [String] . cv impls q ) ) -1 )
                            ? >= h 0 { ( vec_push [i] out h ) } {
                                ( __pp_point pts f fn line `a dyn method's impl the IR does not hold` )
                            }
                            = q + q 1
                        }
                    } {
                        // (the three that are a panic by their name need no answer)
                        : i a ? | | ( __pp_is callee `nurl_panic` ) ( __pp_is callee `nurl_panic_index` ) ( __pp_is callee `nurl_panic_index_u` ) 1 ( __pp_get ans callee -1 )
                        ? != a 0 {
                            : String kd ( __pp_rt_kind callee )
                            ? < a 0 { ( string_push_str kd ` (nurlc gave no answer for it)` ) } {}
                            ( __pp_point pts f fn line ( string_data kd ) )
                        } {}
                    }
                }
            } {}
            : i jl ( __pp_find_word fn k `closure` )
            ? >= jl 0 {
                : i g ( __pp_get fidx ( core_word fn k + jl 1 ) -1 )
                ? >= g 0 { ( vec_push [i] out g ) } {
                    ( __pp_point pts f fn line `a closure whose body the IR does not hold` )
                }
            } {}
            ? >= ( __pp_find_word fn k `opaque` ) 0 {
                ( __pp_point pts f fn line `a construct the IR does not show (opaque)` )
            } {}
            // a cast of a struct to an integer (`let d use s`, `assign d use
            // s`, of another type): its first field converted, checked
            // inline when that is a float
            ? & | ( __pp_is w0 `let` ) ( __pp_is w0 `assign` ) & >= ( core_nwords fn k ) 4 ( __pp_is ( core_word fn k 2 ) `use` ) {
                // (the destination's type through its field path too: `assign
                // v3/n use v5` stores into a field)
                : String dtyv ? ( __pp_is w0 `let` ) ( string_from ( __pp_vty fn ?? ( __pp_num ( core_word fn k 1 ) 0 ) { T x → x F → -1 } ) ) ( __pp_placety ir fn ( core_word fn k 1 ) )
                : s dty ( string_data dtyv )
                : String styv ( __pp_placety ir fn ( core_word fn k 3 ) )
                : s sty ( string_data styv )
                : b sfl & > ( nurl_str_len sty ) 0 & == ( nurl_str_get sty 0 ) 37 ( __pp_firstfloat ir sty )
                // (a source or destination whose type is not found - a place
                // read through a pointer - may be such a cast: the function's
                // inline check is then listed whatever else is)
                ? | & > ( __pp_width dty ) 0 == 0 ( nurl_str_len sty ) & == 0 ( nurl_str_len dty ) | sfl == 0 ( nurl_str_len sty ) { = unk T } {}
                ? & > ( __pp_width dty ) 0 sfl {
                    = inl + inl 1
                    ( __pp_point pts f fn line `a conversion of a float to an integer, out of range` )
                } {}
            } {}
            : i js ( __pp_find_word fn k `scalar` )
            ? >= js 0 {
                : s op ( core_vword fn k 0 )
                : s a1 ( core_word fn k + js 2 )
                : s a2 ( core_word fn k + js 3 )
                : s t1 ( __pp_vty fn ( __pp_opid a1 ) )
                ? | ( __pp_is op `div` ) ( __pp_is op `rem` ) {
                    // (the divisor as the statement's type holds it: a
                    // constant 255 divides an `i8` as -1)
                    : s dty ( core_vword fn k 1 )
                    : b safe ?? ( __pp_constof cids cvals a2 ) { T x → { : i y ( __pp_as dty x ) & != y 0 != y -1 } F → F }
                    ? ! safe {
                        = inl + inl 1
                        : String kd ( string_from ? ( __pp_is op `div` ) `a division by zero` `a remainder by zero` )
                        : s rty ( core_vword fn k 1 )
                        ? & > ( nurl_str_len rty ) 0 == ( nurl_str_get rty 0 ) 105 {
                            ( string_push_str kd `, or of the least value by -1` )
                        } {}
                        ( __pp_point pts f fn line ( string_data kd ) )
                    } {}
                } {}
                ? | ( __pp_is op `shl` ) ( __pp_is op `shr` ) {
                    // (the statement's own type: an operand read through a
                    // pointer, `v1/*`, has no variable to ask)
                    : i wd ( __pp_width ( core_vword fn k 1 ) )
                    : b safe ?? ( __pp_constof cids cvals a2 ) { T x → & > wd 0 & >= x 0 < x wd F → F }
                    ? ! safe { = inl + inl 1 ( __pp_point pts f fn line `a shift by the width or more` ) } {}
                } {}
                // (a source whose type is not known, read through a
                // pointer, is taken as one that may be a float)
                ? & ( __pp_is op `conv` ) & | ( __pp_isfloat t1 ) == 0 ( nurl_str_len t1 ) ! ( __pp_isfloat ( core_vword fn k 1 ) ) {
                    = inl + inl 1
                    ( __pp_point pts f fn line `a conversion of a float to an integer, out of range` )
                } {}
            } {}
        }
        = k + k 1
    }
    // flag bit 3: a check codegen writes inline. One a statement above
    // shows is listed already; a closure capture's taken check, or one no
    // statement shows, is listed at the function.
    ? != 0 & . fn flags 8 {
        : ~ b cap F
        : ~ i q 0
        ~ < q ( vec_len [CoreVar] . fn vars ) {
            ? == . ( vec_at [CoreVar] . fn vars q ) kind 3 { = cap T } {}
            = q + q 1
        }
        ? cap { ( __pp_point pts f fn . fn line `a closure capture's taken check` ) } {
            ? | == inl 0 unk { ( __pp_point pts f fn . fn line `a check codegen writes inline that no statement shows` ) } {}
        }
    } {}
    // flag bit 4: a slice index checked inline, a read or a store past the
    // end. No statement row shows it, so it is listed at the function
    // whenever the function has one, beside whatever else is listed.
    ? != 0 & . fn flags 16 {
        ( __pp_point pts f fn . fn line `an index past the end of a slice (a checked read or store)` )
    } {}
}

@ __pp_is_hook CoreFn fn → b {
    ? != 0 ( nurl_str_starts ( string_data . fn file ) `stdlib/` ) { ^ F } {}
    : String n . fn name
    ^ | | | | ( string_ends_with n `_drop` ) ( string_ends_with n `_clone` ) ( string_ends_with n `_share` ) ( string_ends_with n `_trace` ) ( string_ends_with n `_sendck` )
}

// The callee names outside the IR that main reaches, comma-separated: what
// to ask `nurlc --may-panic=` (`nurl-cert panics --foreign`). An empty
// answer table makes every one of them a listed place, so this is the
// set the answers must cover.
@ panics_foreign CoreIR ir → String {
    : ( HashMap String i ) none ( map_new [String i] )
    : String acc ( string_new )
    : ( Vec i ) reach ( vec_new [i] )
    : ( Vec i ) par ( vec_new [i] )
    : ( Vec PanicPoint ) pts ( vec_new [PanicPoint] )
    ( __pp_walk ir none reach par pts )
    : ( HashMap String i ) seen ( map_new [String i] )
    : ~ i q 0
    ~ < q ( vec_len [PanicPoint] pts ) {
        : String kd . ( vec_at [PanicPoint] pts q ) kind
        ? ( string_starts_with kd `a call to ` ) {
            : s ks ( string_data kd )
            : i e ( nurl_str_find ks `, ` )
            ? > e 10 {
                : s nm ( nurl_str_slice ks 10 - e 10 )
                ? < ( __pp_get seen nm -1 ) 0 {
                    ( __pp_put seen nm 1 )
                    ? > ( string_len acc ) 0 { ( string_push_str acc `,` ) } {}
                    ( string_push_str acc nm )
                } {}
            } {}
        } {}
        = q + q 1
    }
    ^ acc
}

// The walk from the entries: `reach` gets the reached functions in the
// order they are reached, `par` (one per function of the IR) each one's
// parent (-1 for an entry, -2 for one not reached), `pts` every reached
// function's places.
@ __pp_walk CoreIR ir ( HashMap String i ) ans ( Vec i ) reach ( Vec i ) par ( Vec PanicPoint ) pts → v {
    : i nf ( vec_len [CoreFn] . ir fns )
    : ( HashMap String i ) fidx ( map_new [String i] )
    : ~ i k 0
    ~ < k nf {
        ( __pp_put fidx ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) k )
        ( vec_push [i] par -2 )
        = k + k 1
    }
    : ( HashMap String i ) virt ( map_new [String i] )
    = k 0
    ~ < k ( vec_len [CoreVirt] . ir virts ) {
        ( __pp_put virt ( string_data . ( vec_at [CoreVirt] . ir virts k ) callee ) k )
        = k + k 1
    }
    // the entries: main, what init runs before it, the program's own hooks
    : i mi ( __pp_get fidx `main` -1 )
    ? >= mi 0 { ( vec_put [i] par mi -1 ) ( vec_push [i] reach mi ) } {}
    = k 0
    ~ < k ( vec_len [CoreInit] . ir inits ) {
        : i g ( __pp_get fidx ( string_data . ( vec_at [CoreInit] . ir inits k ) func ) -1 )
        ? & >= g 0 == ( vec_at [i] par g ) -2 { ( vec_put [i] par g -1 ) ( vec_push [i] reach g ) } {}
        // (an initializer the IR holds no body of - a foreign one - is a
        // call startup makes: listed at main as any runtime call is, so
        // its answer is asked for, never dropped)
        ? & < g 0 >= mi 0 {
            : s nm ( string_data . ( vec_at [CoreInit] . ir inits k ) func )
            : i a ( __pp_get ans nm -1 )
            ? != a 0 {
                : CoreFn mf ( vec_at [CoreFn] . ir fns mi )
                : String kd ( __pp_rt_kind nm )
                ? < a 0 { ( string_push_str kd ` (nurlc gave no answer for it)` ) } {}
                ( __pp_point pts mi mf . mf line ( string_data kd ) )
            } {}
        } {}
        = k + k 1
    }
    = k 0
    ~ < k nf {
        ? & == ( vec_at [i] par k ) -2 ( __pp_is_hook ( vec_at [CoreFn] . ir fns k ) ) { ( vec_put [i] par k -1 ) ( vec_push [i] reach k ) } {}
        = k + k 1
    }
    // breadth first: a function's parent is on a shortest chain to it
    : ~ i h 0
    ~ < h ( vec_len [i] reach ) {
        : i f ( vec_at [i] reach h )
        : ( Vec i ) out ( vec_new [i] )
        ( __pp_scan ir f fidx virt ans pts out )
        : ~ i q 0
        ~ < q ( vec_len [i] out ) {
            : i g ( vec_at [i] out q )
            ? == ( vec_at [i] par g ) -2 { ( vec_put [i] par g f ) ( vec_push [i] reach g ) } {}
            = q + q 1
        }
        = h + h 1
    }
}

// The chain of calls from an entry to function f: `main → a → f`.
@ __pp_chain CoreIR ir ( Vec i ) par i f → String {
    : ( Vec i ) up ( vec_new [i] )
    : ~ i g f
    ~ >= g 0 {
        ( vec_push [i] up g )
        = g ( vec_at [i] par g )
    }
    : String w ( string_new )
    : ~ i q - ( vec_len [i] up ) 1
    ~ >= q 0 {
        ( string_push_str w ( string_data . ( vec_at [CoreFn] . ir fns ( vec_at [i] up q ) ) name ) )
        ? > q 0 { ( string_push_str w ` → ` ) } {}
        = q - q 1
    }
    ^ w
}

// The list and the claim, as text; `n` gets the number of places.
@ panics_report CoreIR ir ( HashMap String i ) ans inout i n → String {
    : ( Vec i ) reach ( vec_new [i] )
    : ( Vec i ) par ( vec_new [i] )
    : ( Vec PanicPoint ) pts ( vec_new [PanicPoint] )
    ( __pp_walk ir ans reach par pts )
    : String o ( string_new )
    : i np ( vec_len [PanicPoint] pts )
    : ~ i q 0
    ~ < q np {
        : PanicPoint p ( vec_at [PanicPoint] pts q )
        ( string_push_str o `panic point: ` )
        ( string_push_str o ( string_data . p file ) )
        ( string_push_str o `:` )
        ( string_push_int o . p line )
        ( string_push_str o `: ` )
        ( string_push_str o ( string_data . p kind ) )
        ( string_push_str o `, in ` )
        : String ch ( __pp_chain ir par . p fn )
        ( string_push_str o ( string_data ch ) )
        ( string_push_str o `\n` )
        = q + q 1
    }
    ( string_push_str o `functions reached from main: ` )
    ( string_push_int o ( vec_len [i] reach ) )
    ( string_push_str o `\n` )
    ? == np 0 {
        ( string_push_str o `F.defined: It never stops with an error (no panic point is reachable from main), except when the machine runs out of memory or stack.\n` )
    } {
        ( string_push_str o `F.defined: It can stop with an error only at the ` )
        ( string_push_int o np )
        ( string_push_str o ` panic points above (listed with no reasoning about values: a point may be one no input reaches), or when the machine runs out of memory or stack.\n` )
    }
    = n np
    ^ o
}

// nurlc's `--may-panic=` answers (`name T`, `name F`, `name ?`) as a table:
// 1 can panic, 0 cannot; `?` (it depends on a thunk) is taken as can.
@ panics_answers s text → ( HashMap String i ) {
    : ( HashMap String i ) m ( map_new [String i] )
    : ( Vec String ) f ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str text )
    ( core_split_words t 0 ( slice_len [u] t ) f )
    : ~ i k 0
    ~ < + k 1 ( vec_len [String] f ) {
        : s nm ( string_data ( vec_at [String] f k ) )
        : s v ( string_data ( vec_at [String] f + k 1 ) )
        ( __pp_put m nm ? ( __pp_is v `F` ) 0 1 )
        = k + k 2
    }
    ^ m
}
