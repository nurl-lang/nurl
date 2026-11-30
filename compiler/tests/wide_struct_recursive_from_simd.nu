// A function whose signature carries a wide vector (a struct holding a v256
// or v512) is inlined, so that no call crosses between functions compiled
// for different feature sets. One that recurses keeps a call the inliner
// cannot remove: called from a `simd` body's AVX2 clone, it passed the
// v256 in a ymm register to a baseline body that read two xmm ones, and
// every argument after it was wrong (AGORA-1092: btree_set of such a
// struct faulted). A call on such a cycle now crosses by pointer. Here: a generic
// of the program's own that recurses, and two functions that recurse
// through each other — each from a `simd` body, each value checked. (The
// BTree case is the hole probe
// recursive_generic_over_a_wide_struct_called_from_simd_runs_clean: its
// nodes hold the struct in heap blocks aligned to 16, whose wide loads are
// AGORA-1066's to fix.)
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Wide { v128 a v256 b v512 c String name i tag }

@ wide i j → Wide {
    ^ @ Wide { ( nurl_v128_set64 j j ) ( nurl_v256_set64 j + j 1 + j 2 + j 3 ) ( nurl_v512_bcast64 j ) ( string_from `xx` ) j }
}

// The sum of the fields a Wide carries, as integers.
@ wsum Wide w → i {
    ^ + + + ( nurl_v256_get64 . w b 3 ) ( nurl_v256_get64 ( nurl_v512_hi256 . w c ) 3 ) ( nurl_v128_get64 . w a 1 ) . w tag
}

// Recursion of the program's own over the struct, by value both ways.
@ deep [T] Wide w i n T x → Wide {
    ? <= n 0 { ^ w } {}
    : Wide next @ Wide { . w a . w b . w c . w name + . w tag 1 }
    ^ ( deep [T] next - n 1 x )
}

// …and through each other.
@ ping Wide w i n → Wide {
    ? <= n 0 { ^ w } {}
    ^ ( pong @ Wide { . w a . w b . w c . w name + . w tag 2 } - n 1 )
}

@ pong Wide w i n → Wide {
    ? <= n 0 { ^ w } {}
    ^ ( ping @ Wide { . w a . w b . w c . w name + . w tag 3 } - n 1 )
}

simd @ go → i {
    ( nurl_println_int . ( deep [i] ( wide 5 ) 30 0 ) tag )
    ( nurl_println_int ( wsum ( deep [i] ( wide 7 ) 12 0 ) ) )
    ( nurl_println_int . ( ping ( wide 1 ) 9 ) tag )
    ^ 0
}

@ main → i { ^ ( go ) }
