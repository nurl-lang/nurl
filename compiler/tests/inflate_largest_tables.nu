// inflate_largest_tables.nu — a stream whose distances' code needs nearly as much of
// a table as any can: 1,064 entries behind ten bits, of the 1,074 that 32 codes
// of up to 15 bits come to at the most. It says `aaaaaaaaaa`. There was room for
// 1,048, and reading it panicked.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/deflate.nu`

@ digit i c → i { ^ ? > c 57 - c 87 - c 48 }

@ add ( Vec u ) to s hex → v {
    : ( Slice u ) h ( slice_of_str hex )
    : ~ i k 0
    ~ < k ( slice_len [u] h ) {
        ( vec_push [u] to # u | << ( digit ( slice_byte h k ) ) 4 ( digit ( slice_byte h + k 1 ) ) )
        = k + k 2
    }
}

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    ( add z `0dfd019024499224490200000000000000000000000000000000000000000000` )
    ( add z `0000000000000000000000000000000000000000000000000000020000000000` )
    ( add z `0000000000000000000000000000000000000000000000000000000000000000` )
    ( add z `0000000000000000000000000000000000000000000000000000000000000000` )
    ( add z `0000000000000000001011318ba89ab94744f6eceeeeeeeefdc3dc00` )
    ?? ( inflate z ) {
        T b → { ( nurl_println_int ( vec_len [u] b ) ) ( nurl_println ( string_data ( string_from_slice ( slice_from_vec [u] b ) 0 ( vec_len [u] b ) ) ) ) }
        F e → { ( nurl_println ( deflate_err_name e ) ) }
    }
    ^ 0
}
