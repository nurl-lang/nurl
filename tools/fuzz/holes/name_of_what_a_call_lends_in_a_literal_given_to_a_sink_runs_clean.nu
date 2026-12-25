// name_of_what_a_call_lends_in_a_literal_given_to_a_sink_runs_clean: `: String k
// ( same a )  ( eat @ G { k 1 } )`: the literal was given a copy and `a` gave
// its value up as well: nobody released it (beside AGORA-1473).
// map: §7.6 | A2 | runs-clean | - | …of a type with a copy: the field is a copy, and the owner keeps its value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

: G { String f i n }

@ same String s → String { ^ s }

@ eat sink G g → i { ^ ( string_len . g f ) }

@ main → i {
    : String a ( mk 1 )
    : String k ( same a )
    ( nurl_println_int ( eat @ G { k 1 } ) )
    ( nurl_println_int ( string_len a ) )
    ^ 0
}
