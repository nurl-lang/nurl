// A protobuf reader (a struct that owns nothing: a slice of the bytes and
// numbers), the payload of a result matched out, handed `inout` to a
// function that gives it a new value whole - a copy of itself moved on -
// and read again in a loop: the new value is written in the reader's own
// slot and releases nothing, so the bytes it views are untouched and the
// reader still views them (AGORA-1340). Before, the replace was applied to
// the bytes the reader points into, and its view of them ended.
$ `stdlib/ext/protobuf.nu`

@ step inout ProtoReader r → !ProtoTag ProtoError {
    : ~ ProtoReader next r
    : u64 bits \ ( proto_read_uint64 next )
    = r next
    ^ @ !ProtoTag ProtoError { T @ ProtoTag { # i bits 0 } }
}

@ main → i {
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b # u 8 )
    ( vec_push [u] b # u 3 )
    : ~ ProtoReader r ?? ( proto_reader b ) { T x → x F _ → { ^ 1 } }
    : ~ i n 0
    ~ ( proto_more r ) {
        ?? ( step r ) { T t → { = n + n . t number } F _ → { ^ 2 } }
    }
    ( nurl_println_int n )
    ^ 0
}
