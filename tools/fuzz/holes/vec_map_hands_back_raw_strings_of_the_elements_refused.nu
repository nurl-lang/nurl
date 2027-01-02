// vec_map_hands_back_raw_strings_of_the_elements_refused: vec_map gives raw strings of the elements, and the Vec is cleared
// map: §2.11 | A2 | rejected | - | AGORA-2270: vec_map gives raw strings of the elements, and the Vec is cleared
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( string_from `a string that is long enough to own a buffer of its own, and then some more of it, 1234567890` ) )
    : ( Vec s ) o ( vec_map [String s] v \ String p → s { ^ ( string_data p ) } )
    ( vec_clear [String] v )
    ( nurl_println ( vec_at [s] o 0 ) )
    ^ 0
}
