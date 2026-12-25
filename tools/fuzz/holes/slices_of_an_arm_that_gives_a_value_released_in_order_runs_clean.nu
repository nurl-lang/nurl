// slices_of_an_arm_that_gives_a_value_released_in_order_runs_clean: what an arm with a value leaves to its exit block went kind by kind, and a struct's owned slice not at all.
// map: §1 | A2 | runs-clean | - | AGORA-1813
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

: SW { [W ws i k }
@ main → i {
    : String r ? T {
        : String a ( string_from `text of its own` )
        : [W xs [W | ( view a )]
        : SW h @ SW { [W | ( view a )] 1 }
        ( string_from `the value` )
    } { ( string_from `other` ) }
    ( nurl_println ( string_data r ) )
    ^ 0
}
