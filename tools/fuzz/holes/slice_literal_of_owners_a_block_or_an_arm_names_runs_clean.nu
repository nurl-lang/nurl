// slice_literal_of_owners_a_block_or_an_arm_names_runs_clean: an element of a
// slice literal is a `?` or a block that names a value with no copy. It moves into
// the slice, as it moves into a struct's field.
// map: §2.2, §7.6 | A2 | runs-clean | - | was refused; let through by the engine alone, its owner released it too (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ an_arm b c → i { : H a ( mk 1 ) : [H y [H | ? c a ( mk 2 )] : i k 0 ^ ( see . y k ) }

@ two_arms b c → i { : H a ( mk 1 ) : H b ( mk 2 ) : [H y [H | ? c a b] : i k 0 ^ ( see . y k ) }

@ a_block → i { : H a ( mk 3 ) : [H y [H | { a }] : i k 0 ^ ( see . y k ) }

@ a_second_name → i {
    : ~ H o ( mk 5 )
    : ~ H a o
    : [H y [H | { a }]
    = o ( mk 6 )
    : i k 0
    ^ ( see . y k )
}

@ main → i {
    ( check == ( an_arm T ) 1 `an arm` )
    ( check == ( an_arm F ) 2 `the other arm` )
    ( check == ( two_arms T ) 1 `two owners, the first` )
    ( check == ( two_arms F ) 2 `two owners, the second` )
    ( check == ( a_block ) 3 `a block` )
    ( check == ( a_second_name ) 5 `a second name` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
