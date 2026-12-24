// binding_a_closure_gives_a_value_of_its_own_is_handed_on_once_runs_clean: `: ~ String m ( vec_at xs 0 )  : k \ → v { … = m ( mk 3 ) }  ( run k )  ( eat m )`
// On main c2d72a573 `( eat m )` handed on a copy, m being a borrow where it was bound, and the closure's string was never released: 40 bytes lost.
// map: §7.6 | A1 | runs-clean | - | AGORA-1507: from the closure on, the binding's flag says whether it owns what it holds
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String s → v { ( nurl_println_int ( string_len s ) ) }

@ run ( @ v ) g → v { ( g ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 7 ) )
    : ~ String m ( vec_at [String] xs 0 )
    : ( @ v ) k \ → v { ( nurl_println_int ( string_len m ) ) = m ( mk 3 ) }
    ( run k )
    ( eat m )
    ( nurl_println ( string_data ( vec_at [String] xs 0 ) ) )
    ^ 0
}
