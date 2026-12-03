// recover_capture_views_itself_across_an_unwind_then_cleared_before_its_exit: a `recover` body makes a captured struct view its own element, calls what may panic, and clears the view before its normal exit; the caller then releases the element and reads the view
// AGORA-1121: a part of a capture viewing another part of it where the body may unwind is a store the summary carries (g_s_unw_stores), as a normal exit's: the closure leaves its capture holding a view on the panic's way out, and that is refused.
// map: §7.2 | A2 | rejected | - | a recover body's capture views itself across an unwind, cleared before the normal exit
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: S {
    ( Vec String ) items
    ( Vec s ) views
}

@ maybe i k → v { ? > k 100 { ( panic `boom` ) } {} }

@ main → i {
    : ~ S u @ S { ( vec_new [String] ) ( vec_new [s] ) }
    ( vec_push [String] . u items ( string_from `an element string long enough for the heap` ) )
    : !v PanicInfo r ( recover \ → v {
        ( vec_push [s] . u views ( string_data ( vec_at [String] . u items 0 ) ) )
        ( maybe 200 )
        ( vec_clear [s] . u views )
    } )
    ?? r { T _ → {} F p → { ( panic_info_free p ) } }
    ( vec_clear [String] . u items )
    ( nurl_println ( vec_at [s] . u views 0 ) )
    ^ 0
}
