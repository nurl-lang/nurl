// absent_payload_read_by_its_number_was_a_value_nobody_made: `. o 1` of an option that is F, `. r 2` of a result that is T: a closure at address 0 was called, a Vec with no buffer pushed into, a destructor run on zeros.
// map: §7.6 | A2 | runs-clean | - | AGORA-1501: a payload read by its number is there, or the program panics
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: B { i n }

% Drop B { @ drop B b → v { ? == . b n 0 { ( nurl_println `a value nobody made` ) } {} } }

@ clo → ?( @ i ) { ^ @ ?( @ i ) { F } }

@ vec → ?( Vec i ) { ^ @ ?( Vec i ) { F } }

@ nob → ?!i B { ^ @ ?!i B { F } }

@ res → !String B { ^ @ !String B { T ( string_from `on the heap, long enough to be there` ) } }

@ eat sink ! i B x → i { ^ 1 }

@ gone sink B x → i { ^ 1 }

@ tried ( @ v ) f → v { ?? ( recover f ) { T _ → { ( nurl_println `ran on` ) } F e → { ( nurl_println `stopped` ) } } }

@ main → i {
    ( tried \ → v { : ?( @ i ) o ( clo ) : ( @ i ) g . o 1 ( nurl_println_int ( g ) ) } )
    ( tried \ → v { ( vec_push [i] . ( vec ) 1 3 ) } )
    ( tried \ → v { ( nurl_println_int ( eat . ( nob ) 1 ) ) } )
    ( tried \ → v { ( nurl_println_int ( gone . ( res ) 2 ) ) } )
    ^ 0
}
