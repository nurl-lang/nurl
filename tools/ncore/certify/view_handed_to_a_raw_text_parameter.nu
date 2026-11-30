$ `stdlib/core/string.nu`

// AGORA-1074: a view (`string_data t`) and a literal handed to a function's
// raw-text parameters, which it borrows: each parameter is a view of a
// buffer the caller's side owns, the literal's a buffer of the call's own.

@ same s a s b → i { ^ + ( nurl_str_len a ) ( nurl_str_len b ) }

@ main → i {
    : String t ( string_from `abc` )
    : s v ( string_data t )
    ^ ( same v `abc` )
}
