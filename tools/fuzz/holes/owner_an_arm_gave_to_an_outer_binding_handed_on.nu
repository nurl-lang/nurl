// owner_an_arm_gave_to_an_outer_binding_handed_on: where 'c' holds, 'z' has the
// value of 'y', and 'eat' releases it.
// map: §2.2 | A3 | rejected | - | an arm that names an owner moves it into the outer binding the join is assigned to (AGORA-1488)
$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ eat sink String x → v {}

@ f b c → v {
    : ~ String z ( text )
    {
        : ~ String y ( text )
        = z ? c y ( text )
        ( eat y )
    }
    ( nurl_println ( string_data z ) )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
