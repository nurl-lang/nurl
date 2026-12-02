// (AGORA-1110) A Vec of Strings cloned and returned: the clone helper
// (`__nurl_clone_Vec__String`) clones the buffer with `nurl_vec_clone`,
// whose element cloner (`__nurl_cloneptr_String`) clones each String in
// place, so the result is a fresh owned value, proved from both bodies.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ dup ( Vec String ) v → ( Vec String ) { ^ ( mem_dup v ) }

@ main → i {
    : ( Vec String ) x ( vec_new [String] )
    ( vec_push [String] x ( string_from `a string long enough for the heap, one` ) )
    : ( Vec String ) y ( dup x )
    ^ - ( vec_len [String] y ) 1
}
