// AGORA-1086: a closure handed to a call that moves a binding may read a
// FIELD of its own parameter spelled like that binding. The closure's
// capture scan took `. s a` — `s` a parameter, spelled like the type
// keyword `s` — for a capture of the outer `a`, and the call was refused
// as reading what argument 1 moved. A closure that really reads the moved
// binding is still refused (compiler/tests/borrow_* cover that).
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: Big { String a String b i x }

@ eat sink String t ( @ i Big ) f → i { ^ + ( string_len t ) ( f @ Big { ( string_from `field a` ) ( string_from `field b` ) 3 } ) }

@ main → i {
    // a parameter spelled like a type keyword, a field spelled like the binding
    : String a ( string_from `moved` )
    : i n1 ( eat a \ Big s → i { ^ + ( string_len . s a ) . s x } )
    ( nurl_println_int n1 )
    // the same with an ordinary parameter name
    : String b ( string_from `moved again` )
    : i n2 ( eat b \ Big p → i { ^ ( string_len . p b ) } )
    ( nurl_println_int n2 )
    // the report's shape: arc_free_with's hook reads fields named like the handle
    : ( Arc Big ) a2 ( arc_new [Big] @ Big { ( string_from `one` ) ( string_from `two` ) 1 } )
    ( arc_free_with [Big] a2 \ Big s → v { ( nurl_println ( string_data . s a ) ) ( nurl_println ( string_data . s b ) ) } )
    ^ 0
}
