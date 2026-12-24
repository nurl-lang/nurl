$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ main → i {
    ? T {
        : String a ( string_from `text of its own` )
        : [W xs [W | ( view a )]
    } {}
    ^ 0
}
