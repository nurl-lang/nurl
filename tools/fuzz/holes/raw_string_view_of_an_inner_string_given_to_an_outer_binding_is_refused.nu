// raw_string_view_of_an_inner_string_given_to_an_outer_binding_is_refused: `: ~ s g x  { : String l ( mk ) : s r ( string_data l ) = g r }  ( use g )`
// Closed (AGORA-1500): r is a view of l's text, not a second name of l: what `=` gives an outer binding is l's value only where the two are of one kind.
// main 1d04febad: AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | AGORA-1500: a view of an inner owner given on by name
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough for the heap` ) }

@ go s x → i {
    : ~ s g x
    { : String l ( mk ) : s r ( string_data l ) = g r }
    ^ ( nurl_str_len g )
}

@ main → i { ( nurl_println_int ( go `a` ) ) ^ 0 }
