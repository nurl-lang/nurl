// AGORA-1644: `g_raw` holds a value with a raw pointer in it, so what makes it
// has no term, nor has what reads it: its place among the globals is a hole.
// `g_count`, made before it, is one as any other, and what reads that is
// checked.
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

: Raw { * u at i n }

unsafe @ raw_blank → ( Locked Raw ) { ^ ( locked_new [Raw] @ Raw { # *u 0 0 } ) }

@ count_blank → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_count ( count_blank )
: ( Locked Raw ) g_raw ( raw_blank )

@ raw_n → i { ^ ( locked_apply [Raw i] g_raw \ inout Raw r → i { ^ . r n } ) }

@ bump i by → i { ^ ( locked_apply [i i] g_count \ inout i c → i { = c + c by ^ c } ) }

@ total ( Vec i ) v → i {
    : ~ i sum 0
    ~ x v { = sum + sum x }
    ^ sum
}

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ( nurl_println_int + + ( total v ) ( bump 2 ) ( raw_n ) )
    ^ 0
}
