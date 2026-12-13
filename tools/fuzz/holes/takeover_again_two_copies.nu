// takeover_again_two_copies: two copies of one sink parameter, each handed inout to a replacing callee in a loop
// AGORA-1228: the first call makes s the owner and moves the local; t still borrows it, and its loan is dead, so the second call is refused on every round.
// map: §2.4 | A2 | rejected | - | a takeover repeated with a second copy of the same local
$ `stdlib/core/string.nu`

: S { String a i n }

@ eat sink S s → i { ^ . s n }

@ bump inout S s → i { = . s a ( string_from `yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy` ) ^ . s n }

@ run2 b c sink S s0 → i {
    : ~ S s s0
    : ~ S t s0
    : ~ i k 0
    ~ < k 3 { : i r ( bump s ) : i q ( bump t ) = k + k 1 }
    ^ + . s n . t n
}

@ main → i {
    ( nurl_print_int ( run2 T @ S { ( string_from `xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx` ) 0 } ) )
    ^ 0
}
