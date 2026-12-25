// lend_assigned_on_then_given_the_old_value_leaked_on_a_panic: `: String b ( id a )  = v b  = a ( mk 3 )` and a panic after it: b had taken a's old value over, and its registration had ended at `= v b`.
// map: §7.2 | A2 | runs-clean | - | AGORA-1730: a binding that borrows stays registered after its value was assigned on
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ mk → String { ^ ( string_from `on the heap, long enough to be there` ) }

@ id String a → String { ^ a }

@ eat sink String a → i { ^ ( string_len a ) }

@ f b stop → i {
    : ~ String a ( mk )
    : String b ( id a )
    : ~ String v ( mk )
    = v b
    : String z v
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i r ( g )
    = a ( mk )
    ? stop { ( nurl_panic `stop` ) } {}
    ^ + r ( string_len a )
}

@ main → i {
    ( nurl_println_int ( f F ) )
    ?? ( recover \ → v { : i _r ( f T ) } ) { T _ → {} F e → { ( nurl_println `caught` ) } }
    ^ 0
}
