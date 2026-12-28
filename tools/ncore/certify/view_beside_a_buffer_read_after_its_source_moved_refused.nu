// (AGORA-1644) A change of the buffer beside a view asks nothing of what the
// view reads; the view still ends with it.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Reader { s text i pos ( Vec i ) starts }

@ mark inout Reader r → v { ( vec_push [i] . r starts 1 ) }

@ take sink String s → i { ^ ( string_len s ) }

@ main → i {
    : String line ( string_from `three short words` )
    : ~ Reader r @ Reader { ( string_data line ) 0 ( vec_new [i] ) }
    ( mark r )
    : i k ( take line )
    ( nurl_println . r text )
    ^ k
}
