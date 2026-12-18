// diag_view_ended_after_many_arms.nu — a view of a String taken after
// twenty arms that gave it a new value, read after one more (AGORA-1345).
// That write ends more loans than a few at once: they are cut to the ones
// some value still holds before they join the set of ended loans, and the
// view holds its own, so its use is still refused.

$ `stdlib/core/string.nu`

@ named i k → String {
    : String q ( string_from `n` )
    ( string_push_int q k )
    ^ q
}

@ main → i {
    : ~ String a ( string_from `start` )
    : ~ i c 0
    ? > c 0 { = a ( named 0 ) } { = c + c 1 }
    ? > c 1 { = a ( named 1 ) } { = c + c 1 }
    ? > c 2 { = a ( named 2 ) } { = c + c 1 }
    ? > c 3 { = a ( named 3 ) } { = c + c 1 }
    ? > c 4 { = a ( named 4 ) } { = c + c 1 }
    ? > c 5 { = a ( named 5 ) } { = c + c 1 }
    ? > c 6 { = a ( named 6 ) } { = c + c 1 }
    ? > c 7 { = a ( named 7 ) } { = c + c 1 }
    ? > c 8 { = a ( named 8 ) } { = c + c 1 }
    ? > c 9 { = a ( named 9 ) } { = c + c 1 }
    ? > c 10 { = a ( named 10 ) } { = c + c 1 }
    ? > c 11 { = a ( named 11 ) } { = c + c 1 }
    ? > c 12 { = a ( named 12 ) } { = c + c 1 }
    ? > c 13 { = a ( named 13 ) } { = c + c 1 }
    ? > c 14 { = a ( named 14 ) } { = c + c 1 }
    ? > c 15 { = a ( named 15 ) } { = c + c 1 }
    ? > c 16 { = a ( named 16 ) } { = c + c 1 }
    ? > c 17 { = a ( named 17 ) } { = c + c 1 }
    ? > c 18 { = a ( named 18 ) } { = c + c 1 }
    ? > c 19 { = a ( named 19 ) } { = c + c 1 }
    : s d ( string_data a )
    ? > c 20 { = a ( named 20 ) } { = c + c 1 }
    ( nurl_println d )
    ^ c
}
