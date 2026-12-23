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

// …and so is one that borrows another owner's: it is not the part taken.
@ lent_another sink String p b k → v {
    : W o @ W { ( text `o` ) ( text `p` ) 1 }
    : ~ W m @ W { ( text `m` ) ( text `b` ) 1 }
    : ~ W c m
    ? k { = . c a . o a } { = . c a p }
    ( eat . m a )
    ( check == ( nurl_str_get ( string_data . c a ) 0 ) ? k 111 112 `the part lent` )
    ( check == ( nurl_str_get ( string_data . o a ) 0 ) 111 `the part it was lent from` )
}

// …and a second name of the second name has it too.
@ handed_on b k → v {
    : ~ W m @ W { ( text `m` ) ( text `b` ) 1 }
    : ~ W c m
    = . c a ( text `c` )
    : ~ W d c
    ? k { = d c } {}
    ( eat . m a )
    ( check == ( nurl_str_get ( string_data . d a ) 0 ) 99 `the part handed on` )
}

@ main → i { ( given T ) ( given F ) ( lent_another ( text `p` ) T ) ( lent_another ( text `p` ) F ) ( handed_on T ) ( handed_on F ) ( given_inside T ) ( given_inside F ) ^ 0 }
