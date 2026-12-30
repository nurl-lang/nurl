// text_read_and_copied.nu — what checked code may do with a Slice of a text: read
// it, hand it on to readers and append it, and change a copy. A Slice of a Vec is
// written as before, by the functions that change it, too (AGORA-2111).
$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/otlp_wire.nu`

@ sum ( Slice u ) v → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k . v len { = n + n ( slice_byte v k ) = k + k 1 }
    ^ n
}

@ capital ( Slice u ) v → v { ( slice_put [u] v 0 # u - ( slice_byte v 0 ) 32 ) }

@ one_of b first ( Vec u ) a ( Vec u ) b → ( Slice u ) { ^ ? first ( slice_from_vec [u] a ) ( slice_from_vec [u] b ) }

@ show ( Vec u ) v → v { ( nurl_println ( string_data ( string_from_slice ( slice_from_vec [u] v ) 0 ( vec_len [u] v ) ) ) ) }

@ main → i {
    : ( Slice u ) text ( slice_of_str `hello` )
    ( nurl_println_int ( sum text ) )
    : ( Vec u ) copy ( slice_to_vec [u] text )
    ( capital ( slice_from_vec [u] copy ) )
    ( show copy )
    : ( Vec u ) other ( slice_to_vec [u] ( slice_of_str `world` ) )
    ( capital ( one_of F copy other ) )
    ( show other )
    : ( Vec u ) wire ( vec_new [u] )
    ( otlp_push_bytes wire 10 text )
    ( nurl_println_int ( vec_len [u] wire ) )
    ^ 0
}
