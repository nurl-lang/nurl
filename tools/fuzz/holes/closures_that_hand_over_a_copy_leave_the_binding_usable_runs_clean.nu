// closures_that_hand_over_a_copy_leave_the_binding_usable_runs_clean: a closure that hands over `( mem_dup z )`, one that only borrows z, one never run, and one over a binding that borrows its value
// Closed (AGORA-1524): only a closure that hands the capture itself over moves it.
// main 949df9abd: clean as well; the probe holds the fix to what it must accept.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: closures that hand over a copy, or nothing, leave their captures to their bindings
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

: H { String s i n }

@ eat sink String a → i { ^ ( string_len a ) }

@ skip ( @ i ) f → i { ^ 1 }

@ twice ( @ i ) f → i { ^ + ( f ) ( f ) }

@ main → i {
    : ~ String z ( string_from `a string that is long enough` )
    : ( @ i ) copies \ → i { ^ ( eat ( mem_dup z ) ) }
    : ( @ i ) reads \ → i { ^ ( string_len z ) }
    ( nurl_println_int + ( twice copies ) ( twice reads ) )
    : H h @ H { ( string_from `another one, held by a struct` ) 1 }
    : String b . h s
    : ( @ i ) lent \ → i { ^ ( eat b ) }
    ( nurl_println_int + ( lent ) ( string_len . h s ) )
    : String never ( string_from `the closure over it never runs` )
    : ( @ i ) g \ → i { ^ ( eat never ) }
    ( nurl_println_int + ( skip g ) ( eat z ) )
    ^ 0
}
