// payload_of_an_enum_named_by_a_join_and_read_after_it_runs_clean: `?? q { V a → { ( us ? c a ( mk 2 ) ) … a … } }`: the arm took the payload out of the enum, whoever the join's value went to, and the call's temporary released it; `q` read as empty after.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1871
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | EN { V String W i }
: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) } }

: | HN { X H Y i }

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ us String x → i { ^ ( string_len x ) }

@ eat sink String x → i { ^ ( us x ) }

@ mkh i n → H { ^ @ H { n ( mk ) } }

@ ush H x → i { ^ ( us . x t ) }

@ copied b c → i {
    : EN q @ EN { V ( mk ) }
    : ~ i r 0
    ?? q {
        V a → {
            = r ( eat ? c a ( mk ) )
            = r + r ( us ? c a ( mk ) )
            : String z ? c a ( mk )
            = r + r ( eat z )
            : ~ i k 0
            ~ < k 2 { = r + r ( us ? c { a } { ( mk ) } ) = k + k 1 }
            = r + r ( us a )
        }
        W a → { = r a }
    }
    ^ + r ?? q { V a → ( us a ) W a → 0 }
}

// with no copy: lent to a call, and still the enum's
@ lent b c → i {
    : HN q @ HN { X ( mkh 1 ) }
    ^ ?? q { X a → + ( ush ? c a ( mkh 2 ) ) ( ush a ) Y a → a }
}

// …and out of a match's temporary it goes with the join's value
@ taken b c → i {
    : ( Vec H ) v ( vec_new [H] )
    ?? @ HN { X ( mkh 3 ) } { X a → { ( vec_push [H] v ? c a ( mkh 4 ) ) } Y a → {} }
    ^ ( ush ( vec_at [H] v 0 ) )
}

@ main → i {
    : i n + + ( copied T ) ( copied F ) + + ( lent T ) ( lent F ) + ( taken T ) ( taken F )
    ( nurl_print `\n` )
    ? != n 620 { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int n ) ) ) } {}
    ^ 0
}
