// enum_sink_parameter_an_arm_names_pushed_runs_clean: a `sink` parameter of an
// enum type, named by an arm and pushed: its owner slot was not told
// (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | a `sink` parameter of an enum an arm names goes too
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

: | Eh { Some H None }

@ g sink Eh e b c → i { : ( Vec Eh ) v ( vec_new [Eh] ) ( vec_push [Eh] v ? c e @ Eh { None } ) ^ ( vec_len [Eh] v ) }

@ f b c → i { ^ ( g @ Eh { Some ( mkh 1 ) } c ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
