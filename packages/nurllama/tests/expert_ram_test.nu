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
//
// Between steps the cache lends slots at its two ends and gets them back,
// more and fewer (model.nu: __lm_xc_lend): a lent slot holds no expert and
// is never a victim, and an expert that had to go was colder than every one
// that stayed.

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
    i dense  // bit L: layer L has no experts
}

@ __is_moe Sim w i L → b { ^ == 0 & >> . w dense L 1 }

// How many of the first n layers have experts.
@ __moe_before Sim w i n → i {
    : ~ i k 0
    : ~ i L 0
    ~ < L n { ? ( __is_moe w L ) { = k + k 1 } {} = L + L 1 }
    ^ k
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
        ? == ( vec_at [i] . c pin s ) XC_LENT {
            ? >= k 0 { ( __fail w `a lent slot holds an expert` ) } {}
            ? & >= s . c head < s - . c slots . c tail { ( __fail w `a slot outside the lent ranges is lent` ) } {}
        } { ? | < s . c head >= s - . c slots . c tail { ( __fail w `a slot of the lent ranges is not lent` ) } {} }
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

// The experts of `dirty` that are worth a place copied out. None of those
// is given up for one worth less: in a prefill no copy of the layer being
// run, and none of a layer ahead for an expert of a layer already run.
@ __saves inout LmExp c inout Sim w ( Vec i ) dirty ( Vec i ) les b early → v {
    : ( Vec i ) was ( mem_dup . . c ram at )
    // (the copies nobody needs now: the device has the expert, no launch
    // uses it and it is not about to go)
    : ~ i spare ( vec_len [i] . . c ram free )
    : ~ i a 0
    ~ < a . c slots {
        : i ka ( vec_at [i] . c key a )
        ? & & >= ka 0 < ( vec_at [i] . c pin a ) . c pass >= ( xc_ram_at c ka ) 0 { = spare + spare 1 } {}
        = a + a 1
    }
    : ( Vec i ) sp ( xc_ram_saves c dirty early )
    : i nd ( vec_len [i] dirty )
    ? & early > / ( vec_len [i] sp ) 2 spare { ( __fail w `an early copy takes the only one of another expert` ) } {}
    ? < / ( vec_len [i] sp ) 2 ? < nd spare nd spare { ( __fail w `an expert is lost though the device has another of which RAM has a copy` ) } {}
    // (`les` are loaded next, from their copies where they have one)
    : ~ i lj 0
    ~ < lj ( vec_len [i] les ) {
        : i lk ( vec_at [i] les lj )
        ? & >= ( vec_at [i] was lk ) 0 != ( xc_ram_at c lk ) ( vec_at [i] was lk ) { ( __fail w `a copy about to be loaded is given up` ) } {}
        = lj + lj 1
    }
    : i now ? < . c done 0 -1 / . c done NEXP
    : ~ i worst -1  // the most urgent layer ahead among the saved
    : ~ i j 0
    ~ < j ( vec_len [i] sp ) {
        : i Lk / ( vec_at [i] . c key ( vec_at [i] sp j ) ) NEXP
        ? & >= now 0 > Lk now { = worst ? | < worst 0 < Lk worst Lk worst } {}
        = j + j 2
    }
    : ~ i k 0
    ~ < k ( vec_len [i] was ) {
        ? & & & >= now 0 >= ( vec_at [i] was k ) 0 == ( xc_ram_at c k ) -1 < ( vec_at [i] . c at k ) 0 {
            ? == / k NEXP now { ( __fail w `a copy the layer being run may read is dropped` ) } {}
            ? & > / k NEXP now | < worst 0 < / k NEXP worst { ( __fail w `a copy a layer ahead will read is dropped for less` ) } {}
        } {}
        = k + k 1
    }
    = j 0
    ~ < j ( vec_len [i] sp ) { ( __save c w ( vec_at [i] sp j ) ( vec_at [i] sp + j 1 ) ) = j + j 2 }
}

// A prefill's end: the experts at hand in the order of their use in the
// prompt, and the empty slots taken by the most used that RAM has.
@ __pass_over inout LmExp c inout Sim w → v {
    ( xc_pass_over c )
    : ~ i a 0
    ~ < a . c slots {
        : i ka ( vec_at [i] . c key a )
        : ~ i b 0
        ~ & >= ka 0 < b . c slots {
            : i kb ( vec_at [i] . c key b )
            ? & & >= kb 0 < ( vec_at [i] . c cnt ka ) ( vec_at [i] . c cnt kb ) > ( vec_at [i] . c last a ) ( vec_at [i] . c last b ) { ( __fail w `an expert used less in the prompt counts as used later` ) } {}
            = b + b 1
        }
        = a + a 1
    }
    : ( Vec i ) es ( vec_new [i] )
    = a 0
    ~ < a . c slots {
        ? & < ( vec_at [i] . c key a ) 0 != ( vec_at [i] . c pin a ) XC_LENT { ( vec_push [i] es a ) } {}
        = a + a 1
    }
    : ( Vec i ) ks ( xc_absent c ( vec_len [i] es ) )
    = a 0
    ~ < a ( vec_len [i] ks ) {
        ? < ( xc_ram_at c ( vec_at [i] ks a ) ) 0 { ( __fail w `an expert to be brought is not in RAM` ) } {}
        ( __load c w ( vec_at [i] ks a ) ( vec_at [i] es a ) )
        ( xc_bring c ( vec_at [i] es a ) ( vec_at [i] ks a ) )
        = a + a 1
    }
    ( __check c w )
}

// Slots a … b − 1 lent, as __lm_xc_lend does it.
@ __lend inout LmExp c inout Sim w i nmax i a i b → v {
    ( xc_ram_kept c T )
    ( xc_next_pass c )
    : ( Vec i ) mv ( xc_moves c a b )
    : ( Vec i ) gone ( xc_gone c a b mv )
    // the last use of the hottest that goes, of the coldest that stays
    : ( Vec i ) goes ( vec_zeroed [i] . c slots )
    : ( Vec i ) dirty ( vec_new [i] )
    : ~ i hot -1
    : ~ i j 0
    ~ < j ( vec_len [i] gone ) {
        : i s ( vec_at [i] gone j )
        : i l ( vec_at [i] . c last s )
        : b _g ( vec_set [i] goes s 1 )
        ? > l hot { = hot l } {}
        ? == ( xc_ram_at c ( vec_at [i] . c key s ) ) -1 { ( vec_push [i] dirty s ) } {}
        = j + j 1
    }
    : ~ i s 0
    ~ < s . c slots {
        ? & >= ( vec_at [i] . c key s ) 0 & == ( vec_at [i] goes s ) 0 < ( vec_at [i] . c last s ) hot { ( __fail w `an expert went and a colder one stayed` ) } {}
        = s + s 1
    }
    ~ & < ( vec_len [i] . . c ram free ) ( vec_len [i] dirty ) < ( vec_len [i] . . c ram key ) nmax { ( xc_ram_chunk c ( gpu_pinned_none ) ) }
    ( __saves c w dirty ( vec_new [i] ) F )
    ( xc_ram_kept c T )
    = j 0
    ~ < j ( vec_len [i] mv ) {
        : i f ( vec_at [i] mv j )
        : i t ( vec_at [i] mv + j 1 )
        ? & >= t a < t b { ( __fail w `an expert moves into the range being emptied` ) } {}
        ? == ( vec_at [i] . c pin t ) XC_LENT { ( __fail w `an expert moves into a lent slot` ) } {}
        : b _b ( vec_set [i] . w slot t ( vec_at [i] . w slot f ) )
        ( xc_moved c f t )
        = j + j 2
    }
    ( xc_lend c a b )
}

// The two ends lent anew: the context's only grows until it is let go, a
// prompt's store comes and goes.
@ __lends inout LmExp c inout Sim w i nmax inout i st → v {
    : i most / . c slots 4
    : i h ( __rnd st + most 1 )
    ? > h . c head {
        ( __lend c w nmax . c head h )
        = . c head h
    } { ? == h 0 { ( xc_return c 0 . c head ) = . c head 0 } {} }
    ( __check c w )
    ? > . c tail 0 {
        ( xc_return c - . c slots . c tail . c slots )
        = . c tail 0
    } {
        : i r ( __rnd st + most 1 )
        ( __lend c w nmax - . c slots r . c slots )
        = . c tail r
    }
    ( __check c w )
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

// A prefill layer's victims: none of the layer's own while another layer's
// could go, none of a layer ahead while the layers already run hold more
// than their share, and of theirs the least used.
@ __order LmExp c inout Sim w ( Vec i ) ss i L → v {
    : ( Vec i ) goes ( vec_zeroed [i] . c slots )
    : ~ i own 0
    : ~ i ahead 0
    : ~ i j 0
    ~ < j ( vec_len [i] ss ) {
        : i s ( vec_at [i] ss j )
        : i k ( vec_at [i] . c key s )
        : b _g ( vec_set [i] goes s 1 )
        ? >= k 0 {
            ? == / k NEXP L { = own + own 1 } {}
            ? > / k NEXP L { = ahead + ahead 1 } {}
        } {}
        = j + j 1
    }
    : i share / * ( xc_room c ) ( __moe_before w L ) ( __moe_before w NLAY )
    : ~ i held 0
    : ~ i gone 0  // of the layers run, those that go
    : ~ i rest 0  // of the layers ahead, those that stay
    : ~ i other 0
    // of the layers run, those RAM has a copy of (0) and those it has not
    // (1): the best that goes, the worst that stays
    : ( Vec i ) most ( vec_new [i] )
    ( vec_push [i] most -1 )
    ( vec_push [i] most -1 )
    : ( Vec i ) least ( vec_new [i] )
    ( vec_push [i] least -1 )
    ( vec_push [i] least -1 )
    : ~ i s 0
    ~ < s . c slots {
        : i k ( vec_at [i] . c key s )
        ? & >= k 0 < ( vec_at [i] . c pin s ) . c pass {
            : b go == ( vec_at [i] goes s ) 1
            ? & ! go != / k NEXP L { = other + other 1 } {}
            ? & & ! go > / k NEXP L != ( xc_ram_at c k ) XC_LEAVING { = rest + rest 1 } {}
            ? < / k NEXP L {
                : i u ( vec_at [i] . c cnt k )
                : i cl ? >= ( xc_ram_at c k ) 0 0 1
                ? go { = gone + gone 1 ? > u ( vec_at [i] most cl ) { : b _m ( vec_set [i] most cl u ) } {} } {
                    = held + held 1
                    ? & != ( xc_ram_at c k ) XC_LEAVING | < ( vec_at [i] least cl ) 0 < u ( vec_at [i] least cl ) { : b _l ( vec_set [i] least cl u ) } {}
                }
            } {}
        } {}
        = s + s 1
    }
    ? & > own 0 > other 0 { ( __fail w `the layer's own expert goes though another could` ) } {}
    ? & & > gone 0 < held share > rest 0 { ( __fail w `a layer done gives up its share before one still to be read` ) } {}
    ? & > ahead 0 > held share { ( __fail w `an expert still to be read goes before one of a layer done` ) } {}
    : ~ i cl 0
    ~ < cl 2 {
        : i lo ( vec_at [i] least cl )
        ? & >= lo 0 > ( vec_at [i] most cl ) lo { ( __fail w `an expert the prompt used more goes before one it used less` ) } {}
        = cl + cl 1
    }
    // (one RAM has a copy of stays only when none is copied out)
    ? & >= ( vec_at [i] least 0 ) 0 >= ( vec_at [i] most 1 ) 0 { ( __fail w `an expert is copied out though another has its copy` ) } {}
}

@ __any LmExp c → i {
    : ( Vec i ) v ( xc_victims c 1 )
    ^ ? > ( vec_len [i] v ) 0 ( vec_at [i] v 0 ) -1
}

// The copies under way are over — or, `fails` times in a hundred, failed.
@ __over inout LmExp c inout i st i fails → v { ( xc_ram_kept c >= ( __rnd st 100 ) fails ) }

@ __traffic i slots i nmax i steps i seed i fails b lends i dense → i {
    : i nk * NEXP NLAY
    : ~ LmExp c ( xc_none )
    = . c on T
    ( xc_tables c slots nk )
    ( xc_layers c NEXP NLAY )
    ( xc_ram_tables c 64 nmax 8 nk )
    : ~ Sim w @ Sim { ( vec_new [i] ) ( vec_new [i] ) ( vec_zeroed [i] nk ) 0 0 dense }
    : ~ i k 0
    ~ < k NLAY { ? ( __is_moe w k ) { ( xc_moe_layer c k ) } {} = k + k 1 }
    = k 0
    ~ < k slots { ( vec_push [i] . w slot -1 ) = k + k 1 }
    = k 0
    ~ < k + nmax 8 { ( vec_push [i] . w place -1 ) = k + k 1 }
    : ~ i st seed
    : ~ i t 0
    ~ < t steps {
        : b fill == 0 % t 7
        ? & lends == 0 % t 5 { ( __lends c w nmax st ) } {}
        = . c tick + . c tick 1
        = . c stick . c tick
        : ~ i L 0
        ~ < L NLAY {
            ? ( __is_moe w L ) {} { = L + L 1 continue }
            : ( Vec i ) es ( __picks st ? fill 14 4 )
            ( xc_next_pass c )
            = . c done ? fill * L NEXP -1
            ? fill {
                : ( Vec i ) picks ( vec_zeroed [i] NEXP )
                : ~ i q 0
                ~ < q ( vec_len [i] es ) { : b _p ( vec_set [i] picks ( vec_at [i] es q ) + 1 ( __rnd st 40 ) ) = q + q 1 }
                ( xc_count c L picks 512 )
            } {}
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
                    // (with the last copies out under way, half the time;
                    // over when their slots are needed: __lm_xc_victims)
                    ? == ( __rnd st 2 ) 0 { ( __over c st fails ) } {}
                    = ss ( xc_victims c ( vec_len [i] les ) )
                    ? < ( vec_len [i] ss ) ( vec_len [i] les ) {
                        ( __over c st fails )
                        = ss ( xc_victims c ( vec_len [i] les ) )
                    } {}
                    ( __order c w ss L )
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
                    ? >= ( vec_at [i] . c pin s ) XC_LENT { ( __fail w `a lent slot is given away` ) } {}
                    ? fill { ? == ( vec_at [i] . c pin s ) . c pass { ( __fail w `a slot in use is given away` ) } {} ( xc_pin c s ) } {}
                    = j + j 1
                }
                // what is wanted from RAM stays there; the dirty go out
                : ( Vec i ) dirty ( vec_new [i] )
                = j 0
                ~ < j ( vec_len [i] ss ) {
                    : i s ( vec_at [i] ss j )
                    : i dk ( vec_at [i] . c key s )
                    ? >= ( xc_ram_at c ( vec_at [i] les j ) ) 0 { ( xc_ram_wanted c ( vec_at [i] les j ) ) } {}
                    ? == ( xc_ram_at c dk ) XC_LEAVING { ( __fail w `a slot on its way out is given away` ) } {}
                    ? & >= dk 0 < ( xc_ram_at c dk ) 0 { ( vec_push [i] dirty s ) } {}
                    = j + j 1
                }
                ? fill { ( __over c st fails ) } {}
                ? > ( vec_len [i] dirty ) 0 {
                    ~ & < ( vec_len [i] . . c ram free ) ( vec_len [i] dirty ) < ( vec_len [i] . . c ram key ) nmax { ( xc_ram_chunk c ( gpu_pinned_none ) ) }
                    ( __saves c w dirty les F )
                    ( __over c st fails )
                } {}
                = j 0
                ~ < j ( vec_len [i] les ) {
                    ( __load c w ( vec_at [i] les j ) ( vec_at [i] ss j ) )
                    ( xc_bind c ( vec_at [i] ss j ) ( vec_at [i] les j ) )
                    = j + j 1
                }
                // a prefill's: the next layer's slots are copied out while
                // this one runs (under way until slots are chosen again)
                ? & fill < L - NLAY 1 {
                    : i ps . c pass
                    : ( Vec i ) pins ( mem_dup . c pin )
                    : ( Vec i ) sp ( xc_ahead c ( vec_len [i] les ) )
                    : ( Vec i ) dt ( vec_new [i] )
                    = j 0
                    ~ < j ( vec_len [i] sp ) {
                        : i s ( vec_at [i] sp j )
                        ? >= ( vec_at [i] sp + j 1 ) XC_LENT { ( __fail w `a lent slot is copied out` ) } {}
                        : i dk ( vec_at [i] . c key s )
                        ? & >= dk 0 == ( xc_ram_at c dk ) -1 { ( vec_push [i] dt s ) } {}
                        = j + j 2
                    }
                    ? > ( vec_len [i] dt ) 0 { ( __saves c w dt ( vec_new [i] ) T ) } {}
                    ( xc_ahead_over c sp )
                    ? != ps . c pass { ( __fail w `the pass moved on` ) } {}
                    = j 0
                    ~ < j . c slots {
                        ? != ( vec_at [i] pins j ) ( vec_at [i] . c pin j ) { ( __fail w `a slot stays pinned for a pass not run` ) } {}
                        = j + j 1
                    }
                } {}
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
        ? fill { ( __pass_over c w ) } {}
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

@ __has ( Vec i ) v i x → b {
    : ~ i j 0
    ~ < j ( vec_len [i] v ) { ? == ( vec_at [i] v j ) x { ^ T } {} = j + j 1 }
    ^ F
}

// The queue of late down projections (XcLate): slots given to one expert
// after another, some of them sent for (`send` in a hundred turns), some sends
// failing. Whoever is handed out is late, not on its way, and one slot; the
// queue stays near the slots' number however long none is sent for; and every
// late slot comes out in the end.
@ __late_queue i slots i turns i seed i send → i {
    : ~ i st seed
    : ~ i bad 0
    : ~ LmExp c ( xc_none )
    ( xc_tables c slots * NEXP NLAY )
    = . . c late on T
    : ~ i s 0
    ~ < s slots { ( vec_push [i] . . c late at -1 ) ( vec_push [b] . . c late fly F ) = s + s 1 }
    : ~ ( Vec i ) out ( vec_new [i] )
    : ~ i t 0
    ~ < t turns {
        // (three slots, none of them on its way, get another expert)
        : ~ i j 0
        ~ < j 3 {
            = s ( __rnd st slots )
            ? ( vec_at [b] . . c late fly s ) {} { ( xc_late_whole c s ) ( xc_late_add c s j ) }
            = j + j 1
        }
        ? < ( __rnd st 100 ) send {
            : ( Vec i ) got ( xc_late_next c 2 )
            = j 0
            ~ < j ( vec_len [i] got ) {
                = s ( vec_at [i] got j )
                ? | ! ( xc_is_late c s ) ( __has out s ) { = bad + bad 1 } {}
                ( vec_push [i] out s )
                = j + j 1
            }
        } {}
        ? & > ( vec_len [i] out ) 0 < ( __rnd st 100 ) 30 {
            = s ?? ( vec_remove [i] out 0 ) { T x → x F → 0 }
            ? < ( __rnd st 100 ) 20 { ( xc_late_again c s ) } { ( xc_late_whole c s ) }
        } {}
        ? > ( vec_len [i] . . c late q ) + 20 * 2 slots { = bad + bad 1 } {}
        = t + t 1
    }
    ~ > ( vec_len [i] out ) 0 { ( xc_late_whole c ?? ( vec_pop [i] out ) { T x → x F → 0 } ) }
    : ( Vec i ) rest ( xc_late_next c * 2 slots )
    ? != ( vec_len [i] rest ) . . c late n { = bad + bad 1 } {}
    ? > bad 0 { ( nurl_eprintln `the queue of late down projections` ) } {}
    ^ bad
}

@ main → i {
    : ~ i bad 0
    : ~ i n 0
    : ~ i seed 1
    ~ <= seed 12 {
        // room for every expert, for all but a few, for hardly any, for each
        // twice over
        = bad + bad ( __traffic 96 144 200 seed 0 F 0 )
        = bad + bad ( __traffic 96 80 200 seed 0 F 0 )
        = bad + bad ( __traffic 60 24 200 seed 0 F 0 )
        = bad + bad ( __traffic 40 192 200 seed 0 F 0 )
        // (and with copies that fail: their places are free again, the
        // experts read from the file)
        = bad + bad ( __traffic 96 144 200 seed 20 F 0 )
        = bad + bad ( __traffic 60 24 200 seed 20 F 0 )
        // … and with slots lent and returned
        = bad + bad ( __traffic 96 192 200 seed 0 T 0 )
        = bad + bad ( __traffic 96 80 200 seed 0 T 0 )
        = bad + bad ( __traffic 80 0 200 seed 0 T 0 )
        = bad + bad ( __traffic 96 80 200 seed 20 T 0 )
        // … and where some layers have no experts: the first and one in the
        // middle, the last two
        = bad + bad ( __traffic 80 80 200 seed 0 F 9 )
        = bad + bad ( __traffic 60 24 200 seed 0 T 48 )
        // the late down projections' queue: none sent for, a few, most
        = bad + bad ( __late_queue 10 2000 seed 0 )
        = bad + bad ( __late_queue 10 2000 seed 20 )
        = bad + bad ( __late_queue 60 2000 seed 90 )
        = n + n 15
        = seed + seed 1
    }
    : String m ( string_from ? == bad 0 `PASS ` `FAIL ` )
    ( string_push_int m n )
    ( string_push_str m ` runs of the expert cache's two levels` )
    ( nurl_println ( string_data m ) )
    ^ ? == bad 0 0 1
}
