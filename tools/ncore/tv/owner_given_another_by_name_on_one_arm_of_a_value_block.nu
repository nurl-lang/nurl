$ `stdlib/core/string.nu`

// (AGORA-1106) `? c { = o other } { = o … }`: the `if` is a value block, a
// `phi` of what each arm gave o that nothing reads. Its operands are no
// longer kept alive past their arms (a dead phi keeps none), so the arm
// that moved other's value leaves no second name of it at the join.

@ main → i {
    : ~ String other ( string_from `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa` )
    : ~ String o ( string_from `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb` )
    : i k ( nurl_str_len `x` )
    ? == k 1 { = o other } { = o ( string_from `dddddddddddddddddddddddddddddddd` ) }
    = other ( string_from `cccccccccccccccccccccccccccccc` )
    ( nurl_println ( string_data o ) )
    ^ 0
}
