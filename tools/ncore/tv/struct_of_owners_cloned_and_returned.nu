// (AGORA-1110) A struct of owners cloned and returned: nurlc's clone helper
// (`__nurl_clone_Pair2`) replaces each owning field with a fresh clone of
// it, so its result is a fresh owned value, proved from the helper's body.

$ `stdlib/core/string.nu`

: Pair2 { String a String b i n }

@ dup Pair2 p → Pair2 { ^ ( mem_dup p ) }

// (for selftest 2p's negatives: a function whose summary calls its result
// fresh while it is the argument itself, taken as a `sink` or lent back)
@ pass sink Pair2 p → Pair2 { ^ p }

@ fwd Pair2 p → Pair2 { ^ p }

@ main → i {
    : Pair2 x @ Pair2 { ( string_from `a string long enough for the heap, one` ) ( string_from `a string long enough for the heap, two` ) 3 }
    : Pair2 y ( dup x )
    : Pair2 z ( pass ( dup y ) )
    : i k . ( fwd z ) n
    ^ - + . y n k 6
}
