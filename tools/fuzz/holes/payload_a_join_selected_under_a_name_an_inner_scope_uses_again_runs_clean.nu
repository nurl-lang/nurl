// payload_a_join_selected_under_a_name_an_inner_scope_uses_again_runs_clean: a
// payload `x` a join selected, handed over where another `x` is in scope: the
// one the join named goes (beside AGORA-1510).
// map: §2.2 | A2 | runs-clean | - | …and by the binding meant, not by a later one of its name
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ eat sink H h → i { ^ . h n }

@ f b c → i {
    : ~ i k 0
    : ?H o ( mko 1 )
    : ?H p ( mko 2 )
    ?? o { T x → { ?? p { T w → { : H z ? c w x = k 1 ? > k 0 { : H x ( mkh 6 ) ^ + ( eat z ) . x n } { ^ 0 } } F → { ^ 0 } } } F → { ^ 0 } }
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
