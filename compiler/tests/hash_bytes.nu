// hash_bytes at every length from none to 70 bytes, on views that begin at odd
// places: the golden's numbers were worked out by a Python program, so they
// are the same on every machine. hash_string is the same of a text.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

@ main → i {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k 80 { ( vec_push [u] v # u & + * k 37 200 255 ) = k + k 1 }
    : ( Slice u ) all ( slice_from_vec [u] v )
    : ~ i n 0
    ~ < n 71 {
        ( nurl_println_int ( hash_bytes ( slice_window [u] all % n 8 n ) ) )
        = n + n 1
    }
    ( nurl_println ? == ( hash_string `some text` ) ( hash_bytes ( slice_of_str `some text` ) ) `same` `differs` )
    ^ 0
}
