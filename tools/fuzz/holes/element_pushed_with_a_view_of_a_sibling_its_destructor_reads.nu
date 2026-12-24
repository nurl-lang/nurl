// element_pushed_with_a_view_of_a_sibling_its_destructor_reads: a Vec releases its elements in order, so the second one's destructor read a view of the first, released before it: use after free (AGORA-1665).
// Closed: refused where the element is stored (self_views_order).
// map: §2.14 | A2 | rejected | - | an element whose destructor reads a view of a sibling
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
