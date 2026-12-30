$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Held { ( Slice u ) text }

@ held s t → Held { ^ @ Held { ( slice_of_str t ) } }

@ main → i {
    : ( Vec Held ) all ( vec_new [Held] )
    : ~ i k 0
    ~ < k 40 { ( vec_push [Held] all ( held ? == % k 2 0 `abc` `def` ) ) = k + k 1 }
    : Held h ( vec_at [Held] all 7 )
    ( slice_put [u] . h text 0 # u 65 )
    ( nurl_println_int # i ( slice_at [u] . ( vec_at [Held] all 9 ) text 0 ) )
    ^ 0
}
