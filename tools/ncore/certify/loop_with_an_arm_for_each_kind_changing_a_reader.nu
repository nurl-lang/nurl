// A reader of the usual shape: a loop with an arm for each kind of token, each
// arm changing the reader (an `inout` struct) and what it reads into through a
// borrow, and going round again. The kernel checks each arm on a context that
// is built, where it reduced the one before it again for every read
// (AGORA-1599). The arms' exits are still compared with each other, so the
// check grows faster than the arms.
$ `stdlib/core/vec.nu`

: Reader { i at i kind i depth i seen }

@ note ( Vec i ) out i at i kind → v { ( vec_set [i] out at kind ) }

@ scan ( Vec i ) out inout Reader r i n → v {
    ~ < . r at n {
        = . r at + . r at 1
        = . r kind % . r at 8
        ? == . r kind 0 { = . r seen + . r seen 1 ( note out 0 0 ) continue } {}
        ? == . r kind 1 { = . r depth + . r depth 1 ( note out 1 1 ) continue } {}
        ? == . r kind 2 { = . r depth - . r depth 1 ( note out 2 2 ) continue } {}
        ? == . r kind 3 { = . r seen + . r seen 2 ( note out 3 3 ) continue } {}
        ? == . r kind 4 { = . r seen + . r seen 3 ( note out 4 4 ) continue } {}
        ? == . r kind 5 { = . r depth 0 ( note out 5 5 ) continue } {}
        ? == . r kind 6 { = . r seen 0 ( note out 6 6 ) continue } {}
        = . r seen + . r seen 1
        ( note out 7 7 )
    }
}

@ main → i {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [i] out 0 ) = k + k 1 }
    : ~ Reader r @ Reader { 0 0 0 0 }
    ( scan out r 20 )
    ^ 0
}
