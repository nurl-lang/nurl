// mem_dup_of_an_option_of_a_value_without_a_copy_is_refused: `( mem_dup x )`, x a `?Fd`, Fd a type with a destructor and no clone
// Closed (agora #1604): an option, a result (either side) and an option of an option that may hold a value without a copy has none either.
// main e08a59649: accepted; the option was copied bit by bit and the destructor ran twice on one Fd.
// map: §7.6 | A2 | rejected | - | agora #1604: mem_dup of an option of one
$ `stdlib/core/mem.nu`

: Fd { i n }

% Drop Fd { @ drop sink Fd f → v { ( nurl_print `close ` ) ( nurl_println_int . f n ) } }

@ twice ? Fd x → ?Fd { ^ ( mem_dup x ) }

@ main → i {
    : ?Fd a @ ?Fd { T @ Fd { 7 } }
    : ?Fd b2 ( twice a )
    ^ 0
}
