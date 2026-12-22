// drop_declared_for_another_type: AGORA-1442: a `drop` taking a number for a struct was given the struct's words
// The value was never released, and its address was readable as a number.
// map: §7.6 | A2 | rejected | - | AGORA-1442: a `% Drop` whose `drop` takes another type than the one it is written for
$ `stdlib/core/string.nu`

: D { String nm }

% Drop D { @ drop i d → v { ( nurl_println_int d ) } }

@ main → i {
    : D a @ D { ( string_from `a string long enough for a heap buffer` ) }
    ( nurl_println `x` )
    ^ 0
}
