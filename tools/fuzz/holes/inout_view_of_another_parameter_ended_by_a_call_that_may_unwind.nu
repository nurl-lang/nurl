// inout_view_of_another_parameter_ended_by_a_call_that_may_unwind: an `inout` struct holds a view of an `inout` String; a callee grows the String (the view ends) and may then panic, before the struct is reset on the normal path
// AGORA-1121 (CodeRabbit on github#2569): the call itself ends the view, then may unwind: the `recover` caller would read the old buffer. Asked after the call too; main's engine accepted it.
// map: §7.2 | A2 | rejected | - | an inout struct's view of another parameter, ended by a call that may unwind
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: R {
    ( Vec s ) views
}
// grows its argument, then may panic
@ grow_then_maybe inout String a i k → v {
    ( string_push_str a ` and a long tail that grows the buffer several times over and over` )
    ? > k 100 { ( panic `boom` ) } {}
}
// `r` views `a`; the call ends that view and may unwind before `r` is reset
@ fill inout R r inout String a i k → v {
    ( vec_push [s] . r views ( string_data a ) )
    ( grow_then_maybe a k )
    = . r views ( vec_new [s] )
}

@ main → i {
    : ~ R r @ R { ( vec_new [s] ) }
    : ~ String a ( string_from `short` )
    : !v PanicInfo p ( recover \ → v { ( fill r a 200 ) } )
    ?? p { T _ → {} F e → { ( panic_info_free e ) } }
    ^ 0
}
