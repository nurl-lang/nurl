// Values aligned above 8 — a struct with a v128, a v256 and a v512 field
// and an owned String — through every kind of glue nurlc writes for a
// type: drop and clone glue, an element's drop, an option, an enum
// payload, a closure's capture, a channel's slot, a BTree node, a sort's
// moves, a panic's unwind. Each is read back and compared; a glue access
// that claimed the type's 32- or 64-byte alignment on 16-byte storage
// faults in a `simd` (AVX) body (AGORA-1066).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/panic.nu`

: Wide { v128 a v256 b v512 c String name i tag }

: Holder { Wide w String label }

: | Shape { Dot Solid Wide Twin Wide i }

@ make i k → Wide {
    ^ @ Wide {
        ( nurl_v128_set64 + k 1 + k 2 )
        ( nurl_v256_set64 + k 3 + k 4 + k 5 + k 6 )
        ( nurl_v512_join256 ( nurl_v256_set64 + k 7 + k 8 + k 9 + k 10 ) ( nurl_v256_set64 + k 11 + k 12 + k 13 + k 14 ) )
        ( string_from `a name long enough to live on the heap, not inline` )
        k
    }
}

@ bad Wide w i k → i {
    : ~ i e 0
    ? != # i ( nurl_v128_get64 . w a 0 ) + k 1 { = e + e 1 } {}
    ? != # i ( nurl_v128_get64 . w a 1 ) + k 2 { = e + e 1 } {}
    : ~ i j 0
    ~ < j 4 {
        ? != # i ( nurl_v256_get64 . w b j ) + + k 3 j { = e + e 1 } {}
        ? != # i ( nurl_v256_get64 ( nurl_v512_lo256 . w c ) j ) + + k 7 j { = e + e 1 } {}
        ? != # i ( nurl_v256_get64 ( nurl_v512_hi256 . w c ) j ) + + k 11 j { = e + e 1 } {}
        = j + j 1
    }
    ? != ( string_len . w name ) 50 { = e + e 1 } {}
    ? != . w tag k { = e + e 1 } {}
    ^ e
}

@ shape_bad Shape s i k → i {
    ?? s {
        Dot → { ^ 1 }
        Solid w → { ^ ( bad w k ) }
        Twin w n → { ^ + ( bad w k ) ? == n k 0 1 }
    }
}

@ boom i k → v {
    : Wide held ( make k )
    ? > k -1 { ( nurl_panic `unwound with a wide value held` ) } {}
}

// A BTree's nodes, split as it grows. (Not in the `simd` body: a
// recursive generic taking a wide struct by value is not inlined there,
// and its out-of-line call crosses feature sets — AGORA-1092.)
@ bt_round i k → i {
    : ~ i e 0
    : ~ i j 0
    : ( BTree i Wide ) bt ( btree_new [i Wide] )
    = j 0
    ~ < j 40 {
        : ?Wide _old ( btree_set [i Wide] bt j ( make + k j ) \ i x i y → i { ^ - x y } )
        = j + j 1
    }
    = j 0
    ~ < j 40 {
        ?? ( btree_get [i Wide] bt j \ i x i y → i { ^ - x y } ) { T w → { = e + e ( bad w + k j ) } F → { = e + e 1 } }
        = j + j 1
    }
    ^ e
}

simd @ round i k → i {
    : ~ i e 0
    // options and enum payloads
    : ?Wide o @ ?Wide { T ( make k ) }
    ?? o { T w → { = e + e ( bad w k ) } F → { = e + e 1 } }
    : Shape sh @ Shape { Twin ( make + k 1 ) + k 1 }
    = e + e ( shape_bad sh + k 1 )
    // a struct holding one, cloned deep
    : Holder p @ Holder { ( make + k 2 ) ( string_from `label` ) }
    : Holder q ( mem_dup p )
    = e + e ( bad . q w + k 2 )
    // a closure's capture
    : Wide cw ( make + k 3 )
    : ( @ i ) f \ → i { ^ ( bad cw + k 3 ) }
    = e + e ( f )
    // a Vec of them, sorted (moves through the sort's hole) and cloned
    : ( Vec Wide ) v ( vec_new [Wide] )
    : ~ i j 0
    ~ < j 24 {
        ( vec_push [Wide] v ( make - + k 100 j ) )
        = j + j 1
    }
    ( sort_by [Wide] v \ Wide x Wide y → i { ^ - . x tag . y tag } )
    = j 0
    ~ < j 24 {
        = e + e ( bad ( vec_at [Wide] v j ) + + k 77 j )
        = j + j 1
    }
    // shared handles
    : ( Box Wide ) bx ( box_new [Wide] ( make + k 4 ) )
    = e + e ( bad ( box_get [Wide] bx ) + k 4 )
    : ( Rc Wide ) r ( rc_new [Wide] ( make + k 5 ) )
    = e + e ( bad ( rc_get [Wide] r ) + k 5 )
    : ( Arc Wide ) ar ( arc_new [Wide] ( make + k 6 ) )
    = e + e ( bad ( arc_get [Wide] ar ) + k 6 )
    : ( Locked Wide ) l ( locked_new [Wide] ( make + k 7 ) )
    = e + e ( bad ( locked_get [Wide] l ) + k 7 )
    : ( RwLocked Wide ) rw ( rw_new [Wide] ( make + k 8 ) )
    {
        : ( RGuard Wide ) g ( rw_read [Wide] rw )
        = e + e ( bad ( rguard_get [Wide] g ) + k 8 )
    }
    // a channel's slots
    : ( Channel Wide ) ch ( chan_new [Wide] )
    : b _s1 ( chan_send [Wide] ch ( make + k 9 ) )
    : b _s2 ( chan_send [Wide] ch ( make + k 10 ) )
    ?? ( chan_recv [Wide] ch ) { T w → { = e + e ( bad w + k 9 ) } F → { = e + e 1 } }
    ?? ( chan_recv [Wide] ch ) { T w → { = e + e ( bad w + k 10 ) } F → { = e + e 1 } }
    // a panic unwinding past a held value
    : !v PanicInfo pr ( recover \ → v { ( boom k ) } )
    ^ e
}

@ main → i {
    : ~ i e 0
    : ~ i r 0
    ~ < r 8 {
        : String pad ( string_from `pad` )
        = e + e ( round * r 1000 )
        = e + e ( bt_round * r 1000 )
        = r + r 1
    }
    ( nurl_println_int e )
    ^ 0
}
