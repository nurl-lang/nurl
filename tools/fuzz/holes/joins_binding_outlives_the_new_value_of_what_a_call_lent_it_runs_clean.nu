// joins_binding_outlives_the_new_value_of_what_a_call_lent_it_runs_clean: 'pick'
// lends 'e' the value of 'x' on one path; given another, 'x' hands it the old one.
// map: §7.6 | A2 | runs-clean | - | an owner given a new value hands the old one to a join's binding that a call on an arm lent it to (AGORA-1460)
$ `stdlib/core/string.nu`

: W { String a i n }

@ text s x → String { ^ ( string_from ( nurl_str_cat x ` and more text that is on the heap` ) ) }

@ pick b c String a String b → String { ? c { ^ a } {} ^ b }

@ first String v → i { ^ ( nurl_str_get ( string_data v ) 0 ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ eat sink String x → v {}

@ lent_by_a_call b c b d → v {
    : ~ String x ( text `x` )
    : String y ( text `y` )
    : String e ? c ( pick d x y ) ( text `e` )
    = x ( text `n` )
    ( check == ( first e ) ? c ? d 120 121 101 `what a call lent` )
    ( check == ( first x ) 110 `the new value` )
}

@ field_or_owner b c b d → v {
    : ~ String y ( text `y` )
    : ~ W w @ W { ( text `w` ) 1 }
    : ~ String e ? c . w a y
    ? d { = y ( text `n` ) } {}
    ( check == ( first e ) ? c 119 121 `a field or an owner` )
    ( check == ( first . w a ) 119 `the field` )
}

@ field_or_owner_given b c → v {
    : ~ String y ( text `y` )
    : ~ W w @ W { ( text `w` ) 1 }
    : ~ String e ? c . w a y
    ( eat e )
}

@ main → i {
    ( lent_by_a_call T T ) ( lent_by_a_call T F ) ( lent_by_a_call F T ) ( lent_by_a_call F F )
    ( field_or_owner T T ) ( field_or_owner T F ) ( field_or_owner F T ) ( field_or_owner F F )
    ( field_or_owner_given T ) ( field_or_owner_given F )
    ^ 0
}
