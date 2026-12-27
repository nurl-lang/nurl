// struct_viewing_its_own_text_handed_back_by_a_second_name_runs_clean: a struct that holds a String and a view of it, copied where a call hands its parameter back by another name, `: SV z a  ^ z`: the copy viewed the text of the temporary that went.
// Guard for AGORA-1890: until its fix `: SV q ( pass ( mk ) )` read freed memory; a temporary moves into the result now.
// map: §7.6 | A2 | runs-clean | - | a struct viewing its own text, handed back by a second name of a parameter, reads its own text wherever the call stands
$ `stdlib/core/string.nu`

: SV { String t s v }

@ mk i n → SV { : String t ( string_from `a text long enough for the heap` ) : s v ( string_data t ) ^ @ SV { t v } }

@ len SV x → i { ^ ( nurl_str_len . x v ) }

@ eat sink SV x → i { ^ ( len x ) }

@ id SV x → SV { ^ x }

@ pick_c2 SV a SV b b c → SV { : ~ SV z a ? c { = z b } {} ^ z }

@ g_c2 → i { : SV p ( mk 3 ) : SV q ( pick_c2 ( mk 1 ) p F ) ^ + ( len p ) ( len q ) }

@ pick_c3 SV a SV b b c → SV { : ~ SV z a ? c { = z b } {} ^ z }

@ g_c3 → i { : SV p ( mk 3 ) : SV q ( pick_c3 ( mk 1 ) p T ) ^ + ( len p ) ( len q ) }

@ pick_c4 SV a SV b b c → SV { : ~ SV z a ? c { = z b } {} ^ z }

@ g_c4 → i { : SV q ( pick_c4 ( mk 1 ) ( mk 2 ) T ) ^ ( len q ) }

@ pick_c5 SV a SV b b c → SV { : ~ SV z a ? c { = z b } {} ^ z }

@ g_c5 → i { : SV q ( pick_c5 ( mk 1 ) ( mk 2 ) F ) ^ ( len q ) }

@ pass_d1 SV a → SV { : SV z a ^ z }

@ g_d1 → i { : String t ( string_from `a text long enough for the heap` ) : s v ( string_data t ) : SV q ( pass_d1 @ SV { t v } ) ^ ( len q ) }

@ pass_d2 SV a → SV { : SV z a ^ z }

@ g_d2 → i { ^ ( len ( pass_d2 ( mk 1 ) ) ) }

@ pass_d3 SV a → SV { : SV z a ^ z }

@ g_d3 → i { : ~ SV q ( mk 2 ) = q ( pass_d3 ( mk 1 ) ) ^ ( len q ) }

@ pass_d4 SV a → SV { : SV z a ^ z }

@ h_d4 → SV { ^ ( pass_d4 ( mk 1 ) ) }

@ g_d4 → i { : SV q ( h_d4 ) ^ ( len q ) }

@ pass_d5 SV a → SV { : SV z a ^ z }

@ g_d5 → i { : ( Vec SV ) w ( vec_new [SV] ) ( vec_push [SV] w ( pass_d5 ( mk 1 ) ) ) ^ ( len ( vec_at [SV] w 0 ) ) }

@ po_d7 ? SV a → ?SV { : ?SV z a ^ z }

@ mo_d7 → ?SV { ^ @ ?SV { T ( mk 1 ) } }

@ g_d7 → i { : ?SV q ( po_d7 ( mo_d7 ) ) ^ ?? q { T x → ( len x ) F → 0 } }

@ pass_d8 SV a → SV { : SV z a ^ z }

@ g_d8 → i { ^ ( eat ( pass_d8 ( mk 1 ) ) ) }

@ pv_e1 ( Vec SV ) a → ( Vec SV ) { : ( Vec SV ) z a ^ z }

@ mv_e1 → ( Vec SV ) { : ( Vec SV ) w ( vec_new [SV] ) ( vec_push [SV] w ( mk 1 ) ) ^ w }

@ g_e1 → i { : ( Vec SV ) q ( pv_e1 ( mv_e1 ) ) ^ ( len ( vec_at [SV] q 0 ) ) }

@ pg_e2 [A] A a → A { : A z a ^ z }

@ g_e2 → i { : SV q ( pg_e2 [SV] ( mk 1 ) ) ^ ( len q ) }

@ main → i {
    ( nurl_println_int ( g_c2 ) )
    ( nurl_println_int ( g_c3 ) )
    ( nurl_println_int ( g_c4 ) )
    ( nurl_println_int ( g_c5 ) )
    ( nurl_println_int ( g_d1 ) )
    ( nurl_println_int ( g_d2 ) )
    ( nurl_println_int ( g_d3 ) )
    ( nurl_println_int ( g_d4 ) )
    ( nurl_println_int ( g_d5 ) )
    ( nurl_println_int ( g_d7 ) )
    ( nurl_println_int ( g_d8 ) )
    ( nurl_println_int ( g_e1 ) )
    ( nurl_println_int ( g_e2 ) )
    ^ 0
}
