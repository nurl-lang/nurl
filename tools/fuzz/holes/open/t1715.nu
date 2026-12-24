$ `stdlib/core/string.nu`

: W { String s }

@ show W x → v { ( nurl_println ( string_data . x s ) ) }

@ same W x → W { ^ x }

@ run sink String e → v {
    : String a e
    : W r ( same @ W { a } )
    ( show r )
}

@ main → i {
    ( run ( string_from `a text long enough to be on the heap, surely` ) )
    ^ 0
}
