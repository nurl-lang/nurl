// A view stored into a parameter in one arm of a match, of a part that a later arm
// gives a new value: on no path does the parameter hold a view of what is gone. An
// arm between them hands the part's owner on (AGORA-1956).
// map: §2.4 | A2 | runs-clean | - | what ended on one path has not on another
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { String c i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ f inout K k inout ( Vec s ) out i n → v {
    : s t ( string_data . k c )
    ?? n {
        1 → { ( vec_push [s] out t ) }
        2 → { ( vec_push [K] ( vec_new [K] ) k ) }
        _ → { = . k c ( mk 1 ) }
    }
}

@ main → i {
    : ~ K k @ K { ( mk 1 ) 2 }
    : ~ ( Vec s ) out ( vec_new [s] )
    ( f k out ( nurl_argc ) )
    ( nurl_println ( vec_at [s] out 0 ) )
    ^ 0
}
