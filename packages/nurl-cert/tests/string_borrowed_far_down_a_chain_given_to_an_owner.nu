// (AGORA-1105) A borrowed String handed down twelve `use` bindings, then
// given to an owner: nurlc copies it there. The chain is longer than the
// translator follows, so the function is assumed with that reason.
$ `stdlib/core/string.nu`

@ keep String a0 → i {
    : String a1 a0
    : String a2 a1
    : String a3 a2
    : String a4 a3
    : String a5 a4
    : String a6 a5
    : String a7 a6
    : String a8 a7
    : String a9 a8
    : String a10 a9
    : String a11 a10
    : String a12 a11
    : ~ String o ( string_from `a string long enough for the heap, own` )
    = o a12
    ^ ( string_len o )
}

@ main → i {
    : String s ( string_from `a string long enough for the heap, one` )
    ^ ( keep s )
}
