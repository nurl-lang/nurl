// (AGORA-2206) A value put in a new block with one owner, whose address is the handle: Arc and Rc.
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/rc.nu`

: Note { String text i n }

@ main → i {
    : ( Arc Note ) a ( arc_new [Note] @ Note { ( string_from `b` ) 2 } )
    : ( Rc Note ) r ( rc_new [Note] @ Note { ( string_from `c` ) 3 } )
    ( nurl_println_int + ( arc_strong [Note] a ) ( rc_strong [Note] r ) )
    ^ 0
}
