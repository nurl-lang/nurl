// second_name_of_a_value_with_no_copy_that_an_assignment_gave_a_parameter_handed_back: `: ~ N w ( mk 1 )  ? c { = w p } {}  : N u w  ^ u`: the function answered "the caller's own" on the run that hands back p's value, and p's value was released twice.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a name's drop flag says of each run whose its value is, and so does that of a second name of it
$ `stdlib/core/string.nu`

: N { String a i k }

% Drop N { @ drop sink N x → v { ( nurl_print `d` ) } }

@ mk i n → N { ^ @ N { ( string_from `a text long enough for a block of its own` ) n } }

@ once b c N p → N { : ~ N w ( mk 1 ) ? c { = w p } {} ^ w }

@ second b c N p → N { : ~ N w ( mk 1 ) ? c { = w p } {} : N u w ^ u }

@ show N x → v { ( nurl_print ( nurl_str_int . x k ) ) ( nurl_print ( string_data . x a ) ) ( nurl_print `\n` ) }

@ main → i {
    : N p ( mk 0 )
    { : N r ( once T p ) ( show r ) }
    { : N r ( once F p ) ( show r ) }
    { : N r ( second T p ) ( show r ) }
    { : N r ( second F p ) ( show r ) }
    ( show p )
    ^ 0
}
