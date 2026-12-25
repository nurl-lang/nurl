// diag_raw_string_second_name_outlives_its_text.nu — a `: ~ s` born from a
// literal owns a copy of its text, and a `sink s` parameter owns what it was
// handed: another name of either is a view, which ends when the text is
// replaced or the function returns. (AGORA-1771)

$ `stdlib/core/vec.nu`

: Q { s t }

@ id s a → s { ^ a }

// The text is replaced under the view.

@ replaced → v { : ~ s x `a` : s y x = x `b` ( nurl_println y ) }

@ replaced_in_an_arm b c → v { : ~ s x `a` : s y x ? c { = x `b` } {} ( nurl_println y ) }

@ replaced_literal → v { : ~ s x ( nurl_str_int 1 ) = x `b` : s y x = x `c` ( nurl_println y ) }

@ replaced_join b c → v { : ~ s x `a` = x ? c `g` `b` : s y x = x `c` ( nurl_println y ) }

@ in_a_struct → v { : ~ s x `a` : Q w @ Q { x } = x `b` ( nurl_println . w t ) }

@ in_a_vec → v {
    : ~ s x `a`
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v x )
    = x `b`
    ( nurl_println ( vec_at [s] v 0 ) )
}

@ in_a_closure → v { : ~ s x `a` : ( @ v ) c \ → v { ( nurl_println x ) } = x `b` ( c ) }

// The text goes with the function.

@ back_literal → s { : ~ s x `lit` : s y x ^ y }

@ back sink s x → s { : s y x ^ y }

@ back_block sink s x → s { ^ { : s y x y } }

@ back_join sink s x b c → s { : s y x ^ ? c y `z` }

@ back_call sink s x → s { : s y ( id x ) ^ y }

@ back_closure sink s x → ( @ v ) { ^ \ → v { ( nurl_println x ) } }

@ back_local_join i n b c → s { : s x ( nurl_str_int n ) : s y x ^ ? c y `z` }

@ main → i {
    ( replaced ) ( replaced_in_an_arm T ) ( replaced_literal ) ( replaced_join T )
    ( in_a_struct ) ( in_a_vec ) ( in_a_closure )
    ( nurl_println ( back_literal ) )
    ( nurl_println ( back `a` ) )
    ( nurl_println ( back_block `a` ) )
    ( nurl_println ( back_join `a` T ) )
    ( nurl_println ( back_call `a` ) )
    : ( @ v ) c ( back_closure `a` )
    ( c )
    ( nurl_println ( back_local_join 1 T ) )
    ^ 0
}
