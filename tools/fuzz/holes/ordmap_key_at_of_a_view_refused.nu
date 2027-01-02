// ordmap_key_at_of_a_view_refused: a key of an OrdMap is a view
// map: §2.11 | A2 | rejected | - | AGORA-2270: a key of an OrdMap is a view
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/ordmap.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec i ) u ( mk 8 )
    : ( OrdMap ( Slice i ) i ) c ( ordmap_new [( Slice i ) i] ) : ?i q ( ordmap_set [( Slice i ) i] c ( slice_from_vec [i] v ) 1 \ ( Slice i ) a ( Slice i ) b → i { ^ 0 } ) : ?( Slice i ) d ( ordmap_key_at [( Slice i ) i] c 0 )
    = v ( mk 9 )
    : i y ?? d { T x → ( first x ) F → 0 }
    ( nurl_println_int y )
    ^ 0
}
