// (AGORA-1110) A struct with a vector field beside an owner, cloned and
// returned: the clone helper (`__nurl_clone_Wide2`) replaces the String with
// a fresh clone and keeps the v256 as it is, which holds no pointer. The
// parser keeps the field's type without spaces (`<4xi64>`), and the proof
// reads it so. `pass` hands on its parameter's fields, which nurlc clones
// through the clone-if wrapper (`__nurl_cloneif_Wide2`): the wrapper's
// result is fresh.

$ `stdlib/core/string.nu`

: Wide2 { v256 v String s i n }

@ pass Wide2 w i k → Wide2 {
    ? <= k 0 { ^ w } {}
    ^ ( pass @ Wide2 { . w v . w s + . w n 1 } - k 1 )
}

@ main → i {
    : Wide2 x @ Wide2 { ( nurl_v256_set64 1 2 3 4 ) ( string_from `a string long enough for the heap, one` ) 3 }
    : Wide2 y ( pass x 2 )
    ^ - + . y n ( nurl_v256_get64 . y v 3 ) 9
}
