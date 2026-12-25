// A capture may be named like a type (docs/spec.md 2.4.1). Whether the rest of
// the function uses it again is asked of its names, not of its types and
// fields: `: s last ...` after a spawn that captures a Cell `s` is no use of it,
// and the thread takes the Cell over (AGORA-1794).
$ `stdlib/std/thread.nu`
$ `stdlib/core/cell.nu`

: Pair { i s i n }

@ named_i → v {
    : Cell i ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size i ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : i first 5
    : ~ i second 5
    = second first
    : ?i maybe @ ?i { T 5 }
    : [i many [i | 5 5]
    : ( @ i i ) same \ i it → i { ^ it }
    : i third ( same 5 )
    ( nurl_println_int ?? maybe { T _ → 2 F → 0 } )
}

@ named_u → v {
    : Cell u ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size u ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : u first # u 5
    : ~ u second # u 5
    = second first
    : ?u maybe @ ?u { T # u 5 }
    : [u many [u | # u 5 # u 5]
    : ( @ u u ) same \ u it → u { ^ it }
    : u third ( same # u 5 )
    ( nurl_println_int ?? maybe { T _ → 2 F → 0 } )
}

@ named_b → v {
    : Cell b ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size b ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : b first T
    : ~ b second T
    = second first
    : ?b maybe @ ?b { T T }
    : [b many [b | T T]
    : ( @ b b ) same \ b it → b { ^ it }
    : b third ( same T )
    ( nurl_println_int ?? maybe { T _ → 2 F → 0 } )
}

@ named_f → v {
    : Cell f ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size f ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : f first 1.5
    : ~ f second 1.5
    = second first
    : ?f maybe @ ?f { T 1.5 }
    : [f many [f | 1.5 1.5]
    : ( @ f f ) same \ f it → f { ^ it }
    : f third ( same 1.5 )
    ( nurl_println_int ?? maybe { T _ → 2 F → 0 } )
}

@ named_s → v {
    : Cell s ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size s ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : s first `fine`
    : ~ s second `fine`
    = second first
    : ?s maybe @ ?s { T `fine` }
    : [s many [s | `fine` `fine`]
    : ( @ s s ) same \ s it → s { ^ it }
    : s third ( same `fine` )
    ( nurl_println_int ?? maybe { T _ → 2 F → 0 } )
}

@ a_field_of_that_name → v {
    : Cell s ( cell_new 8 )
    ?? ( thread_spawn \ → v { ( nurl_print_int ( cell_size s ) ) } ) { T h → { ( thread_join h ) } F _ → {} }
    : Pair p @ Pair { 3 4 }
    ( nurl_println_int + . p s # i . p n )
}

@ main → i {
    ( named_i )
    ( named_u )
    ( named_b )
    ( named_f )
    ( named_s )
    ( a_field_of_that_name )
    ^ 0
}
