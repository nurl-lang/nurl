// Slices whose elements are options, results or closures, made, replaced,
// matched out of a result and read back.
$ `stdlib/core/string.nu`

: | Er { Bad i Worse }

@ text i n → ?String {
    ? < n 0 { ^ @ ?String { F } } {}
    ^ @ ?String { T ( string_from ( nurl_str_cat `text number ` ( nurl_str_int n ) ) ) }
}

@ size ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ list b full → ![String Er {
    ? full { ^ @ ![String Er { T [String | ( string_from `one` ) ( string_from `three` )] } } {}
    ^ @ ![String Er { F @ Er { Bad 7 } }
}

@ numbers b full → ![i String {
    ? full { ^ @ ![i String { T [i | 1 2 3] } } {}
    ^ @ ![i String { F ( string_from `no numbers` ) }
}

@ show_list b full → v {
    ?? ( list full ) {
        T xs → { ~ x xs { ( nurl_println ( string_data x ) ) } }
        F e → { ( nurl_println_int ?? e { Bad n → n Worse → 0 } ) }
    }
    ?? ( numbers full ) {
        T xs → { ( nurl_println_int . xs length ) }
        F e → { ( nurl_println ( string_data e ) ) }
    }
}

@ main → i {
    : i k 1
    : ~ [? String xs [? String | ( text 1 ) ( text -1 )]
    ( nurl_println_int + ( size . xs 0 ) ( size . xs k ) )
    = xs [? String | ( text 100 ) ( text 2000 )]
    ( nurl_println_int ( size . xs k ) )
    = . xs 0 ( text -1 )
    ( nurl_println_int ( size . xs 0 ) )
    : ~ [! String Er rs [! String Er | @ !String Er { F @ Er { Bad 3 } }]
    = rs [! String Er | @ !String Er { T ( string_from `right` ) } @ !String Er { F @ Er { Worse } }]
    ~ r rs { ( nurl_println ?? r { T s → ( string_data s ) F _ → `wrong` } ) }
    : i add 10
    : ~ [( @ i i ) fs [( @ i i ) | \ i a → i { ^ + a add }]
    = fs [( @ i i ) | \ i a → i { ^ + a add } \ i a → i { ^ * a add }]
    ~ f fs { ( nurl_println_int ( f 4 ) ) }
    ( show_list T )
    ( show_list F )
    ^ 0
}
