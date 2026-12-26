// number_read_out_of_a_local_into_a_returned_literal_runs_clean: `^ @ C { ( mh 6 ) . z n }`, z a local with a `% Drop` of its own: the literal holds a copy of the number, and z ends with the function, as it does where the number is read into a binding first.
// Closed with AGORA-1861: z was taken for part of what is returned, and leaked.
// map: §7.6 | A2 | runs-clean | - | a number read out of a local into a returned literal is a copy: the local is released, whatever its type
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String t }

// (A panic in this one would hide the rest: it only counts.)
% Drop H { @ drop H h → v { = g_gone + g_gone 1 } }

: B { String k i z }

: C { H k i z }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ mh i n → H { = g_made + g_made 1 ^ @ H { n ( mk n ) } }

@ mo i n → ?H { ^ @ ?H { T ( mh n ) } }

@ eo sink ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ eh sink H x → i { ^ . x n }

// Every value made is released once by now.
@ even s what → v {
    ? != g_made g_gone { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {}
    = g_made 0
    = g_gone 0
}

@ f_a b c → C { : H z ( mh 8 ) ^ @ C { ( mh 6 ) . z n } }

@ g_a b c → i { : C y ( f_a c ) ^ . y z }

@ f_b b c → C { : H z ( mh 8 ) ? c { : H y ( mh 6 ) ^ @ C { y . z n } } {} ^ @ C { ( mh 5 ) 1 } }

@ g_b b c → i { : C y ( f_b c ) ^ . y z }

@ f_c b c → ?C { : H z ( mh 8 ) ^ @ ?C { T @ C { ( mh 6 ) . z n } } }

@ g_c b c → i { ^ ?? ( f_c c ) { T y → . y z F → 0 } }

: PD { i a i b }

@ f_d b c → PD { : H z ( mh 8 ) ^ @ PD { 1 . z n } }

@ g_d b c → i { : PD y ( f_d c ) ^ . y b }

@ f_e b c → C { : H z ( mh 8 ) ^ ? c { : H y ( mh 6 ) @ C { y . z n } } @ C { ( mh 5 ) . z n } }

@ g_e b c → i { : C y ( f_e c ) ^ . y z }

: KH { H h i z }

@ f_h b c → C { : KH q @ KH { ( mh 8 ) 3 } ^ @ C { ( mh 6 ) . . q h n } }

@ g_h b c → i { : C y ( f_h c ) ^ . y z }

@ main → i {
    ( nurl_println_int + ( g_a T ) ( g_a F ) )
    ( even `a` )
    ( nurl_println_int + ( g_b T ) ( g_b F ) )
    ( even `b` )
    ( nurl_println_int + ( g_c T ) ( g_c F ) )
    ( even `c` )
    ( nurl_println_int + ( g_d T ) ( g_d F ) )
    ( even `d` )
    ( nurl_println_int + ( g_e T ) ( g_e F ) )
    ( even `e` )
    ( nurl_println_int + ( g_h T ) ( g_h F ) )
    ( even `h` )
    ^ 0
}
