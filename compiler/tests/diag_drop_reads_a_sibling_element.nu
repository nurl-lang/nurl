// An element's destructor reads a view of another element of the same Vec (AGORA-1665).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: L { String buf s v }

% Drop L { @ drop sink L x → v { ( nurl_println . x v ) } }

@ mk i n → L { : String b ( string_from `a buffer on the heap ` ) ( string_push_int b n ) : s p ( string_data b ) ^ @ L { b p } }

@ main → i {
    : ( Vec L ) t ( vec_new [L] )
    ( vec_push [L] t ( mk 1 ) )
    : s w . ( vec_at [L] t 0 ) v
    ( vec_push [L] t @ L { ( string_from `another` ) w } )
    ^ 0
}
