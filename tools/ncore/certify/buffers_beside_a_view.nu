// (AGORA-1644) A reader that holds the numbers it reads beside the buffers it
// fills: a change of one of its buffers, two fields in, is no change of what
// its slice views, in a function handed the reader too. The slice's own
// length is read where it bounds a loop.
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Reader { s text i pos ( Vec i ) starts ( Vec i ) lens }

@ mark inout Reader r i at i n → v {
    ( vec_push [i] . r starts at )
    ( vec_push [i] . r lens n )
    = . r pos + at n
}

@ again inout Reader r → v {
    ( vec_clear [i] . r starts )
    ( vec_clear [i] . r lens )
    = . r pos 0
}

@ runs inout Reader r → i {
    : i n ( nurl_str_len . r text )
    : ~ i from 0
    : ~ i k 0
    ~ < k n {
        ? == from k { ( mark r from - k from ) } {}
        = from + from 2
        = k + k 1
    }
    ^ ( vec_len [i] . r starts )
}

@ span ( Slice i ) v → i {
    : ~ i k 0
    ~ < k . v len { = k + k 1 }
    ^ k
}

@ main → i {
    : ( Vec i ) src ( vec_new [i] )
    ( vec_push [i] src 4 )
    ( vec_push [i] src 5 )
    : String line ( string_from `three short words` )
    : ~ Reader r @ Reader { ( string_data line ) 0 ( vec_new [i] ) ( vec_new [i] ) }
    : i n ( runs r )
    ( again r )
    ^ - - + n ( vec_len [i] . r lens ) 1 - ( span ( slice_from_vec [i] src ) ) 2
}
