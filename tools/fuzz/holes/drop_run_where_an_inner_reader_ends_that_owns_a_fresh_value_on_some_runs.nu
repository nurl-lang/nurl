// `k` reads `. b h` on every run, so the store hands it the old value. `e`
// reads the field only where `c` does not hold: where it does, `e` owns a
// value of its own, ends with its block and runs `drop` there, which clears
// the payload `sl` views through another share.
// map: §2.14, §7.6 | A2 | rejected | - | a later reader of a replaced field goes on owning what it owned on some runs
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: H { ( Rc ( Vec u ) ) a }
: Box { H h i n }

% Drop H {
    @ drop H h → v {
        ( vec_clear [u] ( rc_get [( Vec u )] . h a ) )
        ( vec_shrink_to_fit [u] ( rc_get [( Vec u )] . h a ) )
    }
}

@ mk → H {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v 7 )
    ^ @ H { ( rc_new [( Vec u )] v ) }
}

@ f b c → i {
    : ~ Box b @ Box { ( mk ) 1 }
    : H o ( mk )
    : ( Rc ( Vec u ) ) r2 ( rc_clone [( Vec u )] . o a )
    : ( Slice u ) sl ( slice_from_vec [u] ( rc_get [( Vec u )] r2 ) )
    : H k . b h
    : ~ i n 0
    {
        : H e ? c @ H { ( rc_clone [( Vec u )] . o a ) } . b h
        = . b h ( mk )
        = n 1
    }
    ^ + n # i ( slice_at [u] sl 0 )
}

@ main → i {
    ( nurl_println_int + ( f F ) ( f T ) )
    ^ 0
}
