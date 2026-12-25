// name_of_a_local_or_its_part_given_a_parameter_on_one_path_handed_back: `: ~ String m . w s  ? c { = m t } {}  ^ m`, `w` a local and `t` a parameter: the last `=` in the text decided what `m` is, so on the runs without it the caller read w's text after w had released it.
// Told by which value the name holds: begun as a field, a local, a payload or a value of its own, and given two others one after the other.
// map: §7.6 | A2 | runs-clean | - | AGORA-1603: a returned name that `=` may have pointed elsewhere answers per run
$ `stdlib/core/string.nu`

: W { String s i n }

: | E { A String B }

@ of_a_field String t b c → String {
    : W w @ W { ( string_from `the text of a field, on the heap` ) 1 }
    : ~ String m . w s
    ? c { = m t } {}
    ^ m
}

@ of_a_local String t b c → String {
    : String o ( string_from `the text of a local, on the heap` )
    : ~ String m o
    ? c { = m t } {}
    ^ m
}

@ of_a_payload String t b c → String {
    : E e @ E { A ( string_from `the text of a payload, on the heap` ) }
    ^ ?? e {
        A x → {
            : ~ String m x
            ? c { = m t } {}
            ^ m
        }
        B → ( string_from `none` )
    }
}

@ two_ways String t b c b d → String {
    : W w @ W { ( string_from `the text of a field, on the heap` ) 1 }
    : ~ String m ( string_from `its own text, on the heap` )
    ? c { = m t } {}
    ? d { = m . w s } {}
    ^ m
}

@ two_ways_back String t b c b d → String {
    : W w @ W { ( string_from `the text of a field, on the heap` ) 1 }
    : ~ String m ( string_from `its own text, on the heap` )
    ? d { = m . w s } {}
    ? c { = m t } {}
    ^ m
}

@ show String a → v { ( nurl_println ( string_data a ) ) }

@ main → i {
    : String t ( string_from `the text of the caller, on the heap` )
    : ~ i k 0
    ~ < k 4 {
        : b c != 0 & k 1
        : b d != 0 & k 2
        ( show ( of_a_field t c ) )
        ( show ( of_a_local t c ) )
        ( show ( of_a_payload t c ) )
        ( show ( two_ways t c d ) )
        ( show ( two_ways_back t c d ) )
        : String kept ( two_ways t c d )
        ( show kept )
        = k + k 1
    }
    ( show t )
    ^ 0
}
