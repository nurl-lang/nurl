// The selftest's program outside C.Elab's subset (formal/C/Elab.lean): a Vec
// of Strings given an owner through a `: ~` cursor over it, which the
// translator moves by the cursor's owner (`__mv_operand`) and C.Elab
// refuses (stricter). The verified checker accepts it, so its bundle's term
// is the translator's, and its ledger row the one a downgraded bundle must
// have (nurl-cert_test.sh, parts 1 and 2).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    : String o ( string_from `a string held in a Vec of Strings` )
    : ~ String s o
    ( vec_push [String] t s )
    ^ ( vec_len [String] t )
}
