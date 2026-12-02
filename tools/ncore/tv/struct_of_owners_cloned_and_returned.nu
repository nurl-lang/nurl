// (AGORA-1110) A struct of owners cloned and returned: nurlc's clone helper
// (`__nurl_clone_Pair2`) replaces each owning field with a fresh clone of
// it, so its result is a fresh owned value, proved from the helper's body.

$ `stdlib/core/string.nu`

: Pair2 { String a String b i n }

@ dup Pair2 p → Pair2 { ^ ( mem_dup p ) }

@ main → i {
    : Pair2 x @ Pair2 { ( string_from `a string long enough for the heap, one` ) ( string_from `a string long enough for the heap, two` ) 3 }
    : Pair2 y ( dup x )
    ^ - . y n 3
}
