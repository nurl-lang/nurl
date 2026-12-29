// tests/pbf_test.nu — f16 and bf16 weights packed without loss (src/pbf.nu): every
// value of a matrix, read back through the matvecs one column at a time (x a
// row of the identity), is the f16's to the bit — one position, a few, and a
// prefill chunk —; what the format has no code for is in the list; and a
// product over random x is the f16 weight's.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/rng.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`
$ `src/pbf.nu`

: ~ i g_bad 0

@ expect b ok s what → v {
    ? ok { ( nurl_print `  PASS ` ) } { ( nurl_print `  FAIL ` ) = g_bad + g_bad 1 }
    ( nurl_println what )
}

@ half_f b bf i h → f {
    ? bf { ^ # f ( bits_to_f32 << h 16 ) } {}
    : i e & >> h 10 31
    : f m # f & h 1023
    : f a ? == e 0 * m ( pow 2.0 -24.0 ) * + 1024.0 m ( pow 2.0 # f - e 25 )
    ^ ? >= h 32768 - 0.0 a a
}

@ up GpuKit kit ( Vec f ) v → GkBuf {
    : GkBuf b ( gk_dbuf_new kit ( vec_len [f] v ) GK_F32 )
    : b _o ( gk_dbuf_upload kit b v )
    ^ b
}

// W · x over `n` rows of x through the packed weight or the raw one.
@ product GpuKit kit LkW w GkBuf x i rows i cols i n GkBuf sk → ( Vec f ) {
    : GkBuf y ( gk_dbuf_new kit * rows n GK_F32 )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ( Vec f ) out ( vec_zeroed [f] * rows n )
    ? & & ( lk_matvec_sk kit T w 0 x 0 y 0 rows cols n sk ( gk_sm_count kit ) p ) ( lk_run p ) ( gk_dbuf_download kit y out ) {} { = g_bad + g_bad 1 }
    ^ out
}

// What is no number at all is on the list as it is; and a look at a tensor
// tells values that came from bf16 from those that did not.
@ odd_ones → v {
    : ( Vec u ) raw ( vec_new [u] )
    : ( Vec u ) own ( vec_new [u] )
    : ~ Rng r ( rng_seed 7 )
    : ~ i j 0
    ~ < j 8192 {
        : i e << + 6 ( rng_below r 7 ) 10
        : i h ? == j 3 31744 ? == j 9 64513 | e << ( rng_below r 128 ) 3
        : i o | e ( rng_below r 1024 )
        ( vec_push [u] raw & h 255 ) ( vec_push [u] raw >> h 8 )
        ( vec_push [u] own & o 255 ) ( vec_push [u] own >> o 8 )
        = j + j 1
    }
    : ~ ( Vec u ) list ( vec_new [u] )
    ( lk_pbf_misses F ( slice_from_vec [u] raw ) 0 512 0 list )
    : ( Slice u ) lv ( slice_from_vec [u] list )
    : b two == ( vec_len [u] list ) 24
    ( expect & & two == ( slice_u32_le lv ? two 8 0 ) 2139095040 == ( slice_u32_le lv ? two 20 0 ) ( f16_bits_to_f32_bits 64513 ) `an infinity and a NaN are on the list as they are` )
    ( expect & ( lk_pbf_likely ( slice_from_vec [u] raw ) ) ! ( lk_pbf_likely ( slice_from_vec [u] own ) ) `values from bf16 are told from f16's own` )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? & ( gk_ok kit ) != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {} { ( nurl_println `  SKIP no CUDA device` ) ^ 0 }
    ( odd_ones )
    ( nurl_println `  f16 made from bf16` )
    ( packed kit F )
    ( nurl_println `  bf16` )
    ( packed kit T )
    ^ ? == g_bad 0 0 1
}

@ packed GpuKit kit b bf → v {
    : i rows 300
    : i cols 512
    : ~ Rng r ( rng_seed 1941 )
    // f16 made from bf16 (three low bits clear in a normal value): a weight's
    // range, whole groups of zeros, values far below their group's largest
    // (alone, and two such at different depths), values of 2 and more
    : ~ ( Vec u ) raw ( vec_new [u] )
    : ~ ( Vec i ) hs ( vec_new [i] )
    : ~ i k 0
    ~ < k * rows cols {
        : i g / k 32
        : i sg ? < ( rng_below r 2 ) 1 0 32768
        : ~ i h + sg | << + 4 ( rng_below r 9 ) 10 << ( rng_below r 128 ) 3
        : i kind % g 13
        ? == kind 3 { = h 0 } {}
        ? & == kind 5 == % k 32 7 { = h + sg 1 } {}
        ? & == kind 5 == % k 32 9 { = h + sg << 14 10 } {}
        ? & == kind 8 == % k 32 1 { = h + sg << 14 10 } {}
        ? & == kind 8 == % k 32 2 { = h + sg 1 } {}
        ? & == kind 8 == % k 32 3 { = h + sg 5 } {}
        // (values that no bf16 has)
        ? & == kind 2 == % k 32 4 { = h + sg | << 9 10 517 } {}
        ? & == kind 2 == % k 32 5 { = h + sg | << 6 10 1 } {}
        ? & == kind 11 == % k 32 30 { = h + sg | << 17 10 << 77 3 } {}
        // (the same cases in bf16's own bits; a value it has no normal for)
        ? bf {
            = h + sg | << + 113 ( rng_below r 11 ) 7 ( rng_below r 128 )
            ? == kind 3 { = h 0 } {}
            ? & == kind 5 | == % k 32 7 == % k 32 9 { = h + sg | << + 98 % k 32 7 5 } {}
            ? & == kind 8 == % k 32 1 { = h + sg | << 126 7 3 } {}
            ? & == kind 8 == % k 32 2 { = h + sg | << 104 7 77 } {}
            ? & == kind 2 == % k 32 4 { = h + sg | << 60 7 9 } {}
            ? & == kind 11 == % k 32 30 { = h + sg | << 130 7 64 } {}
            ? & == kind 11 == % k 32 31 { = h + sg 3 } {}
            // (a dead neuron: a row, and a column, of next to nothing)
            ? | == / k cols 77 == % k cols 200 { = h + sg | << + 40 % k 9 7 77 } {}
        } {}
        ( vec_push [i] hs h )
        ( vec_push [u] raw & h 255 )
        ( vec_push [u] raw >> h 8 )
        = k + k 1
    }
    : i nb * 2 * rows cols
    : GkBuf wr ( gk_dbuf_new kit / nb 4 GK_F32 )
    : GkBuf wp ( gk_dbuf_new kit / ( lk_pbf_bytes nb ) 4 GK_F32 )
    : GkBuf cnt ( gk_dbuf_new kit / * rows cols 32 GK_F32 )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok ( gk_hbuf_upload_bytes kit ( gk_hbuf_of wr 0 / nb 2 F ) ( slice_from_vec [u] raw ) )
    = ok & & ok ( lk_pbf_pack kit bf ( gk_bbuf_of wr 0 nb ) ( gk_bbuf_of wp 0 ( lk_pbf_bytes nb ) ) 0 cnt cols rows p ) ( lk_run p )
    : ( Vec f ) bad ( vec_zeroed [f] / * rows cols 32 )
    = ok & ok ( gk_dbuf_download kit cnt bad )
    ( expect ok `packed` )
    : ~ ( Vec u ) list ( vec_new [u] )
    : ~ f told 0.0
    = k 0
    ~ < k ( vec_len [f] bad ) {
        ? > ( vec_at [f] bad k ) 0.0 { = told + told ( vec_at [f] bad k ) ( lk_pbf_misses bf ( slice_from_vec [u] raw ) k cols 0 list ) } {}
        = k + k 1
    }
    ( expect & > told 0.0 == # i told / ( vec_len [u] list ) 12 `the list has what the packing left out` )
    : ~ LkW w @ LkW { LK_PBF ( gk_bbuf_of wp 0 ( lk_pbf_bytes nb ) ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf l ( gk_dbuf_new kit / ( vec_len [u] list ) 4 GK_F32 )
    : b _u ( gk_dbuf_upload_bytes kit l ( slice_from_vec [u] list ) )
    = . w aux l
    : ( Vec u ) starts ( lk_pbf_rows list rows )
    : GkBuf at ( gk_dbuf_new kit / ( vec_len [u] starts ) 4 GK_F32 )
    : b _s ( gk_dbuf_upload_bytes kit at ( slice_from_vec [u] starts ) )
    = . w f at
    : LkW h16 @ LkW { ? bf 30 1 ( gk_bbuf_of wr 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_of wr 0 / nb 2 bf ) ( gk_buf_none GK_F32 ) }
    : GkBuf sk ( gk_dbuf_new kit * 16384 ( gk_sm_count kit ) GK_F32 )
    // every value, through each of the kernels
    : ( Vec i ) sizes ( vec_new [i] )
    ( vec_push [i] sizes 1 ) ( vec_push [i] sizes 5 ) ( vec_push [i] sizes 8 ) ( vec_push [i] sizes 13 ) ( vec_push [i] sizes 128 )
    = k 0
    ~ < k ( vec_len [i] sizes ) {
        : i n ( vec_at [i] sizes k )
        : ~ i off 0
        : ~ i wrong 0
        : ~ i c0 0
        // (a few columns' worth is enough for the narrow ones)
        : i upto ? < n 100 * 32 n cols
        ~ < c0 ? < upto cols upto cols {
            : ( Vec f ) xv ( vec_zeroed [f] * n cols )
            : ~ i j 0
            ~ < j n { ( vec_set [f] xv + * j cols % + c0 j cols 1.0 ) = j + j 1 }
            : ( Vec f ) y ( product kit w ( up kit xv ) rows cols n sk )
            = j 0
            ~ < j * n rows {
                : i cc % + c0 / j rows cols
                // (a chunk's weights are f16 on the tensor cores: what bf16 has
                // below its last bit, 2^-24, is rounded to it)
                : f slack ? & bf > n 8 0.00000003 0.0
                ? > ( fabs - ( vec_at [f] y j ) ( half_f bf ( vec_at [i] hs + * % j rows cols cc ) ) ) slack { = wrong + wrong 1 } {}
                = j + j 1
            }
            = c0 + c0 n
        }
        : String m ( string_from `every value back, positions at once: ` )
        ( string_push_int m n )
        ( expect == wrong 0 ( string_data m ) )
        = off + off 1
        = k + k 1
    }
    // the first rows alone, as a cut head's: the list's other rows stay out
    = k 0
    ~ < k ( vec_len [i] sizes ) {
        : i n ( vec_at [i] sizes k )
        : ( Vec f ) xv ( vec_new [f] )
        : ~ i j 0
        ~ < j * n cols { ( vec_push [f] xv - * 2.0 ( rng_u01 r ) 1.0 ) = j + j 1 }
        : GkBuf x ( up kit xv )
        : i few 32
        : ( Vec f ) a ( product kit w x few cols n sk )
        : ( Vec f ) b ( product kit w x rows cols n sk )
        : ~ i wrong 0
        = j 0
        ~ < j * n few {
            ? == ( vec_at [f] a j ) ( vec_at [f] b + * / j few rows % j few ) {} { = wrong + wrong 1 }
            = j + j 1
        }
        : String m ( string_from `a few of its rows alone, positions at once: ` )
        ( string_push_int m n )
        ( expect == wrong 0 ( string_data m ) )
        = k + k 1
    }
    // a product
    = k 0
    ~ < k ( vec_len [i] sizes ) {
        : i n ( vec_at [i] sizes k )
        : ( Vec f ) xv ( vec_new [f] )
        : ~ i j 0
        ~ < j * n cols { ( vec_push [f] xv - * 2.0 ( rng_u01 r ) 1.0 ) = j + j 1 }
        : GkBuf x ( up kit xv )
        : ( Vec f ) a ( product kit w x rows cols n sk )
        : ( Vec f ) b ( product kit h16 x rows cols n sk )
        : ~ f d 0.0
        : ~ f top 0.0
        : ~ i nans 0
        = j 0
        ~ < j * n rows {
            : f e ( fabs - ( vec_at [f] a j ) ( vec_at [f] b j ) )
            ? > e d { = d e } {}
            ? == e e {} { = nans + nans 1 }
            ? > ( fabs ( vec_at [f] b j ) ) top { = top ( fabs ( vec_at [f] b j ) ) } {}
            = j + j 1
        }
        : String m ( string_from `the unpacked weight's product, positions at once: ` )
        ( string_push_int m n )
        // (a chunk's x is f16 on the tensor cores)
        ( expect & & > top 0.0 == nans 0 < d * top ? > n 8 0.001 0.000002 ( string_data m ) )
        = k + k 1
    }
}
