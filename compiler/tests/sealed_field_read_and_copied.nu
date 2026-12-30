// sealed_field_read_and_copied.nu — what checked code may do with the fields of a
// `raw` struct: read them, copy them and change the copy, and write through a
// view that an unsafe function of the type hands out (AGORA-2096).
$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

raw : Seal { ( Vec u ) one ( Vec ( Vec u ) ) bufs String name }

unsafe @ seal_new → Seal {
    : ( Vec ( Vec u ) ) bufs ( vec_new [( Vec u )] )
    ( vec_push [( Vec u )] bufs ( vec_zeroed [u] 3 ) )
    ^ @ Seal { ( vec_zeroed [u] 4 ) bufs ( string_from `seal` ) }
}

unsafe @ seal_view Seal q → ( Slice u ) { ^ ( slice_from_vec [u] . q one ) }

@ first ( Slice u ) v → i { ^ # i ( slice_at [u] v 0 ) }

@ main → i {
    : ~ Seal q ( seal_new )
    ( slice_put [u] ( seal_view q ) 0 # u 7 )
    : ( Vec u ) c ( vec_clone [u] . q one )
    ( vec_push [u] c # u 1 )
    : ( Vec u ) d ( slice_to_vec [u] ( slice_from_vec [u] . q one ) )
    ( vec_put [u] d 0 # u 9 )
    : ( Vec u ) all ( vec_new [u] )
    ( vec_extend [u] all . q one )
    : String n ( string_clone . q name )
    ( string_push_str n `ed` )
    : ~ i sum 0
    ~ x . q one { = sum + sum # i x }
    : i got ?? ( vec_get [( Vec u )] . q bufs 0 ) { T w → ( vec_len [u] w ) F → -1 }
    ( nurl_println_int ( first ( slice_from_vec [u] . q one ) ) )
    ( nurl_println_int + * 100 ( vec_len [u] c ) ( first ( slice_from_vec [u] d ) ) )
    ( nurl_println_int + * 100 ( vec_len [u] all ) + * 10 sum got )
    ( nurl_println ( string_data n ) )
    ^ 0
}
