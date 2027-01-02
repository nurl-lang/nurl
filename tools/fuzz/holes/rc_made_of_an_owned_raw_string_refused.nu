// rc_made_of_an_owned_raw_string_refused: an Rc is made of a raw string that the function owns
// map: §2.11 | A2 | rejected | - | AGORA-2270: an Rc is made of a raw string that the function owns
$ `stdlib/std/rc.nu`
$ `stdlib/core/string.nu`

@ mkh → ( Rc s ) { : s x ( nurl_str_cat `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb` ) ^ ( rc_new [s] x ) }

@ main → i {
    : ( Rc s ) h ( mkh )
    ( nurl_println ( rc_get [s] h ) )
    ^ 0
}
