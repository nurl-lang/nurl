// A `: ~` cursor over a local owner handed to a function that grows it
// (AGORA-1009): the cursor shares the owner's handle, so the call is the
// owner handed on, and the owner sees the growth.
$ `stdlib/core/vec.nu`

@ grow ( Vec i ) v → v { ( vec_push [i] v 2 ) }

@ main → i {
    : ~ ( Vec i ) u ( vec_new [i] )
    ( vec_push [i] u 1 )
    : ~ ( Vec i ) cur u
    ( grow cur )
    ( nurl_println_int ( vec_len [i] u ) )
    ^ 0
}
