// string_read_after_the_block_of_a_closure_that_hands_it_over: a block makes `: g \ → i { ^ ( eat z ) }` over a String bound outside it, never runs it, and ends; z is read after it
// Closed (AGORA-1524): z is moved where the closure is made.
// main 949df9abd: accepted; g's environment, dropped with the block, had released z.
// map: §7.5 | A3 | rejected | - | AGORA-1524: a String a closure hands over is read after the closure's block ended
$ `stdlib/core/string.nu`

@ eat sink String a → i { ^ ( string_len a ) }

@ skip ( @ i ) f → i { ^ 1 }

@ main → i {
    : ~ String z ( string_from `a string that is long enough` )
    : ~ i n 0
    {
        : ( @ i ) g \ → i { ^ ( eat z ) }
        = n ( skip g )
    }
    ( nurl_println_int + n ( string_len z ) )
    ^ 0
}
