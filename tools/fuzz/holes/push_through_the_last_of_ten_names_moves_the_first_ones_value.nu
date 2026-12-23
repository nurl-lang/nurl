// push_through_the_last_of_ten_names_moves_the_first_ones_value: each name reads
// the one before it, or owns a value of its own. The push through the last one moves
// the first one's buffer under a view of it, ten names away.
// map: §2.10 | A3 | rejected | - | what is done through a value owned on some runs reaches what it reads, however many names lead there
$ `stdlib/core/string.nu`

@ mk s x → String { ^ ( string_from x ) }

@ f i p → i {
    : ~ String y0 ( mk `the text that is viewed here` )
    : ~ String y1 ? == p 1 ( mk `own` ) y0
    : ~ String y2 ? == p 2 ( mk `own` ) y1
    : ~ String y3 ? == p 3 ( mk `own` ) y2
    : ~ String y4 ? == p 4 ( mk `own` ) y3
    : ~ String y5 ? == p 5 ( mk `own` ) y4
    : ~ String y6 ? == p 6 ( mk `own` ) y5
    : ~ String y7 ? == p 7 ( mk `own` ) y6
    : ~ String y8 ? == p 8 ( mk `own` ) y7
    : ~ String y9 ? == p 9 ( mk `own` ) y8
    : ~ String y10 ? == p 10 ( mk `own` ) y9
    : s v ( string_data y0 )
    ( string_push_str y10 ` and a text long enough that the buffer moves to another place` )
    ^ ( nurl_str_len v )
}

@ main → i { ^ ? > ( f 0 ) 0 0 1 }
