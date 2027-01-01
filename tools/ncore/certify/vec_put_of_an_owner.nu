// AGORA-2244: an element that owns something is stored over another one
// (vec_put, vec_set): it moves into the Vec, and the one it replaces is
// released; out of range, vec_set releases the one it was handed.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Entry { String key i n }

: Table { ( Vec ? Entry ) rows i used }

@ store inout Table t i k sink Entry e → v { ( vec_put [? Entry] . t rows k @ ?Entry { T e } ) }

@ rename ( Vec String ) v i k sink String to → b { ^ ( vec_set [String] v k to ) }

@ main → i {
    : ~ Table t @ Table { ( vec_new [? Entry] ) 0 }
    ( vec_push [? Entry] . t rows @ ?Entry { F } )
    ( store t 0 @ Entry { ( string_from `one` ) 1 } )
    ( store t 0 @ Entry { ( string_from `three` ) 3 } )
    : ( Vec String ) names ( vec_new [String] )
    ( vec_push [String] names ( string_from `a` ) )
    : b in ( rename names 0 ( string_from `bc` ) )
    : b out ( rename names 9 ( string_from `def` ) )
    ( vec_put [String] names 0 ( string_from `ghij` ) )
    ^ ? & & in ! out == 4 ( string_len ( vec_at [String] names 0 ) ) 0 1
}
