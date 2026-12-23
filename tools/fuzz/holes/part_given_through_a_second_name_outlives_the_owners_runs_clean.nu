// part_given_through_a_second_name_outlives_the_owners_runs_clean: 'c' is a
// second name of 'm'. Its 'a' is its own once it was given one, and 'eat' of
// 'm.a' leaves it.
// map: §2.1 | A2 | runs-clean | - | a second name given a part of its own keeps it when the owner's is taken (AGORA-1504)
$ `stdlib/core/string.nu`

: W { String a String b i n }

@ text s x → String { ^ ( string_from ( nurl_str_cat x ` and more text that is on the heap` ) ) }

@ eat sink String x → v {}

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ given b k → v {
    : ~ W m @ W { ( text `m` ) ( text `b` ) 1 }
    : ~ W c m
    ? k { = . c a ( text `c` ) } { = . c a ( text `d` ) }
    ( eat . m a )
    ( check == ( nurl_str_get ( string_data . c a ) 0 ) ? k 99 100 `the part given` )
    ( check == ( nurl_str_get ( string_data . c b ) 0 ) 98 `the part read` )
    = . m a ( text `n` )
    ( check == ( nurl_str_get ( string_data . m a ) 0 ) 110 `the owner's new part` )
}

// A part inside one the other path gave whole was given on both.
: V { W in i n }

@ given_inside b k → v {
    : ~ V m @ V { @ W { ( text `m` ) ( text `b` ) 1 } 1 }
    : ~ V c m
    ? k { = . c in @ W { ( text `c` ) ( text `e` ) 1 } } { = . . c in a ( text `d` ) }
    ( eat . . m in a )
    ( check == ( nurl_str_get ( string_data . . c in a ) 0 ) ? k 99 100 `the part inside` )
}

@ main → i { ( given T ) ( given F ) ( given_inside T ) ( given_inside F ) ^ 0 }
