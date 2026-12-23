// option_of_an_option_with_no_copy_read_out_of_a_capture_handed_to_a_sink: in a closure's body, `: ??D q . w r  ( eat q )`, w a capture
// The environment still holds w. Refused for `?D`, as here: that a wrap in a wrap cannot be copied was not seen.
// map: §7.5 | A2 | rejected | - | AGORA-1499: released twice, by the callee and by the captured struct's owner
$ `stdlib/core/string.nu`

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ mkd i n → D { ^ @ D { n ( string_from `a value long enough for the heap` ) } }

: W { ?? D r }

@ eat sink ?? D q → v {}

@ main → i {
    : W w @ W { @ ?? D { T @ ?D { T ( mkd 1 ) } } }
    : ( @ v ) c \ → v { : ?? D q . w r ( eat q ) }
    ( c )
    ^ 0
}
