// default_made_by_a_closure_refused: a struct with a closure, out of an option or else made by the caller's closure: only the first is known
// map: §2.11 | A2 | rejected | - | AGORA-2270: a struct with a closure, out of an option or else made by the caller's closure: only the first is known
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

: Hc { ( @ v ( Vec i ) ) f i n }

@ may b c sink Hc x → ?Hc { ? c { ^ @ ?Hc { T x } } {} ^ @ ?Hc { F } }

@ orelse sink ? Hc o ( @ Hc ) f → Hc { ?? o { T x → { ^ x } F → { ^ ( f ) } } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ?Hc o ( may F @ Hc { \ ( Vec i ) p → v {} 1 } )
    : ( Slice i ) w ( slice_from_vec [i] v )
    { : Hc z9 ( orelse o \ → Hc { ^ @ Hc { \ ( Vec i ) p → v { ( grow p ) } 1 } } ) : ( @ v ( Vec i ) ) g . z9 f ( g v ) }
    ( nurl_println_int ( first w ) )
    ^ 0
}
