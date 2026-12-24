// own_type_named_box.nu — a program's own generic called `Box` is a type
// like any other: it is no core/box.nu Box, whose drop is its payload's.

$ `stdlib/core/vec.nu`
$ `stdlib/std/fiber_local.nu`
$ `stdlib/std/panic.nu`

: Box [A] { A x }

// A destructor that panics leaves the elements after it dropped too.
% Drop ( Box i ) {
    @ drop ( Box i ) b → v {
        ( nurl_print `drop ` )
        ( nurl_println_int . b x )
        ? == . b x 2 { ( nurl_panic `in a destructor` ) } {}
    }
}

@ three → v {
    : ( Vec ( Box i ) ) v ( vec_new [( Box i )] )
    ( vec_push [( Box i )] v @ ( Box i ) { 1 } )
    ( vec_push [( Box i )] v @ ( Box i ) { 2 } )
    ( vec_push [( Box i )] v @ ( Box i ) { 3 } )
}

// …and what a struct of one holds is seen past the payload.
: Pair [A] { A x ( Box i ) y }

@ main → i {
    ?? ( recover \ → v { ( three ) } ) { T _ → { ( nurl_println `done` ) } F _ → { ( nurl_println `caught` ) } }
    ( nurl_println ? ( mem_drop_runs_code [( Box i )] ) `runs code` `runs none` )
    ( nurl_println ? ( mem_drop_runs_code [( Pair i )] ) `runs code` `runs none` )
    ( nurl_println ? ( mem_drop_runs_code [( Box b )] ) `runs code` `runs none` )
    ^ 0
}
