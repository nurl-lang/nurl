// binding_moved_into_a_call_read_for_its_later_argument.nu — AGORA-1867: `c`
// moves into `blank`, its flag down first, and is read out of its slot for
// `full` and for the call after that: one value (selftest.sh, part 2b).
$ `stdlib/core/vec.nu`

: C { ( Vec i ) a i n }
: M { C c i s ( Vec i ) e }

@ blank C c i s → M { ^ @ M { c s ( vec_new [i] ) } }

@ full C c → i { ^ + . c n ( vec_len [i] . c a ) }

@ coef i n → C { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ @ C { v n } }

@ mk i n b w → M {
    : C c ( coef n )
    : i k ? w ( full c ) 0
    ( nurl_println_int k )
    ^ ( blank c ( full c ) )
}

@ main → i { : M m ( mk 3 T ) ^ - . m s 4 }
