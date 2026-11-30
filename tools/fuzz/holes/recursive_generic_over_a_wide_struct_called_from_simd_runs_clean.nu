// recursive_generic_over_a_wide_struct_called_from_simd_runs_clean: `btree_set` of a struct holding a v128, a v256 and a v512, from a `simd` function — the recursive `__bt_insert_nonfull` takes and returns the struct by value.
// Guard for AGORA-1092: a function whose signature carries a wide vector is `alwaysinline`, so no call crosses between feature sets; a recursive one keeps a call the inliner cannot remove. Inlined into the `simd` body's AVX2 clone, its recursion called the baseline function with the v256 in a ymm register where the callee read two xmm ones, and every argument after it was wrong. Such a function on a cycle of them is now split at module end into a pointer body (`.vabi`) under a spilling wrapper, and its calls on the cycle go to the others' pointer bodies, so a call left in a cycle is by pointer, with one layout under every feature set; every other function compiles as before.
// main c3c4505: accepted, SIGSEGV in __bt_insert_nonfull__fp4__i64__Wide (ASan: SEGV on a zero-page read).
// map: §7.2 | B | runs-clean | - | AGORA-1092 guard: a recursive generic over a wide-vector struct called from a `simd` body passes its arguments right
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`

: Wide { v128 a v256 b v512 c String name i tag }

simd @ go → i {
    : ( BTree i Wide ) bt ( btree_new [i Wide] )
    : ~ i j 0
    ~ < j 40 {
        : ?Wide _old ( btree_set [i Wide] bt j @ Wide { ( nurl_v128_set64 j j ) ( nurl_v256_set64 j j j j ) ( nurl_v512_bcast64 j ) ( string_from `xx` ) j } \ i x i y → i { ^ - x y } )
        = j + j 1
    }
    ( nurl_println_int ( btree_len [i Wide] bt ) )
    ^ 0
}

@ main → i { ^ ( go ) }
