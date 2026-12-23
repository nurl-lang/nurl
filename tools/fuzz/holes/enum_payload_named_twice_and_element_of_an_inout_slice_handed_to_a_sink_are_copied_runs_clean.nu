// enum_payload_named_twice_and_element_of_an_inout_slice_handed_to_a_sink_are_copied_runs_clean: `One x → { : String y x  ( eat y )  ( string_len x ) }`, and `( eat . xs 0 )` of an `inout` slice where `eat` may panic: the callee gets a copy, and the enum and the slice keep their values - a view of the element too, when the callee changes its copy
// Closed (AGORA-1506): the engine (`__eng_place_kept`) and the reference checker (`kept_element`) read the value as kept, as codegen copies it.
// 35da085d6: refused, `x` as moved out of the enum and `xs` as handed back without its element.
// map: §7.6 | A1 | runs-clean | - | AGORA-1506: another name of an enum's payload, and an element of an `inout` slice, handed to a `sink` are copied for the callee; their holder keeps them
$ `stdlib/core/string.nu`

: | E { One String Two }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, number ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ? > ( string_len a ) 100 { ( nurl_panic `too long` ) } {} ^ ( string_len a ) }

: P { String s i n }

@ change sink P a → i { = . a s ( mk + . a n 40 ) ^ ( string_len . a s ) }

@ first inout [String xs → i { ^ ( eat . xs 0 ) }

@ main → i {
    : E e @ E { One ( mk 1 ) }
    ?? e {
        One x → { : String y x ( nurl_println_int + ( eat y ) ( string_len x ) ) }
        Two → {}
    }
    ?? e { One x → ( nurl_println_int ( string_len x ) ) Two → {} }
    : ~ [String xs [String | ( mk 2 ) ( mk 30 )]
    ( nurl_println_int + ( first xs ) ( first xs ) )
    ( nurl_println_int ( string_len . xs 0 ) )
    : [P ps [P | @ P { ( mk 3 ) 3 }]
    : s v ( string_data . . ps 0 s )
    ( nurl_println_int ( change . ps 0 ) )
    ( nurl_println v )
    ^ 0
}
