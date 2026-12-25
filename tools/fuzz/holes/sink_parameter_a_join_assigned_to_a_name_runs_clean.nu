// sink_parameter_a_join_assigned_to_a_name_runs_clean: `= z ? c p ( mk 2 )`, `p` a
// `sink` parameter: where the arm named p, z is a second name of its value. It
// hands that on, and p may be read after z was given another (read_after).
// map: §2.2, §2.4 | A2 | runs-clean | - | released twice where the arm named a local, and read after its destructor, in v0.105.0 (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ pushed b c sink H p → i {
    : ~ H z ( mk 7 )
    = z ? c p ( mk 2 )
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y z )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ given_another b c sink H p → i {
    : ~ H z ( mk 7 )
    = z ? c p ( mk 2 )
    : i r ( see z )
    = z ( mk 8 )
    ^ + * 10 r ( see z )
}

@ beside_a_local b c sink H p → i {
    : H b ( mk 4 )
    : ~ H z ( mk 7 )
    = z ? c p b
    ^ + * 10 ( see z ) ( see b )
}

@ read_after b c sink H p → i {
    : ~ H z ( mk 7 )
    = z ? c p ( mk 2 )
    = z ( mk 8 )
    ^ + * 10 ( see p ) ( see z )
}

@ pushed_beside_a_local b c sink H p → i {
    : H b ( mk 4 )
    : ~ H z ( mk 7 )
    = z ? c p b
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y z )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ main → i {
    ( check == ( pushed T ( mk 1 ) ) 1 `pushed, the parameter` )
    ( check == ( pushed F ( mk 1 ) ) 2 `pushed, the other` )
    ( check == ( given_another T ( mk 1 ) ) 18 `given another, the parameter` )
    ( check == ( given_another F ( mk 1 ) ) 28 `given another, the other` )
    ( check == ( beside_a_local T ( mk 1 ) ) 14 `beside a local, the parameter` )
    ( check == ( beside_a_local F ( mk 1 ) ) 44 `beside a local, the local` )
    ( check == ( read_after T ( mk 1 ) ) 18 `the parameter read after` )
    ( check == ( read_after F ( mk 1 ) ) 18 `and where it was not named` )
    ( check == ( pushed_beside_a_local T ( mk 1 ) ) 1 `pushed beside a local, the parameter` )
    ( check == ( pushed_beside_a_local F ( mk 1 ) ) 4 `pushed beside a local, the local` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
