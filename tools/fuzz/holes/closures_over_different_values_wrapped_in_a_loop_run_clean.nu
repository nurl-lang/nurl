// closures_over_different_values_wrapped_in_a_loop_run_clean: one closure grows a Vec and another reads a view of a different one, both wrapped round after round, as middleware is
// What closures of different bodies captured was held at one place, by number alone, once the chain was eight deep.
// map: §2.10 | A2 | runs-clean | - | AGORA-2254: one closure grows a Vec and another reads a view of a different one, both wrapped round after round, as middleware is
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ logs ( Vec i ) l → ( @ i ) { ^ \ → i { ( vec_push [i] l 1 ) ^ 0 } }

@ reads ( Slice i ) s → ( @ i ) { ^ \ → i { ^ ( first s ) } }

@ both sink ( @ i ) a sink ( @ i ) b → ( @ i ) { ^ \ → i { : i x ( a ) ^ + x ( b ) } }

@ next i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ five sink ( @ i ) b → ( @ i ) { ^ ( next 1 ( next 2 ( next 3 ( next 4 ( next 5 b ) ) ) ) ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Vec i ) tab ( vec_new [i] )
    ( vec_push [i] tab 5 )
    : ( Slice i ) ts ( slice_from_vec [i] tab )
    : ~ ( @ i ) g ( five ( both ( logs v ) ( reads ts ) ) )
    : ~ i k 0
    ~ < k 12 { = g ( next k g ) = k + k 1 }
    ( nurl_println_int + ( g ) ( g ) )
    ( nurl_println_int ( vec_len [i] v ) )
    ^ 0
}
