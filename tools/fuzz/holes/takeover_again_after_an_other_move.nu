// takeover_again_after_an_other_move: a copy of a sink parameter taken over in a loop, its source handed away on one path first
// AGORA-1228: a call that makes the copy the owner again on a loop's later round (takeover_source) does so only while the copy's loan of the local is alive; a local moved by anything else ended it, so the copy still borrows a moved value and is refused.
// map: §2.4 | A2 | rejected | - | a takeover repeated over a path where the local went elsewhere
$ `stdlib/core/string.nu`

: S { String a i n }

@ eat sink S s → i { ^ . s n }

@ bump inout S s → i { = . s a ( string_from `yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy` ) ^ . s n }

@ run2 b c sink S s0 → i {
    : ~ S s s0
    ? c { : i e ( eat s0 ) } {}
    : ~ i k 0
    ~ < k 3 { : i r ( bump s ) = k + k 1 }
    ^ . s n
}

@ main → i {
    ( nurl_print_int ( run2 T @ S { ( string_from `xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx` ) 0 } ) )
    ^ 0
}
