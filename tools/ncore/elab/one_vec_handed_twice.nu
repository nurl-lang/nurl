$ `stdlib/core/vec.nu`

@ copy ( Vec u ) to i k ( Vec u ) from i j → v {
    : ~ i x 0
    ~ < x 4 { ( vec_put [u] to + k x ( vec_at [u] from + j x ) ) = x + x 1 }
}

@ shift ( Vec u ) v → v { ( copy v 4 v 0 ) }

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v # u 7 )
    ~ < ( vec_len [u] v ) 8 { ( vec_push [u] v # u 1 ) }
    ( shift v )
    : ~ i t 0
    ~ x v { ? == # i x 7 { = t + t 1 } {} }
    ^ - t 2
}
