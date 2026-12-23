// join_in_an_arm_over_the_arms_binding_and_an_outer_one_then_the_outer_moved: the join that ends
// an arm selects the arm's own binding or an outer one; only the arm's own is
// copied out of the arm, so on the other path the result still lends `x`, and
// handing `x` over frees what `keep` reads.
// map: §2.2 | A3 | rejected | - | the copy made for what ends with an arm says nothing of what the arm's join lends beside it
$ `stdlib/core/string.nu`

@ eat sink String a → i { ^ ( string_len a ) }

@ f b c b d → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `outer y` )
    : String keep ? c { : String z ( string_from `z` ) ? d z x } y
    : i n ( eat x )
    ^ + n ( string_len keep )
}

@ main → i { ^ ( f T F ) }
