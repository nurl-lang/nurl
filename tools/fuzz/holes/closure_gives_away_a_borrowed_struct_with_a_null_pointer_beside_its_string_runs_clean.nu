// closure_gives_away_a_borrowed_struct_with_a_null_pointer_beside_its_string_runs_clean: `: P { *i p String text }`, `p` null; `: ~ P m ( vec_at xs 0 )  : k \ → v { ( eat m ) = m ( mk ) }`, run twice
// Guard: whether `m`'s value is gone is read off the String, not off the first pointer of the struct.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: a value the binding only borrows is copied, however it looks
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { * i p String text }

unsafe @ mk → P { ^ @ P { # *i 0 ( string_from `a string long enough for the heap` ) } }

@ eat sink P a → v { ( nurl_println ( string_data . a text ) ) }

@ main → i {
    : ( Vec P ) xs ( vec_new [P] )
    ( vec_push [P] xs ( mk ) )
    : ~ P m ( vec_at [P] xs 0 )
    : ( @ v ) k \ → v { ( eat m ) = m ( mk ) }
    ( k )
    ( k )
    ^ 0
}
