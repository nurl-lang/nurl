// name_given_what_a_call_lent_and_pushed_leaves_the_lender_its_value_runs_clean: `= m ( same a )  ( vec_push w m )`: the element is a copy, and `a` was refused as moved.
// Closed (AGORA-1842): the engine and check.py say copy where the code does (eng_gives_copy).
// main 6ba8faeee: refused, "'a' is used after it was moved".
// map: §7.6 | A2 | runs-clean | - | what is stored of a lend is a copy, and the lender keeps its value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ same String x → String { ^ x }

: B { String f i k }

@ main → i {
    : String a ( text 1 )
    : ( Vec String ) w ( vec_new [String] )
    : ~ B y @ B { ( text 2 ) 1 }
    : ~ String m ( text 3 )
    = m ( same a )
    ( vec_push [String] w m )
    = . y f m
    : B z @ B { m 2 }
    ( nurl_println_int + ( string_len a ) + ( string_len . y f ) ( string_len . z f ) )
    ^ 0
}
