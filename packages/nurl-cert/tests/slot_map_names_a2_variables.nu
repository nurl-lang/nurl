// (AGORA-1127) Drops.lean's slot map names A2's variables as Program.lean
// numbers them: main's `w` and `u` are core variables 1 and 5, and A2
// variables 2 and 6 (a local is its core id + 1 past the result slot), and
// a slot tied to no variable gets a number past main's `nvars`, which no
// temporary of the term has.

$ `stdlib/core/vec.nu`

@ mk → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ^ v
}

@ main → i {
    : ( Vec i ) w ( mk )
    : ~ i n ( vec_len [i] w )
    ? > n 0 {
        : ( Vec i ) u ( vec_new [i] )
        ( vec_push [i] u n )
        = n + n ( vec_len [i] u )
    } {}
    ^ n
}
