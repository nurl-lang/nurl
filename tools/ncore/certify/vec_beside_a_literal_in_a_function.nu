$ `stdlib/core/string.nu`

// AGORA-1296 step 4: a numeric function whose body makes an empty Vec and
// then binds a literal. Freeing the Vec asks that the literal's sweep left it
// allocated (F.sweepL_view_alloc, the blocks split just above it by
// F.BlkSplit.side_succ); the Vec's own sweep frees nothing (F.sweepL_node_nil).
$ `stdlib/core/vec.nu`

@ vlit i n → i {
    : ( Vec i ) v ( vec_new [i] )
    : s a `abc`
    ^ + n ( nurl_str_len a )
}

@ main → i { ^ ( vlit 1 ) }
