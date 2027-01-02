// rc_made_of_a_sink_raw_string_refused: RIGHT as the caller sees it: an Rc is made of a `sink s` parameter, whose copy is released on the way out
// map: §2.11 | A2 | rejected | - | AGORA-2270: RIGHT as the caller sees it: an Rc is made of a `sink s` parameter, whose copy is released on the way out
$ `stdlib/std/rc.nu`
$ `stdlib/core/string.nu`

@ mkh sink s x → ( Rc s ) { ^ ( rc_new [s] x ) }

@ main → i {
    : String t ( string_from `a string long enough to own a heap buffer of its own 01234567890123456789` )
    : ( Rc s ) h ( mkh ( string_data t ) )
    ( nurl_println ( rc_get [s] h ) )
    ^ 0
}
