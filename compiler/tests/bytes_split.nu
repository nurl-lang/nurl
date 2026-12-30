// bytes_split.nu — the pieces of a text between the bytes `c`, as views: against
// string_split for texts of every length up to 200 with separators near and far.

$ `stdlib/core/io.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/core/string.nu`

@ main → i {
    // (one byte in `every` is a separator)
    : ~ i bad 0
    : ~ u64 x 7
    : ~ i n 0
    ~ < n 201 {
        : ~ i every 1
        ~ < every 40 {
            : String t ( string_new )
            : ~ i k 0
            ~ < k n {
                = x + * x 6364136223846793005 1442695040888963407
                ( string_push_char t ? == 0 # i % >> x 33 # u64 every 44 + 97 # i % >> x 40 26 )
                = k + k 1
            }
            : ( Vec String ) want ( string_split t `,` )
            : ( Vec ( Slice u ) ) got ( bytes_split ( string_bytes t ) 44 )
            ? != ( vec_len [String] want ) ( vec_len [( Slice u )] got ) { = bad + bad 1 } {
                = k 0
                ~ < k ( vec_len [String] want ) {
                    ? ( slice_bytes_eq ( string_bytes ( vec_at [String] want k ) ) ( vec_at [( Slice u )] got k ) ) {} { = bad + bad 1 }
                    = k + k 1
                }
            }
            = every + + every >> every 1 1
        }
        = n + n 1
    }
    ( nurl_println_int bad )
    ( nurl_println_int ( vec_len [( Slice u )] ( bytes_split ( slice_empty [u] ) 10 ) ) )
    // A text of NULs split at them.
    ( nurl_println_int ( vec_len [( Slice u )] ( bytes_split ( slice_from_vec [u] ( vec_zeroed [u] 70 ) ) 0 ) ) )
    ^ 0
}
