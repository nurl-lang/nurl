// library_handle_lent_in_a_nested_literal_made_the_returned_one_a_lend: `^ @ Cx { @ ?Waker { T w } ( vec_new [u] ) }`, w a parameter: the literal was taken for a lend of w, and its fresh Vec leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1221: a nested literal that lends is copied beside a field of the outer one's own, also where its type may hold a view
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/waker.nu`

: Cs { ( @ i ) f }
: Cx { ? Waker w ( Vec u ) buf }
: Cy { ? Cs w ( Vec u ) buf }

@ mkx Waker w → Cx { ^ @ Cx { @ ?Waker { T w } ( vec_new [u] ) } }

@ mky Cs c → Cy { ^ @ Cy { @ ?Cs { T c } ( vec_new [u] ) } }

@ mkc i k → Cs { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ^ @ Cs { \ → i { ^ ( vec_len [i] v ) } } }

@ main → i {
    : Waker w ( waker_new )
    : ~ Cx x ( mkx w )
    ( vec_push [u] . x buf # u 1 )
    : Cs c ( mkc 3 )
    : ~ Cy y ( mky c )
    ( vec_push [u] . y buf # u 1 )
    : ( @ i ) g . c f
    ( nurl_println_int + ( g ) + ( vec_len [u] . x buf ) ( vec_len [u] . y buf ) )
    ^ 0
}
