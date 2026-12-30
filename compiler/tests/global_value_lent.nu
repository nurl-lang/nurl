// global_value_lent.nu — what unsafe code may do with a global whose value cannot
// be copied: read it, name it and lend it to a call. It is released once, at the
// next assignment; a local of the same name is a value of its own, and a Vec is
// copied (AGORA-2098).
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`

: Dev { i id }

@ Dev_drop sink Dev d → v { ( nurl_println_int + 900 . d id ) }

: ~ Dev g_dev 0

: ~ ( Vec i ) g_list 0

@ id_of Dev d → i { ^ . d id }

unsafe @ start → v { = g_dev @ Dev { 7 } = g_list ( vec_zeroed [i] 3 ) }

unsafe @ again → v { = g_dev @ Dev { 8 } }

unsafe @ lent → i { ^ ( id_of g_dev ) }

unsafe @ lent_by_an_arm b c → i { ^ ( id_of ? c g_dev @ Dev { 4 } ) }

unsafe @ lent_by_a_case ? i c → i { ^ ( id_of ?? c { T _n → g_dev F → @ Dev { 5 } } ) }

unsafe @ lent_by_a_block → i { ^ ( id_of { g_dev } ) }

unsafe @ named → i {
    : Dev d g_dev
    ^ . d id
}

unsafe @ list → ( Vec i ) { ^ g_list }

@ own → Dev {
    : Dev g_dev @ Dev { 3 }
    ^ g_dev
}

@ main → i {
    ( start )
    ( nurl_println_int + ( lent ) ( named ) )
    ( nurl_println_int + ( lent_by_an_arm T ) ( lent_by_a_block ) )
    ( nurl_println_int ( lent_by_an_arm F ) )
    ( nurl_println_int ( lent_by_a_case @ ?i { T 1 } ) )
    : ( Vec i ) a ( list )
    ( vec_push [i] a 1 )
    ( nurl_println_int + * 10 ( vec_len [i] a ) ( vec_len [i] ( list ) ) )
    : Dev mine ( own )
    ( again )
    ( nurl_println_int + ( lent ) . mine id )
    ^ 0
}
