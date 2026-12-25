// value_nothing_takes_is_released_where_it_stands_runs_clean: a call that copies its temporary, a literal, a field read, `mem_dup`, a try: each a statement by itself
// main ec5b67431: every one but `{ ( id a ) }` leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1837: a value nothing takes
$ `stdlib/core/string.nu`

: B { String s i k }

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( mk ) 3 } }

@ pick b c String x String y → String { ? c { ^ x } {} ^ y }

@ id String x → String { ^ x }

: | E { Has String Bare }

@ mkr b c → !String i { ? c { ^ @ !String i { T ( mk ) } } {} ^ @ !String i { F 3 } }

@ go b c → !i i { \ ( mkr c ) ^ @ !i i { T 1 } }

@ run b c → v {
    : String a ( mk )
    ( pick c ( mk ) a )
    @ B { ( mk ) 1 }
    @ ?String { T ( mk ) }
    @ E { Has ( mk ) }
    [String | ( mk ) a]
    . ( mkb ) s
    ( mem_dup a )
    { ( id a ) }
    { @ B { ( mk ) 2 } }
    ? c { ( pick T ( mk ) a ) } {}
    : !i i r ( go c )
    ( nurl_println_int ( string_len a ) )
}

@ main → i { ( run T ) ( run F ) ^ 0 }
