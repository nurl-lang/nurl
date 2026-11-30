// overaligned_elements_in_a_collection_read_back_runs_clean: elements aligned above 8 — a struct with a v128, a v256 and a v512 field and an owned String, and bare v256 / v512 values — in a `Vec` (pushed past several growths, inserted, removed, cloned), a `Deque` (wrapped around its ring) and a `HashMap` (rehashed), each read back and dropped with every lane, name and tag compared. A collection's buffer is aligned to 16, as every heap block is; an element access claims that, not the 32 or 64 the type's layout has (AGORA-1066). Checked in the default build too: the sanitizer's allocator aligns blocks differently and hides the fault.
// map: B8 | B | runs-clean | - | guard: Vec / Deque / HashMap elements aligned to 16, 32 or 64 are stored and read with the alignment their buffer has (AGORA-1066)
// check: default-build
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/hashmap.nu`

: Wide { v128 a v256 b v512 c String name i tag }

@ make i k → Wide {
    ^ @ Wide {
        ( nurl_v128_set64 + k 1 + k 2 )
        ( nurl_v256_set64 + k 3 + k 4 + k 5 + k 6 )
        ( nurl_v512_join256 ( nurl_v256_set64 + k 7 + k 8 + k 9 + k 10 ) ( nurl_v256_set64 + k 11 + k 12 + k 13 + k 14 ) )
        ( string_from `a name long enough to live on the heap, not inline` )
        k
    }
}

// 0 when every lane, the name and the tag are the ones make k wrote.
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

@ wide512 i k → v512 {
    ^ ( nurl_v512_join256 ( nurl_v256_set64 k + k 1 + k 2 + k 3 ) ( nurl_v256_set64 + k 4 + k 5 + k 6 + k 7 ) )
}

@ bad512 v512 x i k → i {
    : ~ i e 0
    : ~ i j 0
    ~ < j 4 {
        ? != # i ( nurl_v256_get64 ( nurl_v512_lo256 x ) j ) + k j { = e + e 1 } {}
        ? != # i ( nurl_v256_get64 ( nurl_v512_hi256 x ) j ) + + k 4 j { = e + e 1 } {}
        = j + j 1
    }
    ^ e
}

// `simd`: the AVX2 clone, whose 32- and 64-byte vector moves are the
// ones an over-claimed alignment turns into aligned moves.
simd @ round i base → i {
    : ~ i e 0
    : i n 37
    // Vec: pushed through several growths, one inserted at the front and
    // taken out again, a clone read whole.
    : ( Vec Wide ) v ( vec_new [Wide] )
    : ( Vec v512 ) vz ( vec_new [v512] )
    : ( Vec v256 ) vy ( vec_new [v256] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [Wide] v ( make + base k ) )
        ( vec_push [v512] vz ( wide512 + base k ) )
        ( vec_push [v256] vy ( nurl_v256_set64 + base k 0 0 + base k ) )
        = k + k 1
    }
    : b _ins ( vec_insert [Wide] v 0 ( make 7 ) )
    ?? ( vec_remove [Wide] v 0 ) { T w → { = e + e ( bad w 7 ) } F → { = e + e 1 } }
    : ( Vec Wide ) cl ( vec_clone [Wide] v )
    = k 0
    ~ < k n {
        = e + e ( bad ( vec_at [Wide] cl k ) + base k )
        = e + e ( bad512 ( vec_at [v512] vz k ) + base k )
        ? != # i ( nurl_v256_get64 ( vec_at [v256] vy k ) 3 ) + base k { = e + e 1 } {}
        = k + k 1
    }
    // Deque: pushed at both ends so its ring wraps, then drained in order.
    : ( Deque Wide ) d ( deque_new [Wide] )
    = k 0
    ~ < k n {
        ( deque_push_back [Wide] d ( make + base k ) )
        ( deque_push_front [Wide] d ( make - base k ) )
        = k + k 1
    }
    = k - n 1
    ~ >= k 0 {
        ?? ( deque_pop_front [Wide] d ) { T w → { = e + e ( bad w - base k ) } F → { = e + e 1 } }
        = k - k 1
    }
    = k 0
    ~ < k n {
        ?? ( deque_pop_front [Wide] d ) { T w → { = e + e ( bad w + base k ) } F → { = e + e 1 } }
        = k + k 1
    }
    // HashMap: grown through its rehashes, every key read back.
    : ( HashMap i Wide ) m ( map_new [i Wide] )
    = k 0
    ~ < k n {
        : ?Wide _old ( map_set [i Wide] m k ( make + base k ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
        = k + k 1
    }
    = k 0
    ~ < k n {
        ?? ( map_get [i Wide] m k \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) { T w → { = e + e ( bad w + base k ) } F → { = e + e 1 } }
        = k + k 1
    }
    ^ e
}

@ main → i {
    : ~ i e 0
    : ~ i r 0
    ~ < r 12 {
        // A short-lived String between rounds moves the next blocks'
        // addresses, so every residue mod 32 and 64 is met.
        : String pad ( string_from `pad` )
        = e + e ( round * r 1000 )
        = r + r 1
    }
    ? == e 0 { ( nurl_println `every element read back whole` ) } { ( nurl_eprintln `probe check failed: an element read from the wrong place` ) }
    ^ 0
}
