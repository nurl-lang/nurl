// literal_that_ends_a_block_bound_or_handed_on_runs_clean: a struct or an option literal that ends a block, `: B y { @ B { ( mk ) 1 } }`, bound, assigned, returned, pushed and passed, in an arm and in a loop.
// Guard for AGORA-1898: the binding did not own what the literal took, and it leaked.
// map: §2.2 | A2 | runs-clean | - | a literal that ends a block owns its fields as the literal alone does: each is released once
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

@ g_a1 b c → i { : B y { @ B { ( mk 1 ) 1 } } ^ ( string_len . y k ) }

@ g_a2 b c → i { : B y ? c { @ B { ( mk 1 ) 1 } } { @ B { ( mk 2 ) 1 } } ^ ( string_len . y k ) }

@ g_a3 b c → i { : B y { : i q 1 @ B { ( mk 1 ) q } } ^ ( string_len . y k ) }

@ g_a4 b c → i { : C y { @ C { ( mh 1 ) 1 } } ^ . . y k n }

@ g_a5 b c → i { : ~ B y @ B { ( mk 1 ) 1 } = y { @ B { ( mk 1 ) 1 } } ^ ( string_len . y k ) }

@ g_a6 b c → i { : ?String y { @ ?String { T ( mk 1 ) } } ^ ?? y { T q → ( string_len q ) F → 0 } }

@ rd_a7 B x → i { ^ ( string_len . x k ) }

@ g_a7 b c → i { ^ ( rd_a7 { @ B { ( mk 1 ) 1 } } ) }

@ f_a8 b c → B { ^ { @ B { ( mk 1 ) 1 } } }

@ g_a8 b c → i { : B y ( f_a8 c ) ^ ( string_len . y k ) }

@ g_a9 b c → i { : B y { : String q ( mk 1 ) @ B { q 1 } } ^ ( string_len . y k ) }

@ g_aa b c → i { : ( Vec B ) v ( vec_new [B] ) ( vec_push [B] v { @ B { ( mk 1 ) 1 } } ) ^ ( string_len . ( vec_at [B] v 0 ) k ) }

@ g_ab b c → i { : String q ( mk 1 ) : B y { @ B { q 1 } } ^ ( string_len . y k ) }

@ g_aj b c → i { : ~ C y @ C { ( mh 1 ) 1 } = y { @ C { ( mh 2 ) 1 } } ^ . . y k n }

@ g_ak b c → i { : ~ B y @ B { ( mk 1 ) 1 } ? c { = y { : String q ( mk 2 ) @ B { q 2 } } } {} ^ ( string_len . y k ) }

@ g_al b c → i { : ~ ? String y @ ?String { F } ~ == 0 ?? y { T w → 1 F → 0 } { = y { @ ?String { T ( mk 1 ) } } } ^ ?? y { T w → ( string_len w ) F → 0 } }

@ h_ad String q → i { : B y { @ B { q 1 } } ^ ( string_len . y k ) }

@ g_ad b c → i { : String q ( mk 1 ) ^ + ( string_len q ) ( h_ad q ) }

@ h_ae B w → i { : B y { @ B { . w k 1 } } ^ ( string_len . y k ) }

@ g_ae b c → i { : B q @ B { ( mk 1 ) 2 } ^ + ( string_len . q k ) ( h_ae q ) }

@ g_af b c → i { : B y { { @ B { ( mk 1 ) 1 } } } ^ ( string_len . y k ) }

@ g_ag b c → i { : B y { ? c { @ B { ( mk 1 ) 1 } } { @ B { ( mk 1 ) 1 } } } ^ ( string_len . y k ) }

@ g_ah b c → i { : ~ i n 0 ~ < n 3 { : B y { @ B { ( mk 1 ) 1 } } = n + n . y z } ^ n }

: WAI { ( @ i ) f i n }

@ mf_ai i n → ( @ i ) { : String t ( mk n ) ^ \ → i { ^ ( string_len t ) } }

@ g_ai b c → i { : WAI y { @ WAI { ( mf_ai 1 ) 1 } } : ( @ i ) h . y f ^ ( h ) }

@ main → i {
    ( nurl_println_int + ( g_a1 T ) ( g_a1 F ) )
    ( even `a1` )
    ( nurl_println_int + ( g_a2 T ) ( g_a2 F ) )
    ( even `a2` )
    ( nurl_println_int + ( g_a3 T ) ( g_a3 F ) )
    ( even `a3` )
    ( nurl_println_int + ( g_a4 T ) ( g_a4 F ) )
    ( even `a4` )
    ( nurl_println_int + ( g_a5 T ) ( g_a5 F ) )
    ( even `a5` )
    ( nurl_println_int + ( g_a6 T ) ( g_a6 F ) )
    ( even `a6` )
    ( nurl_println_int + ( g_a7 T ) ( g_a7 F ) )
    ( even `a7` )
    ( nurl_println_int + ( g_a8 T ) ( g_a8 F ) )
    ( even `a8` )
    ( nurl_println_int + ( g_a9 T ) ( g_a9 F ) )
    ( even `a9` )
    ( nurl_println_int + ( g_aa T ) ( g_aa F ) )
    ( even `aa` )
    ( nurl_println_int + ( g_ab T ) ( g_ab F ) )
    ( even `ab` )
    ( nurl_println_int + ( g_aj T ) ( g_aj F ) )
    ( even `aj` )
    ( nurl_println_int + ( g_ak T ) ( g_ak F ) )
    ( even `ak` )
    ( nurl_println_int + ( g_al T ) ( g_al F ) )
    ( even `al` )
    ( nurl_println_int + ( g_ad T ) ( g_ad F ) )
    ( even `ad` )
    ( nurl_println_int + ( g_ae T ) ( g_ae F ) )
    ( even `ae` )
    ( nurl_println_int + ( g_af T ) ( g_af F ) )
    ( even `af` )
    ( nurl_println_int + ( g_ag T ) ( g_ag F ) )
    ( even `ag` )
    ( nurl_println_int + ( g_ah T ) ( g_ah F ) )
    ( even `ah` )
    ( nurl_println_int + ( g_ai T ) ( g_ai F ) )
    ( even `ai` )
    ^ 0
}
