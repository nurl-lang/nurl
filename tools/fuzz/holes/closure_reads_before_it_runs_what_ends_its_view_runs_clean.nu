// closure_reads_before_it_runs_what_ends_its_view_runs_clean: a closure compares a token that it views and then runs its caller's closure, as a handler with authentication does; one runs a reader, and then one that grows what that views
// A run ends what a closure views, and nothing reads that after it.
// map: §2.11 | A2 | runs-clean | - | AGORA-2254: a closure compares a token that it views and then runs its caller's closure, as a handler with authentication does; one runs a reader, and then one that grows what that views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ with_token ( @ i i ) inner ( Slice i ) token → ( @ i i ) { ^ \ i q → i { ? != q ( first token ) { ^ -1 } {} ^ ( inner q ) } }

@ serve ( @ i i ) inner i q → i {
    : ( Vec i ) tok ( vec_new [i] )
    ( vec_push [i] tok 7 )
    : ( @ i i ) h \ i r → i {
        ? == ( vec_len [i] tok ) 0 { ^ ( inner r ) } {}
        : ( @ i i ) authed ( with_token \ i x → i { ^ ( inner x ) } ( slice_from_vec [i] tok ) )
        : i got ( authed r )
        ^ + got 1
    }
    ^ + ( h q ) ( h 8 )
}

@ main → i {
    : ( Vec i ) log ( vec_new [i] )
    ( nurl_println_int ( serve \ i x → i { ( vec_push [i] log x ) ^ ( vec_len [i] log ) } 7 ) )
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ i ) read \ → i { ^ ( first w ) }
    : ( @ i ) grow \ → i { ( vec_push [i] v 1 ) ^ 0 }
    : ( @ i ) both \ → i { : i x ( read ) ^ + x ( grow ) }
    ( nurl_println_int ( both ) )
    ^ 0
}
