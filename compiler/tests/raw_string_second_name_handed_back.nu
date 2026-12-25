// raw_string_second_name_handed_back.nu — a raw string handed back by a second
// name leaves with it, whatever holds it: a `: ~ s` born from a literal, a
// `sink s` parameter given a string of its own or a literal, a local on some
// runs. (AGORA-1757; the views that do not take it along are refused in
// diag_raw_string_second_name_outlives_its_text.nu.)

$ `stdlib/core/string.nu`

@ id s x → s { ^ x }

@ back_literal → s { : ~ s x `lit` : s y x ^ y }

@ back sink s x → s { : s y x ^ y }

@ back_block sink s x → s { ^ { : s y x y } }

@ back_join sink s x b c → s { : s y x ^ ? c y `z` }

@ back_call sink s x → s { : s y ( id x ) ^ y }

@ back_local_join i n b c → s { : s x ( nurl_str_int n ) : s y x ^ ? c y `z` }

@ mk i n → s { ^ ( nurl_str_cat `a text of its own on the heap ` ( nurl_str_int n ) ) }

@ main → i {
    ( nurl_println ( back_literal ) )
    ( nurl_println ( back ( mk 1 ) ) ) ( nurl_println ( back `a literal` ) )
    ( nurl_println ( back_block ( mk 2 ) ) ) ( nurl_println ( back_block `a literal` ) )
    ( nurl_println ( back_join ( mk 3 ) T ) ) ( nurl_println ( back_join ( mk 3 ) F ) ) ( nurl_println ( back_join `a literal` T ) )
    ( nurl_println ( back_call ( mk 4 ) ) ) ( nurl_println ( back_call `a literal` ) )
    ( nurl_println ( back_local_join 123456789 T ) ) ( nurl_println ( back_local_join 5 F ) )
    : s k ( back ( mk 6 ) ) ( nurl_println k )
    ^ 0
}
