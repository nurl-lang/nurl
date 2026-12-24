// alloc_cache_every_size.nu — the runtime's cache of freed blocks hands out
// a block that holds what was asked for (AGORA-1729): blocks of 0 to 700
// bytes, allocated, freed and grown in a mixed order, each filled to its last
// byte with its own number and checked before it goes. A block that came back
// too small, or twice, shows as a byte of another one.
//
// Determinism: pure computation from a fixed seed; allocations and frees
// balance.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ fill ( Vec u ) v i n u tag → v {
    : ~ i k ( vec_len [u] v )
    ~ < k n { ( vec_push [u] v tag ) = k + k 1 }
}

@ intact ( Vec u ) v u tag → b {
    : ~ i k ( vec_len [u] v )
    ~ > k 0 {
        = k - k 1
        ? != tag ( vec_at [u] v k ) { ^ F } {}
    }
    ^ T
}

@ main → i {
    : i slots 97
    : ( Vec ( Vec u ) ) live ( vec_with_cap [( Vec u )] slots )
    : ( Vec u ) tags ( vec_with_cap [u] slots )
    : ~ i j 0
    ~ < j slots {
        ( vec_push [( Vec u )] live ( vec_new [u] ) )
        ( vec_push [u] tags # u 0 )
        = j + j 1
    }
    : ~ u64 x 1
    : ~ i bad 0
    : ~ i bytes 0
    : ~ i round 0
    ~ < round 60000 {
        = x + * x 6364136223846793005 1442695040888963407
        : i at % # i >> x 33 slots
        : i n % # i >> x 40 701
        ? ! ( intact ( vec_at [( Vec u )] live at ) ( vec_at [u] tags at ) ) { = bad + bad 1 } {}
        : u tag # u & # i >> x 52 255
        ? == 0 & round 3 {
            // grown in place of made anew: the same buffer through realloc
            : ( Vec u ) old ( vec_at [( Vec u )] live at )
            ( fill old + ( vec_len [u] old ) & n 63 ( vec_at [u] tags at ) )
        } {
            : ( Vec u ) made ( vec_with_cap [u] n )
            ( fill made n tag )
            ( vec_put [( Vec u )] live at made )
            ( vec_put [u] tags at tag )
        }
        // a String of about that length beside it, gone at once
        : String s ( string_with_cap & n 127 )
        ( string_push_char s 65 )
        = bytes + bytes ( string_len s )
        = round + round 1
    }
    = j 0
    ~ < j slots {
        ? ! ( intact ( vec_at [( Vec u )] live j ) ( vec_at [u] tags j ) ) { = bad + bad 1 } {}
        = j + j 1
    }
    ( nurl_println_int bytes )
    ( nurl_println_int bad )
    ^ 0
}
