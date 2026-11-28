// A `: ~` cursor over a local owner, stored by value twice (AGORA-1009):
// the first literal takes the owner through the cursor, and the second
// gets a copy of what the first one holds, read from its holder's field.
$ `stdlib/core/vec.nu`

: H { ( Vec i ) items i n }

@ main → i {
    : ~ ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 1 )
    : ~ ( Vec i ) cur t
    : ~ H q @ H { cur 0 }
    : ~ H q2 @ H { cur 1 }
    ( nurl_println_int + ( vec_len [i] . q items ) ( vec_len [i] . q2 items ) )
    ^ 0
}
