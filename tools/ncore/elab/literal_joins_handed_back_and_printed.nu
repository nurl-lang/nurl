// Joins of literals (AGORA-1187): a `?` of raw text whose every arm is a
// literal is a view of static text (`Rhs.slit`), and a function that hands
// back only literals, or such a join, hands back a view lending nothing.
$ `stdlib/core/string.nu`

@ pick b v → s { ^ ? v `yes` `no` }

@ label i k → s {
    ? == k 0 { ^ `zero` } {}
    ^ `many`
}

@ show b v → v {
    ( nurl_print ? v `T` `F` )
    ( nurl_print `\n` )
}

@ main → i {
    ( nurl_print ( pick T ) )
    ( show F )
    ^ - ( nurl_str_len ( label 3 ) ) 4
}
