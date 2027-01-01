// closure_over_a_literal_argument_kept_by_an_owner_runs_clean: a closure over a literal that is a call's argument is wrapped and kept in a struct
// The literal goes at the end of its statement, and what the struct keeps is a copy by then.
// map: §2.8 | A2 | runs-clean | - | AGORA-2254: a closure over a literal that is a call's argument is wrapped and kept in a struct
$ `stdlib/core/vec.nu`

: Sh { ( Vec i ) s }
: Hold { ( @ i ) f }

@ one i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ lenof Sh h → ( @ i ) { ^ \ → i { ^ ( vec_len [i] . h s ) } }

@ wrap ( @ i ) b → ( @ i ) { ^ \ → i { ^ ( b ) } }

@ keep ( @ i ) b → Hold { ^ @ Hold { b } }

@ main → i {
    : Hold top ( keep ( wrap ( lenof @ Sh { ( one 7 ) } ) ) )
    : ( @ i ) g . top f
    ^ ( g )
}
