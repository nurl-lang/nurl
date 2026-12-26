// closure_changing_a_vec_of_shares_of_numbers_runs_clean: a closure run on what a Locked holds hands its Vec of shared numbers to an unsafe function.
// map: §7.3 | A3 | runs-clean | - | guard: what a raw function has in hand of a payload of numbers has no buffer to end a view of
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Fd { i fd b sole }

unsafe @ total inout ( Vec ( Rc Fd ) ) v → i {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [( Rc Fd )] v ) { = n + n . ( rc_get [Fd] ( vec_at [( Rc Fd )] v k ) ) fd = k + k 1 }
    ( vec_push [( Rc Fd )] v ( rc_clone [Fd] ( vec_at [( Rc Fd )] v 0 ) ) )
    ^ n
}

@ run ( Rc Fd ) h inout ( Vec ( Rc Fd ) ) v ( @ i inout ( Vec ( Rc Fd ) ) ) f → i { ^ + . ( rc_get [Fd] h ) fd ( f v ) }

@ main → i {
    : ( Rc Fd ) h ( rc_new [Fd] @ Fd { 40 T } )
    : ~ ( Vec ( Rc Fd ) ) v ( vec_new [( Rc Fd )] )
    ( vec_push [( Rc Fd )] v ( rc_clone [Fd] h ) )
    : i n ( run h v \ inout ( Vec ( Rc Fd ) ) w → i { ^ ( total w ) } )
    ( nurl_print `n=` ) ( nurl_println ( nurl_str_int n ) )
    ^ 0
}
