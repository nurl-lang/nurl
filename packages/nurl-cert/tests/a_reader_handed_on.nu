// AGORA-1644: a reader over bytes, a view and numbers alone, taken `inout`.
// `byte` stores only a number into it, so it is read; `back_to` gives it a
// value whole, and `word` and `count` hand it on to that one, so all three
// change it.
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Reader { ( Slice u ) data i pos }

@ byte inout Reader r → i {
    ? >= . r pos ( slice_len [u] . r data ) { ^ -1 } {}
    : i c ( slice_byte . r data . r pos )
    = . r pos + . r pos 1
    ^ c
}

@ back_to inout Reader r i at → v {
    = r @ Reader { . r data at }
}

@ word inout Reader r → i {
    : i start . r pos
    : ~ i n 0
    ~ > ( byte r ) 32 { = n + n 1 }
    ? == n 0 { ( back_to r start ) } {}
    ^ n
}

@ count inout Reader r → i {
    : ~ i all 0
    : ~ i w ( word r )
    ~ > w 0 {
        = all + all w
        = w ( word r )
    }
    ^ all
}

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 65 )
    ( vec_push [u] v # u 32 )
    ( vec_push [u] v # u 66 )
    : ~ Reader r @ Reader { ( slice_from_vec [u] v ) 0 }
    ( nurl_println_int ( count r ) )
    ^ 0
}
