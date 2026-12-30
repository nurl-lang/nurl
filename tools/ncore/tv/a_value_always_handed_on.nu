// (AGORA-2130) A binding whose value always moves out has no drop flag. Where a call after it may
// panic it is in the panic journal, as one that is always owned.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

@ room i n → i { ? > n 5 { ( panic `no room` ) } {} ^ n }

@ built i n → ( Vec i ) {
    : ( Vec i ) out ( vec_with_cap [i] 4 )
    ( vec_push [i] out ( room n ) )
    ( vec_push [i] out ( room + n 1 ) )
    ^ out
}

@ main → i {
    ?? ( recover \ → v {
        ( nurl_println_int ( vec_len [i] ( built 1 ) ) )
        ( nurl_println_int ( vec_len [i] ( built 5 ) ) )
    } ) { T u → {} F e → { ( nurl_println `stopped` ) } }
    ^ 0
}
