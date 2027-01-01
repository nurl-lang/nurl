// AGORA-2250: the slice is held to the text it was made of: read after the
// text got another value, no certificate.
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ~ String t ( string_from `ab` )
    : ( Slice u ) x ( slice_of_str ( string_data t ) )
    = t ( string_from `cd` )
    ^ - ( slice_len [u] x ) 2
}
