// string_used_after_a_closure_that_hands_it_over_was_made: `: g \ → i { ^ ( eat z ) }  ( skip g )  ( eat z )`: codegen moved z into g's environment where g was made, and the ownership engine ended z only where g runs
// Closed (AGORA-1524): z is moved where the closure is made, in the engine and the reference checker too (capture flag 64).
// main 949df9abd: accepted; the environment and the callee both released the String.
// map: §7.5 | A1 | rejected | - | AGORA-1524: a String a closure hands over is used after the closure was made and before it runs
$ `stdlib/core/string.nu`

@ eat sink String a → i { ^ ( string_len a ) }

@ skip ( @ i ) f → i { ^ 1 }

@ main → i {
    : ~ String z ( string_from `a string that is long enough` )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i n ( skip g )
    ( nurl_println_int + n ( eat z ) )
    ^ 0
}
