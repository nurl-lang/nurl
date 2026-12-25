// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// predict.nu — which selects tier 8 turns into a branch.
//
// A cmov waits for its condition; a branch is predicted, and what depends on
// the chosen value goes on at once. In a search loop, where the next address
// is selected by comparing what the last one loaded, every turn waits for a
// load with the first and none does with the second. Where nothing waits for
// the condition anyway, a cmov is as fast and never mispredicted. A compiler
// for wasm cannot choose: `select` is all it has.
//
// The rule is that of LLVM's x86 back end (its cmov conversion): in an
// innermost loop, two turns are timed with every select waiting for its
// condition and with every one predicted. When that shortens the path, and by
// more with each turn, a select whose condition is known a quarter of a
// misprediction later than its values becomes a branch.

$ `stdlib/core/vec.nu`
$ `rjit.nu`

// cycles a misprediction costs, and records a loop may have to be looked at
@ pr_miss → i { ^ 16 }

@ pr_limit → i { ^ 400 }

// how long the result of record op takes, about
@ pr_latency i op → i {
    : i mk ( rj_memkind op )
    ? >= mk 0 { ^ ? == 0 & mk 1 5 1 } {}
    ? | == op 1 == op 181 { ^ 3 } {}  // multiplications
    ? | | == op 13 == op 15 == op 33 { ^ 4 } {}  // … with an addition or an xor
    ? | | == op 211 == op 212 & >= op 205 <= op 208 { ^ 6 } {}  // a load and one more
    ? | & >= op 96 <= op 99 & >= op 105 <= op 108 { ^ 20 } {}  // division
    ? ( rj_isfused op ) { ^ 2 } {}
    ? ( rj_isfloat op ) { ^ 4 } {}
    ^ 1
}

// what a select's value waits for when it is predicted: mostly one of the two
@ pr_mix i a i b0 → i {
    : i x / + + * 3 a b0 3 4
    : i y / + + * 3 b0 a 3 4
    ^ ? > x y x y
}

// Marks in c.pred, by record, the selects to branch for; empty when none is.
@ pr_run inout Rj c → v {
    : i n ( rj_get c ( rjs_n ) )
    : ( Vec i ) when ( vec_new [i] )  // per web, in the loop looked at: when it is known …
    : ( Vec i ) soon ( vec_new [i] )  // … and with every select predicted
    : ~ i r 0
    ~ < r n {
        : ~ i next + r 1
        : i h ( vec_at [i] . c lhead r )
        ? & >= h 0 == 46 ( rj_rw c r 0 ) {
            : i e ( vec_at [i] . c lend h )
            = next + e 1
            ? < - e h ( pr_limit ) {
                ? == 0 ( vec_len [i] when ) {
                    : i nw ( rj_get c ( rjs_nw ) )
                    ( ra_fill when nw 0 ) ( ra_fill soon nw 0 )
                } {}
                ( pr_loop c when soon h e )
            } {}
        } {}
        = r next
    }
}

@ pr_loop inout Rj c ( Vec i ) when ( Vec i ) soon i h i e → v {
    // innermost, and without a call
    : ~ i r h
    ~ <= r e {
        ? | != h ( vec_at [i] . c lhead r ) ( rj_iscall ( rj_rw c r 0 ) ) { ^ v } {}
        = r + r 1
    }
    : ( Vec i ) late ( vec_new [i] )
    : i first ( pr_turn c when soon h e late )
    ( vec_clear [i] late )
    : i second ( pr_turn c when soon h e late )
    // depth << 32 | depth when predicted
    : i d1 >> first 32
    : i d2 >> second 32
    : i g1 - d1 & first 4294967295
    : i g2 - d2 & second 4294967295
    : b pays & >= g2 4 ? == g1 g2 >= * 8 g1 d1 & & > g2 g1 >= * 2 - g2 g1 - d2 d1 >= * 8 g2 d2
    ? pays {
        ? == 0 ( vec_len [i] . c pred ) { ( ra_fill . c pred ( rj_get c ( rjs_n ) ) 0 ) } {}
        : ~ i k 0
        ~ < k ( vec_len [i] late ) { ( vec_put [i] . c pred ( vec_at [i] late k ) 1 ) = k + k 1 }
    } {}
    = r h
    ~ <= r e {
        : ~ i o ( vec_at [i] . c doff r )
        ~ < o ( vec_at [i] . c doff + r 1 ) {
            ( vec_put [i] when ( vec_at [i] . c dweb o ) 0 ) ( vec_put [i] soon ( vec_at [i] . c dweb o ) 0 )
            = o + o 1
        }
        = r + r 1
    }
}

@ pr_at inout Rj c ( Vec i ) t i o → i { : i w ( vec_at [i] . c uweb o ) ^ ? < w 0 0 ( vec_at [i] t w ) }

// One turn of the loop behind what is known; the longest path so far, both
// ways, as one number. The selects whose condition comes late go into `late`.
@ pr_turn inout Rj c ( Vec i ) when ( Vec i ) soon i h i e ( Vec i ) late → i {
    : ~ i deep 0
    : ~ i least 0
    : ~ i r h
    ~ <= r e {
        : i op ( rj_rw c r 0 )
        : i u0 ( vec_at [i] . c uoff r )
        : ~ i a 0
        : ~ i s0 0
        : ~ i o u0
        ~ < o ( vec_at [i] . c uoff + r 1 ) {
            : i x ( pr_at c when o )
            : i y ( pr_at c soon o )
            ? > x a { = a x } {}
            ? > y s0 { = s0 y } {}
            = o + o 1
        }
        ? == op 46 {
            : i vals ( pr_mix ( pr_at c when u0 ) ( pr_at c when + u0 1 ) )
            ? >= * 4 - ( pr_at c when + u0 2 ) vals ( pr_miss ) { ( vec_push [i] late r ) } {}
        } {}
        : i lat ( pr_latency op )
        = a + a lat
        = s0 ? == op 46 ( pr_mix ( pr_at c soon u0 ) ( pr_at c soon + u0 1 ) ) + s0 lat
        ? > a deep { = deep a } {}
        ? > s0 least { = least s0 } {}
        = o ( vec_at [i] . c doff r )
        ~ < o ( vec_at [i] . c doff + r 1 ) {
            ( vec_put [i] when ( vec_at [i] . c dweb o ) a ) ( vec_put [i] soon ( vec_at [i] . c dweb o ) s0 )
            = o + o 1
        }
        = r + r 1
    }
    ^ | << deep 32 least
}
