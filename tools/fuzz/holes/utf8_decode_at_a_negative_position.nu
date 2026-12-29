// utf8_decode_at_a_negative_position: `( utf8_decode_at b -2 )`, of a buffer and of a string's view: the only
// range test was `pos >= n`, so a negative position read before the
// buffer.
// Closed: one unsigned compare puts a negative position out of range too.
// v0.80.0: accepted; AddressSanitizer reported heap-buffer-overflow.
// map: §3.3d | B | runs-clean | h443 | `( utf8_decode_at b -2 )`, of a buffer and of a string's view: the only range test was `pos >= n`, so a negative position read before the buffer.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/utf8.nu`

@ main → i {
    : String s ( string_from `hello` )
    : Utf8Dec d ( utf8_decode_at ( string_bytes s ) -2 )
    : Utf8Dec e ( utf8_decode_at ( slice_of_str ( string_data s ) ) -40 )
    ^ + . d cp . e cp
}
