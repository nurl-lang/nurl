// owner_given_another_name_of_a_parameter_put_in_a_returned_option_runs_clean: AGORA-1945 — an owner that an `=` gives a parameter's value on some runs, by another name of it (`: String w h  = oo w`, a name of a name, a block's or a join's), or a binding of a join that selects it, put in an option handed back: read as a value the result keeps, the function took the caller's argument over and released it. Use after free.
// map: §7.6 | B | runs-clean | - | AGORA-1945: whose a value is on this run is asked of every name of a parameter
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string that is long enough ` ( nurl_str_int k ) ) ) }

@ ident String x → String { ^ x }

@ show ? String o → v { ?? o { T r → { ( nurl_println ( string_data r ) ) } F → { ( nurl_println `-` ) } } }

@ name i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : String w h = oo w } {} ^ @ ?String { T oo } }

@ names i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : String a h : String w a = oo w } {} ^ @ ?String { T oo } }

@ of_call i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : String a ( ident h ) : String w a = oo w } {} ^ @ ?String { T oo } }

@ cursor i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : ~ String w h = oo w } {} ^ @ ?String { T oo } }

@ block i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : String w { h } = oo w } {} ^ @ ?String { T oo } }

@ joined i k String h → ?String { : ~ String oo ( mk 2 ) ? > k 0 { : String w ? > k 5 ( mk 3 ) h = oo w } {} ^ @ ?String { T oo } }

@ of_join i k String h → ?String { : String w ? > k 0 h ( mk 4 ) ^ @ ?String { T w } }

@ of_join_named i k String h → ?String { : String w ? > k 0 h ( mk 4 ) : String z w ^ @ ?String { T z } }

@ of_match ? i o String h → ?String { : String w ?? o { T v → h F → ( mk 4 ) } ^ @ ?String { T w } }

@ main → i {
    : String a ( mk 1 )
    : ~ i k 0
    ~ < k 2 {
        ( show ( name k a ) )
        ( show ( names k a ) )
        ( show ( of_call k a ) )
        ( show ( cursor k a ) )
        ( show ( block k a ) )
        ( show ( joined k a ) )
        ( show ( of_join k a ) )
        ( show ( of_join_named k a ) )
        = k + k 1
    }
    ( show ( of_match @ ?i { T 1 } a ) )
    ( show ( of_match @ ?i { F } a ) )
    ( nurl_println ( string_data a ) )
    ^ 0
}
