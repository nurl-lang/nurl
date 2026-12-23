// loop_element_that_cannot_be_copied_handed_to_a_sink_parameter_under_another_name: `~ x v { : D y x  ( eat y ) }`, D with a `% Drop` of its own: the element is the Vec's, no copy can stand in for it
// Closed (AGORA-1506): refused, as `( eat x )` is.
// main 3986f4e: accepted; heap-use-after-free under AddressSanitizer, the callee and the Vec both released the element.
// map: §7.6 | A1 | rejected | - | AGORA-1506: a loop's element that cannot be copied, handed to a `sink` under another name (`: D y x`), is refused
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String s }

% Drop D { @ drop D d → v { ( nurl_println ( string_data . d s ) ) } }

@ mk i n → D { ^ @ D { ( string_from ( nurl_str_int n ) ) } }

@ eat sink D a → i { ^ ( string_len . a s ) }

@ main → i {
    : ( Vec D ) v ( vec_new [D] )
    ( vec_push [D] v ( mk 1 ) )
    ~ x v { : D y x ( nurl_println_int ( eat y ) ) }
    ^ 0
}
