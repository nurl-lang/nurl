// maybe_lent_value_given_to_a_function_that_puts_it_away_refused: `: K y ( id ? c a ( mk 2 ) )  ( keep y )`, `K` with a `% Drop` and no copy, `keep` pushes its parameter to a Vec of its own. Where `c` holds, `y` is `a`'s value: `keep` released it, and then `a` did (in v0.105.0 too; it refused the call of `id` where `K` is an enum).
// Closed: a value that a call lends on some runs, with no copy, is refused by every function that takes it, not only by a `sink` and by one that keeps it past the call.
// AGORA-1901. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a value that a call lends on some runs given to a function that releases it with a container of its own: released twice
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ id K x → K { ^ x }

@ keep K x → i { : ( Vec K ) v ( vec_new [K] ) ( vec_push [K] v x ) ^ ( vec_len [K] v ) }

@ f b c → i {
    : K a ( mk 1 )
    : K y ( id ? c a ( mk 2 ) )
    ^ ( keep y )
}

@ main → i { ^ - + ( f T ) ( f F ) 2 }
