// A closure that gives away a struct it holds by pointer (docs/MEMORY.md
// §7.5): run where the checker cannot see how often - through a closure
// parameter -, the second run stops the program instead of handing on a
// value that is gone. The binding gets a copy of a value it only borrows,
// and one the closure gave a new value is there for the next run.
$ `stdlib/core/result.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: P { String s i n }

@ mk i n → P { ^ @ P { ( string_from `a string that is long` ) n } }

@ eat sink P a → i { ^ + . a n ( string_len . a s ) }

@ twice ( @ i ) f → i { ^ + ( f ) ( f ) }

@ unless b c ( @ i ) f → i { ^ ? c 0 ( f ) }

@ stopped → i {
    : ~ P z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( twice g )
}

@ refilled → i {
    : ~ P z ( mk 1 )
    : ( @ i ) g \ → i { : i n ( eat z ) = z ( mk 5 ) ^ n }
    ^ + ( twice g ) . z n
}

@ lent ( Vec P ) xs → i {
    : ~ P z ( vec_at [P] xs 0 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( unless F g )
}

@ never_run → i {
    : ~ P z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( unless T g )
}

@ main → i {
    ( nurl_println_int ( refilled ) )
    : ( Vec P ) xs ( vec_new [P] )
    ( vec_push [P] xs ( mk 4 ) )
    ( nurl_println_int ( lent xs ) )
    ( nurl_println_int ( string_len . ( vec_at [P] xs 0 ) s ) )
    ( nurl_println_int ( never_run ) )
    ?? ( recover \ → v { ( nurl_println_int ( stopped ) ) } ) {
        T _ → ( nurl_println `ran` )
        F e → ( nurl_println ( string_data . e msg ) )
    }
    ^ 0
}
