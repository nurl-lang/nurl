// diag_raw_release_of_what_drops_itself.nu — `unsafe` code that releases by
// hand what the compiler releases frees it twice (docs/MEMORY.md 2.1b). The
// runtime has two releases, `nurl_free` and `nurl_block_free`; each is
// refused of an owned text, through a cast too, of a closure's environment
// and of a closure parameter's.

$ `stdlib/core/string.nu`

unsafe @ text_freed → v {
    : s t ( nurl_str_cat `a` `b` )
    ( nurl_free t )
}

unsafe @ text_block_freed → v {
    : s t ( nurl_str_cat `a` `b` )
    ( nurl_block_free t )
}

unsafe @ text_block_freed_through_a_cast → v {
    : s t ( nurl_str_cat `a` `b` )
    ( nurl_block_free # s # *u t )
}

unsafe @ env_block_freed → i {
    : i k 3
    : ( @ i i ) f \ i x → i { ^ + x k }
    ( nurl_block_free # s # *u f 1 )
    ^ ( f 1 )
}

unsafe @ param_env_block_freed ( @ i i ) f i v → i {
    : i r ( f v )
    ( nurl_block_free # s # *u f 1 )
    ^ r
}

@ main → i { ^ 0 }
