// Test: a Vec published once (vec_publish_once) is a copy on cache lines that hold
// nothing else, its control block's and its data's, with the bytes and the length
// of the one that was given; and one that comes second changes nothing.
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`

// (A slot that no module of the library has: std/tls_server.nu lists them.)
: i SLOT 63

@ made i from i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v + from k ) = k + k 1 }
    ^ v
}

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

// SAFETY: what vec_publish_once answers is lent as a Vec, as its callers in the
// library do; it lives as long as the program and is only read here.
unsafe @ main → i {
    ( say `nothing is there at first` == ( once_published SLOT ) 0 )
    : i w ( vec_publish_once [i] SLOT ( made 100 33 ) )
    : ( Vec i ) table # ( Vec i ) w
    : ~ b right == ( vec_len [i] table ) 33
    : ~ i k 0
    ~ < k ( vec_len [i] table ) { = right & right == ( vec_at [i] table k ) + 100 k = k + k 1 }
    ( say `the table has its length and its numbers` right )
    ( say `its control block begins a line` == % w 128 0 )
    ( say `so do its data` == % # i ( vec_data [i] table ) 128 0 )
    ( say `and they are not on one` != / w 128 / # i ( vec_data [i] table ) 128 )
    : i second ( vec_publish_once [i] SLOT ( made 500 7 ) )
    ( say `the first one stays` & == second w & == ( once_published SLOT ) w == ( vec_at [i] table 0 ) 100 )
    // (An empty one is one, too.)
    : ( Vec i ) none # ( Vec i ) ( vec_publish_once [i] 62 ( made 0 0 ) )
    ( say `an empty one` == ( vec_len [i] none ) 0 )
    ^ 0
}
