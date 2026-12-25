// name_given_a_second_names_value_and_stored_views_its_owner_is_refused: `= m b`, b a name of `a`, and `= . y f m`: the field is given a copy whose view looks into the text of `a`, but the engine moved `a` into it.
// Closed (AGORA-1842): the engine and check.py say copy where the code does (eng_gives_copy, FX_TURNED).
// main 6ba8faeee: heap-use-after-free (ASan).
// map: §2.10 | A1 | rejected | - | a copy of a value that views its own part views the original
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

: B { V f i k }

@ main → i {
    : ~ V a ( mk 1 )
    : ~ B y @ B { ( mk 2 ) 1 }
    : ~ V b a
    : ~ V m ( mk 3 )
    = m b
    = . y f m
    = a ( mk 4 )
    ( nurl_println . . y f v )
    ^ 0
}
