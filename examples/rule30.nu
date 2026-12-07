// rule30.nu — Wolfram's Rule 30 cellular automaton in NURL
//
// From a single live cell at the top, Rule 30 produces aperiodic
// chaotic patterns that never settle into a cycle. Stephen Wolfram
// famously used it as Mathematica's built-in RNG for years, and the
// same rule turns up in the pigmentation of the textile-cone snail
// Conus textile. Simple rule → endless complexity.
//
// The rule: for each cell,  new = left XOR (center OR right)
// (bit pattern 00011110₂ = 30 over the 8 possible LCR triples.)
//
// NURL features on display:
//   - Vec-backed rows read with vec_at and written with vec_put:
//     bounds-checked, no raw pointers, and every row frees itself
//     (nothing is freed by hand)
//   - Bitwise `&` / `|` on i64 (dispatched by operand type)
//   - Inline ternary `? cond then else` inside expressions
//   - Nested prefix arithmetic without parens

$ `stdlib/core/vec.nu`

// a XOR b  =  (a | b) - (a & b)   when a,b ∈ {0,1}
@ xor i a i b → i { ^ - | a b & a b }

// A Vec of `n` zeros.
@ zeros i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_reserve [i] v n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v 0 ) = k + k 1 }
    ^ v
}

@ render ( Vec i ) row → v {
    : i w ( vec_len [i] row )
    : ~ i x 0
    ~ < x w {
        ? == ( vec_at [i] row x ) 1
        ( nurl_print `█` )
        ( nurl_print ` ` )
        = x + x 1
    }
    ( nurl_print `\n` )
}

@ step ( Vec i ) cur ( Vec i ) nxt → v {
    : i w ( vec_len [i] cur )
    : ~ i j 0
    ~ < j w {
        // Toroidal edges: index -1 wraps to w-1, index w wraps to 0.
        : i L ( vec_at [i] cur ? > j 0 - j 1 - w 1 )
        : i C ( vec_at [i] cur j )
        : i R ( vec_at [i] cur ? < j - w 1 + j 1 0 )
        ( vec_put [i] nxt j ( xor L | C R ) )
        = j + j 1
    }
}

@ copy ( Vec i ) src ( Vec i ) dst → v {
    : i w ( vec_len [i] src )
    : ~ i k 0
    ~ < k w {
        ( vec_put [i] dst k ( vec_at [i] src k ) )
        = k + k 1
    }
}

@ main → i {
    : i width 79
    : i gens 40

    // Both rows start as zeros; plant a single live cell in the centre.
    : ( Vec i ) cur ( zeros width )
    : ( Vec i ) nxt ( zeros width )
    ( vec_put [i] cur / width 2 1 )

    ( nurl_print `\nRule 30 — Wolfram's chaotic cellular automaton\n\n` )

    : ~ i g 0
    ~ < g gens {
        ( render cur )
        ( step cur nxt )
        ( copy nxt cur )
        = g + g 1
    }

    ( nurl_print `\nFrom a single seed cell: pure chaos — yet 100% deterministic.\n` )
    ^ 0
}
