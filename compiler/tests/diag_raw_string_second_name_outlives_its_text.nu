// diag_raw_string_second_name_outlives_its_text.nu — a `: ~ s` born from a
// literal owns a copy of its text, and a `sink s` parameter owns what it was
// handed: another name of either is a view, which ends when the text is
// replaced. Handed back, it takes the text along
// (raw_string_second_name_handed_back.nu); a closure that captured the text
// does not. (AGORA-1771)

$ `stdlib/core/vec.nu`

: Q { s t }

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

@ back_closure sink s x → ( @ v ) { ^ \ → v { ( nurl_println x ) } }

@ main → i {
    ( replaced ) ( replaced_in_an_arm T ) ( replaced_literal ) ( replaced_join T )
    ( in_a_struct ) ( in_a_vec ) ( in_a_closure )
    : ( @ v ) c ( back_closure `a` )
    ( c )
    ^ 0
}
