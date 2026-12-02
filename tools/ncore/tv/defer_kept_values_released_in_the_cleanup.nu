$ `stdlib/core/string.nu`

// (AGORA-1106) A value a defer body binds is left to fn_cleanup, which
// releases it under a guard of its own (the body ran: `dkeep`) beside the
// slot's drop flag. The paths that meet at the cleanup differ in the guard;
// copied per predecessor, each copy knows it.

@ text i n → i {
    : String s ( string_from `the outer string, long enough for the heap` )
    ; { : String s ( string_from `the defer body's own string, also long enough` ) ( nurl_println_int ( string_len s ) ) }
    ^ + n ( string_len s )
}

@ main → i { ^ - ( text 1 ) ( text 1 ) }
