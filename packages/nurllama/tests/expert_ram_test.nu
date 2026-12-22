// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// packages/nurllama/tests/expert_ram_test.nu — the tables of the expert
// cache's two levels (src/experts.nu: the slots, and XcRam under them)
// under random traffic.
//
// A model of the device and of RAM runs beside the tables: what each slot's
// and each place's bytes are the expert of. Steps ask for random experts,
// skewed as routing is; decode steps take the step queues' victims and swap
// places, prefill layers take xc_victims and write back what is not clean,
// as model.nu does. After every operation: an expert the tables say is in a
// slot or a place is the one whose bytes are there; no slot in use by the
// pass is given away; no two slots, and no two places, hold one expert; no
// place is both free and full; and with places for every expert the device
// does not hold, none is ever read from the file twice.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/random.nu`
$ `../src/experts.nu`

: i NEXP 32
: i NLAY 6

: Sim {
    ( Vec i ) slot  // per slot: the expert whose bytes it holds
    ( Vec i ) place  // per place: the same
    ( Vec i ) seen  // per expert: how often the file was read for it
    i bad
    i saves  // the copies to RAM begun
}

@ __rnd inout i st i n → i {
    = st % + * st 1103515245 12345 2147483648
    ^ % / st 65536 n
}

@ __fail inout Sim w s what → v {
    ? == . w bad 0 { ( nurl_eprintln what ) } {}
    = . w bad + . w bad 1
}

// What the tables claim, against the bytes.
@ __check LmExp c inout Sim w → v {
    : i nk * NEXP NLAY
    : ( Vec i ) ns ( vec_zeroed [i] nk )
    : ( Vec i ) np ( vec_zeroed [i] nk )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? >= k 0 {
            ? != ( vec_at [i] . w slot s ) k { ( __fail w `a slot holds another expert's bytes` ) } {}
            ? != ( vec_at [i] . c at k ) s { ( __fail w `at and key disagree` ) } {}
            : b _n ( vec_set [i] ns k + ( vec_at [i] ns k ) 1 )
        } {}
        = s + s 1
    }
    : ~ i p 0
    ~ < p ( vec_len [i] . . c ram key ) {
        : i k ( vec_at [i] . . c ram key p )
        ? >= k 0 {
            ? != ( vec_at [i] . w place p ) k { ( __fail w `a place holds another expert's bytes` ) } {}
            ? != ( vec_at [i] . . c ram at k ) p { ( __fail w `ram at and key disagree` ) } {}
            : b _n ( vec_set [i] np k + ( vec_at [i] np k ) 1 )
        } {}
        = p + p 1
    }
    // (counted when they begin, waited for or not)
    ? != . . c ram outs . w saves { ( __fail w `the copies to RAM are miscounted` ) } {}
    : ~ i j 0
    ~ < j ( vec_len [i] . . c ram free ) {
        ? >= ( vec_at [i] . . c ram key ( vec_at [i] . . c ram free j ) ) 0 { ( __fail w `a free place is not empty` ) } {}
        = j + j 1
    }
    : ~ i k 0
    ~ < k nk {
        : i ds ( vec_at [i] . c at k )
        ? & >= ds 0 != ( vec_at [i] . c key ds ) k { ( __fail w `the device's table names a slot of another expert` ) } {}
        ? & == ( vec_at [i] np k ) 0 >= ( vec_at [i] . . c ram at k ) 0 { ( __fail w `RAM's table names a place of another expert` ) } {}
        ? | > ( vec_at [i] ns k ) 1 > ( vec_at [i] np k ) 1 { ( __fail w `an expert is held twice on a level` ) } {}
        = k + k 1
    }
}

// An expert's bytes into slot s: from its place, or the file.
@ __load LmExp c inout Sim w i key i s → v {
    : i p ( xc_ram_at c key )
    ? >= p 0 {
        : b _a ( vec_set [i] . w slot s ( vec_at [i] . w place p ) )
    } {
        : b _b ( vec_set [i] . w slot s key )
        : b _c ( vec_set [i] . w seen key + ( vec_at [i] . w seen key ) 1 )
    }
}

// A copy of slot s's bytes to place p, over at once.
@ __save inout LmExp c inout Sim w i s i p → v {
    ? >= ( vec_at [i] . . c ram key p ) 0 { ( __fail w `a copy goes over another` ) } {}
    ( xc_ram_leaving c ( vec_at [i] . c key s ) p )
    = . w saves + . w saves 1
    : b _a ( vec_set [i] . w place p ( vec_at [i] . w slot s ) )
}

// A layer's picks: skewed (a quarter of the experts take most).
@ __picks inout i st i n → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ < ( vec_len [i] out ) n {
        : i e ? < ( __rnd st 10 ) 7 ( __rnd st / NEXP 4 ) ( __rnd st NEXP )
        : ~ b dup F
        : ~ i j 0
        ~ < j ( vec_len [i] out ) { ? == ( vec_at [i] out j ) e { = dup T } {} = j + j 1 }
        ? dup {} { ( vec_push [i] out e ) }
    }
    ^ out
}

@ __any LmExp c → i {
    : ( Vec i ) v ( xc_victims c 1 )
    ^ ? > ( vec_len [i] v ) 0 ( vec_at [i] v 0 ) -1
}

// The copies under way are over — or, `fails` times in a hundred, failed.
@ __over inout LmExp c inout i st i fails → v { ( xc_ram_kept c >= ( __rnd st 100 ) fails ) }

@ __traffic i slots i nmax i steps i seed i fails → i {
    : i nk * NEXP NLAY
    : ~ LmExp c ( xc_none )
    = . c on T
    ( xc_tables c slots nk )
    ( xc_layers c NEXP NLAY )
    ( xc_ram_tables c 64 nmax 8 nk )
    : ~ Sim w @ Sim { ( vec_new [i] ) ( vec_new [i] ) ( vec_zeroed [i] nk ) 0 0 }
    : ~ i k 0
    ~ < k slots { ( vec_push [i] . w slot -1 ) = k + k 1 }
    = k 0
    ~ < k + nmax 8 { ( vec_push [i] . w place -1 ) = k + k 1 }
    : ~ i st seed
    : ~ i t 0
    ~ < t steps {
        : b fill == 0 % t 7
        = . c tick + . c tick 1
        = . c stick . c tick
        : ~ i L 0
        ~ < L NLAY {
            : ( Vec i ) es ( __picks st ? fill 14 4 )
            ( xc_next_pass c )
            = . c done ? fill * L NEXP -1
            : ( Vec i ) les ( vec_new [i] )
            : ~ i j 0
            ~ < j ( vec_len [i] es ) {
                : i key + * L NEXP ( vec_at [i] es j )
                ? < ( xc_find c key ) 0 { ( vec_push [i] les key ) } {}
                = j + j 1
            }
            ? > ( vec_len [i] les ) 0 {
                : ~ ( Vec i ) ss ( vec_new [i] )
                ? fill {
                    ( __over c st fails )
                    = ss ( xc_victims c ( vec_len [i] les ) )
                } {
                    ? != . c qtick . c stick { ( __over c st fails ) ( xc_step_queues c ) } {}
                    = j 0
                    ~ < j ( vec_len [i] les ) {
                        : ~ i s ( xc_step_victim c )
                        // (the queue has run out: any, and when all the rest
                        // are on their way out, once they have left)
                        ? < s 0 { = s ( __any c ) } {}
                        ? < s 0 {
                            ( __over c st fails )
                            = s ( __any c )
                        } {}
                        ? >= s 0 {
                            ? == ( vec_at [i] . c pin s ) . c pass { ( __fail w `a slot in use is given away` ) } {}
                            ( xc_pin c s )
                            ( vec_push [i] ss s )
                        } {}
                        = j + j 1
                    }
                }
                ? != ( vec_len [i] ss ) ( vec_len [i] les ) { ( __fail w `fewer victims than misses` ) ^ . w bad } {}
                // (a slot this layer reads is not a victim, nor one twice)
                = j 0
                ~ < j ( vec_len [i] ss ) {
                    : i s ( vec_at [i] ss j )
                    ? fill { ? == ( vec_at [i] . c pin s ) . c pass { ( __fail w `a slot in use is given away` ) } {} ( xc_pin c s ) } {}
                    = j + j 1
                }
                // what is wanted from RAM stays there; the dirty go out
                : ( Vec i ) dirty ( vec_new [i] )
                : ~ i old 0
                = j 0
                ~ < j ( vec_len [i] ss ) {
                    : i s ( vec_at [i] ss j )
                    : i dk ( vec_at [i] . c key s )
                    ? >= ( xc_ram_at c ( vec_at [i] les j ) ) 0 { ( xc_ram_wanted c ( vec_at [i] les j ) ) } {}
                    ? == ( xc_ram_at c dk ) XC_LEAVING { ( __fail w `a slot on its way out is given away` ) } {}
                    ? & >= dk 0 < ( xc_ram_at c dk ) 0 {
                        ( vec_push [i] dirty s )
                        : i l ( vec_at [i] . c last s )
                        ? | == old 0 < l old { = old l } {}
                    } {}
                    = j + j 1
                }
                ? > ( vec_len [i] dirty ) 0 {
                    ~ & < ( vec_len [i] . . c ram free ) ( vec_len [i] dirty ) < ( vec_len [i] . . c ram key ) nmax { ( xc_ram_chunk c ( gpu_pinned_none ) ) }
                    : ( Vec i ) ps ( xc_ram_places c ( vec_len [i] dirty ) old )
                    = j 0
                    ~ < j ( vec_len [i] ps ) { ( __save c w ( vec_at [i] dirty j ) ( vec_at [i] ps j ) ) = j + j 1 }
                    ( __over c st fails )
                } {}
                = j 0
                ~ < j ( vec_len [i] les ) {
                    ( __load c w ( vec_at [i] les j ) ( vec_at [i] ss j ) )
                    ( xc_bind c ( vec_at [i] ss j ) ( vec_at [i] les j ) )
                    = j + j 1
                }
                // a decode step's: the places of the loaded to the coldest
                // (their copies under way until the next step)
                ? fill {} {
                    = j 0
                    ~ < j ( vec_len [i] les ) {
                        : i s ( xc_step_dirty c )
                        ? >= s 0 {
                            : ~ i p ? >= nmax nk -1 ( xc_ram_take c ( vec_at [i] les j ) )
                            ? & & < p 0 == ( vec_len [i] . . c ram free ) 0 < ( vec_len [i] . . c ram key ) nmax { ( xc_ram_chunk c ( gpu_pinned_none ) ) } {}
                            ? < p 0 { = p ?? ( vec_pop [i] . . c ram free ) { T x → x F → -1 } } {}
                            ? >= p 0 { ( __save c w s p ) } {}
                        } {}
                        = j + j 1
                    }
                }
                ( __check c w )
            } {}
            = L + L 1
        }
        = t + t 1
    }
    ( __over c st fails )
    // room for all: the file is read once an expert
    : ~ i twice 0
    = k 0
    ~ < k nk { ? > ( vec_at [i] . w seen k ) 1 { = twice + twice 1 } {} = k + k 1 }
    ? & & == fails 0 >= + slots nmax + nk + NEXP / NEXP 4 > twice 0 { ( __fail w `an expert was read from the file twice though RAM had room` ) } {}
    // memory given back: what is left is still true
    ~ > ( vec_len [i] . . c ram key ) 0 { ( xc_ram_unchunk c ) ( __check c w ) }
    ? > . w bad 0 {
        : String m ( string_from `  slots ` )
        ( string_push_int m slots ) ( string_push_str m ` places ` ) ( string_push_int m nmax )
        ( string_push_str m ` seed ` ) ( string_push_int m seed ) ( string_push_str m `: failures ` ) ( string_push_int m . w bad )
        ( nurl_println ( string_data m ) )
    } {}
    ^ . w bad
}

@ main → i {
    : ~ i bad 0
    : ~ i n 0
    : ~ i seed 1
    ~ <= seed 12 {
        // room for every expert, for all but a few, for hardly any, for each
        // twice over
        = bad + bad ( __traffic 96 144 200 seed 0 )
        = bad + bad ( __traffic 96 80 200 seed 0 )
        = bad + bad ( __traffic 60 24 200 seed 0 )
        = bad + bad ( __traffic 40 192 200 seed 0 )
        // (and with copies that fail: their places are free again, the
        // experts read from the file)
        = bad + bad ( __traffic 96 144 200 seed 20 )
        = bad + bad ( __traffic 60 24 200 seed 20 )
        = n + n 6
        = seed + seed 1
    }
    : String m ( string_from ? == bad 0 `PASS ` `FAIL ` )
    ( string_push_int m n )
    ( string_push_str m ` runs of the expert cache's two levels` )
    ( nurl_println ( string_data m ) )
    ^ ? == bad 0 0 1
}
