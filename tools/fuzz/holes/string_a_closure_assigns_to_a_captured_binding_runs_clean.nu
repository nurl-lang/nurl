// map: §7.6 | A2 | runs-clean | - | AGORA-1511: `: ~ s zz `txt`  : r \ → v { = zz `other` }`: the literal's address was stored and freed by the binding
$ `stdlib/std/panic.nu`

@ each ( @ v s ) f → v { ( f `one` ) ( f ( nurl_str_int 22 ) ) }

@ main → i {
    : ~ s a `txt`
    : r \ → v { = a `other` }
    ( r )
    ( r )
    ( nurl_println a )
    : ~ s b `txt`
    : q \ b c → v { ? c { = b `yes` } { = b ( nurl_str_cat `n` `o` ) } }
    ( q T )
    ( q F )
    = b ( nurl_str_cat b b )
    ( nurl_println b )
    : ~ s c ( nurl_str_cat `a` `b` )
    : n \ → v { : m \ → v { = c ( nurl_str_cat c `!` ) } ( m ) ( m ) = c ? > ( nurl_str_len c ) 3 c `short` }
    ( n )
    ( nurl_println c )
    : ~ s d ``
    ( each \ s x → v { = d ( nurl_str_cat d x ) } )
    ( nurl_println d )
    : ~ s e `txt`
    : pr ( recover \ → v { = e `in` = e ( nurl_str_cat e `side` ) ( nurl_panic `boom` ) } )
    ( nurl_println e )
    ^ 0
}
