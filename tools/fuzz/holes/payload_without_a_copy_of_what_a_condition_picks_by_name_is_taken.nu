// payload_without_a_copy_of_what_a_condition_picks_by_name_is_taken: `?? ? c { a } { b } { T v → ( eat v ) … }`: the payload, which has no copy, is `a`'s or `b`'s still, and was released by the taker and by its owner.
// Closed: a payload read out of what a `?` or a `??` picks among names is a lend of those names, and one with no copy is not taken through it. A name for what is picked takes it over: `: !Res i p ? c a b  ?? p { T v → ( eat v ) … }` (agora #1439).
// main (before this PR): ASan heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a payload with no copy of a pick among names is lent
$ `stdlib/core/string.nu`

: Res { String s }

% Drop Res { @ drop Res r → v { ( nurl_print `drop ` ) } }

@ mk i t → !Res i { ^ ? > t 0 @ !Res i { T @ Res { ( string_from `a text long enough for the heap` ) } } @ !Res i { F 5 } }

@ eat sink Res r → v { ( nurl_println_int ( string_len . r s ) ) }

@ main → i {
    : !Res i a ( mk 1 )
    : !Res i b ( mk 2 )
    ?? ? > ( nurl_argc ) 1 { a } { b } { T v → { ( eat v ) } F _ → {} }
    ^ 0
}
