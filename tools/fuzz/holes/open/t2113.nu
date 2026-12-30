$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: X { i n String t }

% Drop X { @ drop X h → v { ( nurl_println_int . h n ) } }

@ mk i n → X { ^ @ X { n ( string_from `a text long enough for the heap` ) } }

@ f b c ? X o → i {
    : ( Vec X ) v ( vec_new [X] )
    ?? o { T p → { : ~ X b p ? c { = b ( mk 5 ) } {} ( vec_push [X] v b ) } F → {} }
    ^ ( vec_len [X] v )
}

@ main → i { : ?X q @ ?X { T ( mk 3 ) } ( nurl_println_int ( f F q ) ) ^ 0 }
