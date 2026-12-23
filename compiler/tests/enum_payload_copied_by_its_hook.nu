// enum_payload_copied_by_its_hook.nu — an enum's copy copies a library handle
// in its payload with the handle's own `X_clone`, not byte by byte: this one
// marks its copy with one more element. The original keeps what it had, and
// each is dropped by the handle's own `X_drop`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tally [T] { ( Vec T ) items }

@ tally_new [T] → ( Tally T ) { ^ @ ( Tally T ) { ( vec_new [T] ) } }

@ tally_len [T] ( Tally T ) t → i { ^ ( vec_len [T] . t items ) }

@ Tally_drop [T] sink ( Tally T ) t → v {
    ( nurl_print `drop ` )
    ( nurl_println_int ( vec_len [T] . t items ) )
}

@ Tally_clone [T] ( Tally T ) t → ( Tally T ) {
    : ( Vec T ) items ( vec_new [T] )
    : ~ i k + ( vec_len [T] . t items ) 1
    ~ > k 0 {
        ( vec_push [T] items # T k )
        = k - k 1
    }
    ^ @ ( Tally T ) { items }
}

: | Val { Num i List ( Tally i ) }

@ size Val v → i { ^ ?? v { Num n → n List t → ( tally_len [i] t ) } }

@ main → i {
    : Val a @ Val { List ( tally_new [i] ) }
    : Val b ( mem_dup a )
    : ( Vec Val ) all ( vec_new [Val] )
    ( vec_push [Val] all ( mem_dup b ) )
    ( nurl_println_int ( size a ) )
    ( nurl_println_int ( size b ) )
    ( nurl_println_int ( size ( vec_at [Val] all 0 ) ) )
    ^ 0
}
