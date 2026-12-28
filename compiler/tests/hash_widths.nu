// hash_widths.nu — BLAKE3, BLAKE2b and SHA-512 at every length where their
// vector kernels change what they do.
//
// BLAKE3 takes 64, 32, 16 or 8 chunks at once, then single ones, and folds
// the parents level by level; SHA-512 works out the schedules of four blocks
// together; BLAKE2b keeps the last block apart. Each line is the SHA-256 of
// all digests of a sweep, one after another, computed independently with
// Python's hashlib and the `blake3` package. simd_baseline_agree.sh runs this
// program on every clone.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hash_blake3.nu`
$ `stdlib/std/hash_blake2b.nu`
$ `stdlib/std/hash_sha512.nu`

@ pattern i n → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] n )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u + >> k 8 * k 37 ) = k + k 1 }
    ^ v
}

@ hex_of ( Vec u ) v → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [u] v ) {
        : i x # i ( vec_at [u] v k )
        ( string_push_char out + >> x 4 ? > >> x 4 9 87 48 )
        ( string_push_char out + & x 15 ? > & x 15 9 87 48 )
        = k + k 1
    }
    ^ out
}

@ show s name ( Vec u ) digests → v {
    ( nurl_print name ) ( nurl_print ` ` )
    ( nurl_println ( string_data ( hex_of ( sha256_pure digests ) ) ) )
}

// `f` over the first 0, 1, … n bytes of the pattern.
@ sweep s name i n ( @ ( Vec u ) ( Vec u ) ) f → v {
    : ( Vec u ) data ( vec_new [u] )
    : ( Vec u ) all ( vec_new [u] )
    : ~ i k 0
    ~ <= k n {
        ( vec_extend [u] all ( f data ) )
        ( vec_push [u] data # u + >> k 8 * k 37 )
        = k + k 1
    }
    ( show name all )
}

// Around every whole number of chunks up to 130, so that each size of subtree
// comes with and without a byte behind it.
@ blake3_chunks → v {
    : ( Vec u ) all ( vec_new [u] )
    : ~ i c 1
    ~ <= c 130 {
        : ~ i n - * c 1024 1
        ~ <= n + * c 1024 1 {
            ( vec_extend [u] all ( blake3_pure ( pattern n ) ) )
            = n + n 1
        }
        = c + c 1
    }
    ( show `blake3 chunks` all )
}

// The same bytes in pieces: a subtree starts only where the count of chunks
// before it allows, and what is buffered comes first.
@ blake3_pieces → v {
    : ( Vec u ) data ( pattern 300000 )
    : ( Vec u ) all ( vec_new [u] )
    : ~ i step 1
    ~ < step 200000 {
        : Blake3 h ( blake3_init )
        : ~ i at 0
        : ~ i take step
        ~ < at 300000 {
            : i n ? < take - 300000 at take - 300000 at
            : ( Vec u ) piece ( vec_new [u] )
            ( vec_extend_range [u] piece data at n )
            ( blake3_update h piece )
            = at + at n
            = take + * take 2 1
        }
        ( vec_extend [u] all ( blake3_final h ) )
        = step + * step 3 1
    }
    ( show `blake3 pieces` all )
}

@ main → i {
    ( sweep `blake3` 1100 \ ( Vec u ) d → ( Vec u ) { ^ ( blake3_pure d ) } )
    ( blake3_chunks )
    ( blake3_pieces )
    ( sweep `blake2b` 700 \ ( Vec u ) d → ( Vec u ) { ^ ( blake2b512_pure d ) } )
    ( sweep `sha512` 1200 \ ( Vec u ) d → ( Vec u ) { ^ ( sha512_pure d ) } )
    ( sweep `sha384` 300 \ ( Vec u ) d → ( Vec u ) { ^ ( sha384_pure d ) } )
    ( sweep `sha512/256` 300 \ ( Vec u ) d → ( Vec u ) { ^ ( sha512_256_pure d ) } )
    ( sweep `hmac-sha512` 300 \ ( Vec u ) d → ( Vec u ) { ^ ( hmac_sha512_pure d d ) } )
    ^ 0
}
