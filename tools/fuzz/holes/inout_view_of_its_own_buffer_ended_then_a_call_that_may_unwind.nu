// inout_view_of_its_own_buffer_ended_then_a_call_that_may_unwind: an `inout` struct stores a view of its own buffer, the buffer grows (the view ends), then a call that may panic, and the view is dropped only on the normal path
// AGORA-1121 (CodeRabbit on github#2569): an unwind point is a way out to a `recover` caller, so storage the caller holds may not carry a view of a parameter's value that ended in the frame there, as at a normal exit; the `recover` caller would read the old buffer.
// map: §7.2 | A2 | rejected | - | an inout struct holds an ended view of its own buffer across a call that may unwind
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: R {
    String buf
    ( Vec s ) views
}

@ maybe i k → v { ? > k 100 { ( panic `boom` ) } {} }
// a view of its own buffer, the buffer grown (the view ends), then a call
// that may unwind before the view is dropped on the normal path
@ fill inout R r i k → v {
    ( vec_push [s] . r views ( string_data . r buf ) )
    ( string_push_str . r buf `a long tail that grows the buffer several times over and over and over` )
    ( maybe k )
    = . r views ( vec_new [s] )
}

@ main → i {
    : ~ R r @ R { ( string_from `short` ) ( vec_new [s] ) }
    : !v PanicInfo p ( recover \ → v { ( fill r 200 ) } )
    ?? p { T _ → {} F e → { ( panic_info_free e ) } }
    ( nurl_println ( vec_at [s] . r views 0 ) )
    ^ 0
}
