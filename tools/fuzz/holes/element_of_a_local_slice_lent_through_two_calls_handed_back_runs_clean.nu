// element_of_a_local_slice_lent_through_two_calls_handed_back_runs_clean: `^ ( id ( id . v 0 ) )`, v a slice of this function: the element is copied and the slice released
// github#3804 at 8f2c9a9aa: the slice was taken for the value handed back, and leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1512: an element of a local slice handed back through two calls that lend
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ f → String { : [String v [String | ( mk 1 ) ( mk 2 )] ^ ( id ( id . v 0 ) ) }
@ g → String { : [[String v [[String | [String | ( mk 1 )]] ^ ( id ( id . . v 0 0 ) ) }
@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    : String a ( f ) : String b ( g )
    ( check == + ( string_len a ) ( string_len b ) 62 `the values read` )
    ^ 0
}
