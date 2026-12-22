// drop_declared_with_a_result: AGORA-1442: what a `drop` handed back was released by no one
// The release glue takes no result: each release leaked the String.
// map: §7.6 | A2 | rejected | - | AGORA-1442: a `% Drop` whose `drop` returns a value
$ `stdlib/core/string.nu`

: D { String nm }

% Drop D { @ drop D d → String { ^ ( string_from `a string long enough for a heap buffer` ) } }

@ main → i {
    : D a @ D { ( string_from `a` ) }
    ( nurl_println `x` )
    ^ 0
}
