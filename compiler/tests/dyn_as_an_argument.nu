// Test: a trait object as an argument of a call, made there or handed back by a
// call, belongs to nobody but that call. What a method lends out of it is copied
// before it goes, what a method makes is the caller's, and a function that hands on
// a method's answer hands on whose it is. Each object says so when it goes.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

% Named [T] { @ num T self → i @ nm T self → String }

// Lends its name.
: Lender { String t i n }

% Named Lender { @ num Lender self → i { ^ . self n } @ nm Lender self → String { ^ . self t } }

% Drop Lender { @ drop Lender r → v { ( nurl_print ` ~` ) ( nurl_print_int . r n ) } }

// Makes one for whoever asks.
: Maker { i n }

% Named Maker { @ num Maker self → i { ^ . self n } @ nm Maker self → String { ^ ( string_from `made for the one who asked` ) } }

// Asks the one it holds.
: Holder { % Named in }

% Named Holder { @ num Holder self → i { ^ ( num . self in ) } @ nm Holder self → String { ^ ( nm . self in ) } }

@ lender i n → Lender { ^ @ Lender { ( string_from `a name that is long enough for the heap` ) n } }

@ object i n → %Named { ^ ( dyn Named ( lender n ) ) }

@ same sink %Named s → %Named { ^ s }

@ number %Named s → i { ^ ( num s ) }

@ name %Named o → String { ^ ( nm o ) }

@ length %Named o → i { ^ ( string_len ( nm o ) ) }

@ line s what String x → v {
    ( nurl_print ` ` ) ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println ( string_data x ) )
}

@ num_line s what i x → v {
    ( nurl_print ` ` ) ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println_int x )
}

@ all → v {
    // What a method lends out of an object that goes with the call.
    : String a ( nm ( dyn Named ( lender 1 ) ) )
    ( line `bound` a )
    : String b ( nm ( object 2 ) )
    ( line `of a call's object` b )
    : ~ String c ( string_new )
    = c ( nm ( dyn Named ( lender 3 ) ) )
    ( line `assigned` c )
    ( line `handed on` ( nm ( dyn Named ( lender 4 ) ) ) )
    ( num_line `asked at once` ( string_len ( nm ( object 5 ) ) ) )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( nm ( dyn Named ( lender 6 ) ) ) )
    ( line `put away` ( vec_at [String] v 0 ) )
    // The object itself, through a function that hands it back.
    ( num_line `handed back` ( number ( same ( dyn Named ( lender 7 ) ) ) ) )
    ( num_line `and one of a call` ( number ( same ( object 8 ) ) ) )
    // Whose the answer is, by the object that is asked.
    : %Named lends ( object 9 )
    : %Named makes ( dyn Named @ Maker { 10 } )
    : String d ( name lends )
    ( line `lent through a function` d )
    : String e ( name makes )
    ( line `made through a function` e )
    ( num_line `lengths` + ( length lends ) ( length makes ) )
    : %Named holds ( dyn Named @ Holder { ( dyn Named @ Maker { 11 } ) } )
    ( line `made, through an object` ( nm holds ) )
    ( line `lent, through one that goes` ( nm ( dyn Named @ Holder { ( object 12 ) } ) ) )
    ( line `made, through one that goes` ( nm ( dyn Named @ Holder { ( dyn Named @ Maker { 13 } ) } ) ) )
    ( nurl_print `at the end:` )
}

@ main → i {
    ( all )
    ( nurl_print `\n` )
    ^ 0
}
