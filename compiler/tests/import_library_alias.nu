// import_library_alias.nu — a module of the standard library keeps its own
// names under an alias (`x::Rc` is `Rc`): a global set at start may be a
// `( th::Locked i )`, a file may import plainly what another one aliased, an
// alias may be the name of the library's type, and one alias may stand for a
// library module, a module of the program's, and one that has the names of
// another alias (AGORA-1606).

$ `stdlib/std/thread.nu` th
$ `stdlib/std/rc.nu` x
$ `compiler/tests/import_library_alias_mod.nu` x
$ `compiler/tests/alias_rewrite_types_mod.nu` m
$ `compiler/tests/alias_rewrite_types_mod.nu` x
$ `stdlib/std/rc.nu`
$ `stdlib/std/arc.nu` Arc

: ( th::Locked i ) g_n ( make )

@ make → ( th::Locked i ) { ^ ( th::locked_new [i] 4 ) }

@ twice [A] ( x::Rc A ) r → ( Rc A ) { ^ ( x::rc_clone [A] r ) }

@ main → i {
    : x::Bag b ( x::rc_mine 5 )
    : ( Rc i ) c ( twice [i] . b r )
    : ( Arc::Arc i ) a ( Arc::arc_new [i] 6 )
    ( nurl_println_int ( th::locked_get [i] g_n ) )
    ( nurl_println_int ( rc_get [i] c ) )
    ( nurl_println_int ( x::rc_strong [i] c ) )
    ( nurl_println_int ( Arc::arc_get [i] a ) )
    : x::Point p ( x::make_point 7 8 )
    : m::Point q p
    ( nurl_println_int . q x )
    ^ 0
}
