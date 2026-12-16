// (AGORA-1187) Raw text chosen among literals by nested `?`s: each join of
// literals is a view of static text, and one given another's value copies
// the view (`litJoinD`); a function that hands one back lends nothing.

@ kind_name i k → s { ^ ? == k 0 `host ` ? == k 1 `srflx` `relay` }

@ level i n → s {
    ^ ? < n 10 `low` ? < n 100 `mid` ? < n 1000 `high` `huge`
}

@ main → i {
    ( nurl_println ( kind_name 1 ) )
    ( nurl_println ( level 500 ) )
    ^ 0
}
