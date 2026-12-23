$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ run sink String e → v {
    : ( Vec String ) d ( vec_new [String] )
    : ~ String a e
    ( vec_push [String] d a )
    = a ( string_from `x` )
    ( vec_clear [String] d )
    ( nurl_println ( string_data e ) )
}

@ main → i { ( run ( string_from `a text long enough to be on the heap, surely` ) ) ^ 0 }
