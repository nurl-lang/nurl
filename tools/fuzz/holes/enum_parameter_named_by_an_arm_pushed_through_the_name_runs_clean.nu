// enum_parameter_named_by_an_arm_pushed_through_the_name_runs_clean: `: ~ G y ? c a b
// ( vec_push [G] w y )`, `a` a parameter that is an enum with no copy: it has a slot
// with a drop flag, as any parameter of such a type, and the push takes the value there.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1783, AGORA-1518
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | G { Full H Bare i }

@ mkg i n → G { ^ @ G { Full ( mk n ) } }

@ seeg G x → i { ^ ?? x { Full h → ( see h ) Bare n → n } }

@ f b c G a → i {
    : G b ( mkg 2 )
    : ~ G y ? c a b
    : ( Vec G ) w ( vec_new [G] )
    ( vec_push [G] w y )
    ^ ( seeg ( vec_at [G] w 0 ) )
}

@ main → i {
    ( check == ( f T ( mkg 1 ) ) 1 `the parameter` )
    ( check == ( f F ( mkg 1 ) ) 2 `the local` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
