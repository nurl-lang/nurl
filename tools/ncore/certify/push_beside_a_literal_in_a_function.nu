// AGORA-1296: a function that pushes to a Vec and binds a literal beside
// it. The Vec is read through F.ownVec and F.takeVal, its drop guard
// computes over its elements (List.all_cons), and a Vec of numbers sweeps
// nothing (F.sweepL_node_int_cons, F.sweepL_node_nil).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ plit i n → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : s a `abc`
    ^ + n + ( nurl_str_len a ) ( vec_len [i] v )
}

@ main → i { ^ ( plit 1 ) }
