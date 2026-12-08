// (AGORA-1127) An assumed function's stub has no variables (`nvars := 0`):
// Drops.lean's map for `g` gives each of its slots a number of its own, past
// none, and `main`'s names its variables as Program.lean does.

$ `stdlib/core/vec.nu`

unsafe @ g → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ^ ( vec_len [i] v )
}

@ main → i {
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w ( g ) )
    ^ ( vec_len [i] w )
}
