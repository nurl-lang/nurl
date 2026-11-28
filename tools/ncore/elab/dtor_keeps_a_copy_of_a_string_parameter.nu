// A destructor struct of one field given a String parameter: nurlc copies
// the parameter into the literal the function keeps, as into any literal
// (AGORA-1009), so the destructor measures the copy and the caller keeps
// its String.
$ `stdlib/core/string.nu`

: B { String t }

% Drop B { @ drop B self → v { ( nurl_println_int ( string_len . self t ) ) } }

@ hold String s → i {
    : B b @ B { s }
    ^ ( string_len s )
}

@ main → i {
    : String s ( string_from `a String the callee copies into a holder that measures it` )
    : i n ( hold s )
    ( nurl_println_int + n ( string_len s ) )
    ^ 0
}
