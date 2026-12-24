// owner_read_after_a_joins_binding_that_may_hold_it_was_handed_on: where 'c'
// holds, 'e' is the value of 'm', and 'eat' releases it.
// map: §2.2 | A3 | rejected | - | what a join's binding hands on is gone from the owner an arm selected (AGORA-1580)
$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ eat sink String x → v {}

@ f b c → v {
    : ~ String m ( text )
    ? T {
        : String e ? c m ( text )
        ( eat e )
        ( nurl_println ( string_data m ) )
    } {}
}

@ main → i { ( f T ) ( f F ) ^ 0 }
