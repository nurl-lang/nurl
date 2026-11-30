// sort_by over a Vec whose elements are Vecs, on the tail-merge path (a
// sorted prefix with elements appended): the merge's hole record is a
// struct literal with a raw-pointer field `* ( Vec i )` built from a lent
// pointer. A pointer copies as itself: the record once asked for clone glue
// `__nurl_clone_Vec__i*`, no LLVM name, and the module did not link
// (AGORA-1063).
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`

@ main → i {
    : ( Vec ( Vec i ) ) xs ( vec_new [( Vec i )] )
    : ~ i k 0
    ~ < k 100 {
        : ( Vec i ) e ( vec_new [i] )
        ( vec_push [i] e ? < k 80 k - 200 k )
        ( vec_push [i] e k )
        ( vec_push [( Vec i )] xs e )
        = k + k 1
    }
    ( sort_by [( Vec i )] xs \ ( Vec i ) a ( Vec i ) b → i { ^ - ( vec_at [i] a 0 ) ( vec_at [i] b 0 ) } )
    : ~ i ok 1
    : ~ i j 1
    ~ < j ( vec_len [( Vec i )] xs ) {
        ? > ( vec_at [i] ( vec_at [( Vec i )] xs - j 1 ) 0 ) ( vec_at [i] ( vec_at [( Vec i )] xs j ) 0 ) { = ok 0 } {}
        = j + j 1
    }
    ( nurl_println ? == ok 1 `sorted` `NOT SORTED` )
    ( nurl_println_int ( vec_at [i] ( vec_at [( Vec i )] xs 80 ) 0 ) )
    ( nurl_println_int ( vec_at [i] ( vec_at [( Vec i )] xs 99 ) 1 ) )
    ^ 0
}
