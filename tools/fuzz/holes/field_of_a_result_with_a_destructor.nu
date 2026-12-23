// field_of_a_result_with_a_destructor: a field cannot leave a struct that has a
// `% Drop` of its own, so read out of a call's result, `. ( lent w ) s`, it is
// copied. The copy was handed back as a value the caller does not own, and a
// binding given it by `=` kept nothing of its old value: both leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: what a call said of its whole result was asked of one field of it
$ `stdlib/core/string.nu`

: D { String s ? String o }

% Drop D { @ drop sink D d → v { ( nurl_print `d` ) } }

: W { D d i n }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ fresh → D { ^ @ D { ( txt ) @ ?String { T ( txt ) } } }

@ lent W w → D { ^ . w d }

@ either W w i k → D { ? > k 0 { ^ ( fresh ) } {} ^ . w d }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ eat sink String s → i { ^ ( string_len s ) }

@ eato sink ? String o → i { ^ ( len o ) }

@ ret → String { : W w @ W { ( fresh ) 1 } ^ . ( lent w ) s }

@ reto → ?String { : W w @ W { ( fresh ) 1 } ^ . ( lent w ) o }

@ retx i k → String { : W w @ W { ( fresh ) 1 } ^ . ( either w k ) s }

@ asg i k → i {
    : W w @ W { ( fresh ) 1 }
    : ~ String y ( txt )
    = y . ( either w k ) s
    ^ + ( string_len y ) ( string_len . . w d s )
}

@ given i k → i { : W w @ W { ( fresh ) 1 } ^ ( eat . ( either w k ) s ) }

@ giveno i k → i { : W w @ W { ( fresh ) 1 } ^ ( eato . ( either w k ) o ) }

@ main → i {
    ( nurl_println_int ( string_len ( ret ) ) )
    ( nurl_println_int ( len ( reto ) ) )
    ( nurl_println_int + ( string_len ( retx 0 ) ) ( string_len ( retx 1 ) ) )
    ( nurl_println_int + ( asg 0 ) ( asg 1 ) )
    ( nurl_println_int + + + ( given 0 ) ( given 1 ) ( giveno 0 ) ( giveno 1 ) )
    ^ 0
}
