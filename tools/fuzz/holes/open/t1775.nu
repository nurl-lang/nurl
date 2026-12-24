$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W x → v { ( nurl_println . x v ) } }

@ f → v {
    : String a ( string_from `a string of its own` )
    ; { ( nurl_println `d1` ) }
    : W b @ W { ( string_data a ) }
    ; { ( nurl_println `d2` ) }
    ( nurl_println `body` )
}

@ main → i { ( f ) ^ 0 }
