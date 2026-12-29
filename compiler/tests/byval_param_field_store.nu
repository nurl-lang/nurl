// byval_param_field_store.nu — a struct parameter arrives by value: a store
// into one of its fields is the callee's own business as long as something
// reads it again. (One nothing reads is an error: diag_lost_field_store.)

$ `stdlib/core/vec.nu`

: Client { i seq ( Vec i ) log }

// Read back in the function: the caller's `seq` stays as it was.
@ bump Client c → i {
    = . c seq + . c seq 1
    ^ . c seq
}

// The changed copy is the return value.
@ bump_returning Client c → Client {
    = . c seq + . c seq 1
    ^ c
}

// A Vec field shares its control block with the caller's.
@ record Client c i v → v {
    ( vec_push [i] . c log v )
}

@ main → i {
    : ~ Client c @ Client { 0 ( vec_new [i] ) }
    ( bump c )
    ( bump c )
    ( record c 7 )
    = c ( bump_returning c )
    ( nurl_print `seq=` ) ( nurl_print ( nurl_str_int . c seq ) ) ( nurl_print `\n` )
    ( nurl_print `log=` ) ( nurl_print ( nurl_str_int ( vec_len [i] . c log ) ) ) ( nurl_print `\n` )
    ( vec_free [i] . c log )
    ^ 0
}
