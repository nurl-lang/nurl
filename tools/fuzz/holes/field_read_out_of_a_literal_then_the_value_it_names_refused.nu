// field_read_out_of_a_literal_then_the_value_it_names_refused: `( string_len . @ S { s 1 } t )`, then `( string_len s )`: nothing but a String, a literal and a field. The literal was released at the read, with `s` in it (in v0.106.0 too).
// Closed: a literal read where it stands, by a field or matched, has taken what it names, as one bound to a name has.
// Beside AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a String named in a literal that a field is read out of, read after it: the literal released it
$ `stdlib/core/string.nu`

: S { String t i z }

@ main → i {
    : String s ( string_from `a text long enough for the heap` )
    : i q ( string_len . @ S { s 1 } t )
    ^ - + q ( string_len s ) 62
}
