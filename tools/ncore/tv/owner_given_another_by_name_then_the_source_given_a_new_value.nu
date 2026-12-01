$ `stdlib/core/vec.nu`

// (AGORA-1106) `= o other` hands other's value to o (its flag copied over,
// other's cleared: a clear deferred to a load still to come in the block),
// then `= other …` gives other a new value before that load: the clear
// lands first, and the new value is other's own.

@ main → i {
    : ~ ( Vec i ) other ( vec_new [i] )
    ( vec_push [i] other 1 ) ( vec_push [i] other 2 )
    : ~ ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o 7 )
    = o other
    = other ( vec_new [i] )
    ( vec_push [i] other 3 )
    ( nurl_println_int ( vec_at [i] o 1 ) )
    ^ 0
}
