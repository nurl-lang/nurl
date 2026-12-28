// closure_over_a_borrowing_struct_given_a_new_value_before_it_runs_runs_clean: …run while the owner is as it was, and after the binding has a new value (AGORA-1950).
// map: §7.5 | A2 | runs-clean | - | AGORA-1950: a closure that reads a binding it holds by reference reads what the binding borrows
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

: W { H h i m }

@ len H h → i { ^ ( string_len . h s ) }

@ main → i {
    : ~ W w @ W { @ H { ( mk `a text long enough for the heap` ) 1 } 1 }
    : ~ H b . w h
    : ( @ i ) g \ → i { ^ ( len b ) }
    ( nurl_println_int ( g ) )
    = w @ W { @ H { ( mk `new` ) 1 } 1 }
    = b @ H { ( mk `the third` ) 1 }
    ( nurl_println_int ( g ) )
    ^ 0
}
