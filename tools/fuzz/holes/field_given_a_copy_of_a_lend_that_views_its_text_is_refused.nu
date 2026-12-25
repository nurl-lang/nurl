// field_given_a_copy_of_a_lend_that_views_its_text_is_refused: `= m ( same a )  = . y f m` counted as a move of `a`, but the field is given a copy, whose view still looks into the text of `a`: `= a …` freed it.
// Closed (AGORA-1842): the engine and check.py say what the code does, a copy (eng_stands_for).
// main f6dc9879f: heap-use-after-free at the read of the view (ASan).
// map: §2.10 | A1 | rejected | - | a copy of a lent value that views its own part views the lender's
$ `stdlib/core/string.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) : s v ( string_data t ) ^ @ V { t v } }

: B { V f i k }

@ same V x → V { ^ x }

@ main → i {
    : ~ V a ( mk 1 )
    : ~ B y @ B { ( mk 2 ) 1 }
    : ~ V m ( mk 3 )
    = m ( same a )
    = . y f m
    = a ( mk 4 )
    ( nurl_println . . y f v )
    ^ 0
}
