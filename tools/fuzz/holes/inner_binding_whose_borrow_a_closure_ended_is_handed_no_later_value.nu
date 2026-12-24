// inner_binding_whose_borrow_a_closure_ended_is_handed_no_later_value: `e` borrows `m`, which outlives it.
// The closure gives `m` another value: the borrow ends there. The next store hands
// what the closure made to no one.
// map: §7.6 | A2 | rejected | - | the old value of an owner goes to a binding that still reads it, not to one whose borrow has ended (AGORA-1668)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int k ) ) ) }

@ run ( @ v ) f → v { ( f ) }

@ f b c → v {
    : ~ String m ( mk 1 )
    {
        : String e ? c m ( mk 2 )
        : ( @ v ) k \ → v { = m ( mk 3 ) }
        ( run k )
        = m ( mk 4 )
        ( nurl_println ( string_data e ) )
    }
}

@ main → i {
    ( f T )
    ( f F )
    ^ 0
}
