// (AGORA-1677) A push into the Vec a struct's field holds, of a number, of
// another field's number and of a String; a number field handed back, and put
// into a literal of another struct.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Log { ( Vec i ) codes ( Vec String ) lines i n }

: Mark { i n i last }

@ log_new → Log { ^ @ Log { ( vec_new [i] ) ( vec_new [String] ) 0 } }

@ log_add inout Log l i code s text → v {
    ( vec_push [i] . l codes code )
    ( vec_push [i] . l codes . l n )
    ( vec_push [String] . l lines ( string_from text ) )
    = . l n + . l n 1
}

@ log_count Log l → i { ^ . l n }

@ log_mark Log l i last → Mark { ^ @ Mark { . l n last } }

@ main → i {
    : ~ Log l ( log_new )
    ( log_add l 4 `a line long enough for the heap` )
    ( log_add l 5 `another one` )
    : Mark m ( log_mark l 5 )
    ^ - + ( log_count l ) + . m n ( vec_len [i] . l codes ) 8
}
