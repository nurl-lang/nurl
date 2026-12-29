// packages/nurllama/src/wscpu.nu — a matrix's rows multiplied where they lie.
//
// While the matrices a device has no room for stream to it (wstream.nu), the
// bus takes what it can of them and leaves a part of the memory's rate over.
// The CPU's part of each matrix is its last rows: they are never copied, and
// a few threads multiply them in RAM. The values are the row's own, the
// input's in f32.
//
//   ( wc_rows w x r0 nr cols )   → ( Vec f32 )   rows r0 … of q8_0 rows as the
//                                                kernels have them (scales, then
//                                                quants) times the 16 columns of
//                                                x ([k][16]): [row][16]
//   ( wc_pool nt )               → WcPool        nt threads that wait for work
//   ( wc_send p mem x r0 nr cols )               rows for them, in pieces
//   ( wc_wait p out )            → b             … all done, into out ([row][16])

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `deps/gpu/src/gpu.nu`

// The positions a product takes; fewer are filled up with zeros (it is the
// weights' way through the memory that takes the time, not the arithmetic).
: i WC_POS 16

// Values of a row at a time: its floats and the input's stay in the caches.
: i WC_K 2048

// Rows a thread takes at once.
: i WC_PIECE 64

// Rows r … r + 3 of `w` (n floats each) times the 16 columns of `x`, onto
// `acc`: 64 sums the compiler keeps in eight registers.
simd @ __wc_ker ( Slice f32 ) w ( Slice f32 ) x i n ( Slice f32 ) acc → v {
    ? & & >= ( slice_len [f32] w ) * 4 n >= ( slice_len [f32] x ) * 16 n >= ( slice_len [f32] acc ) 64 {} { ^ }
    : ( Slice f32 ) w0 ( slice_window [f32] w * 0 n n )
    : ( Slice f32 ) w1 ( slice_window [f32] w * 1 n n )
    : ( Slice f32 ) w2 ( slice_window [f32] w * 2 n n )
    : ( Slice f32 ) w3 ( slice_window [f32] w * 3 n n )
    : ~ f32 a0_0 ( slice_at [f32] acc 0 )
    : ~ f32 a0_1 ( slice_at [f32] acc 1 )
    : ~ f32 a0_2 ( slice_at [f32] acc 2 )
    : ~ f32 a0_3 ( slice_at [f32] acc 3 )
    : ~ f32 a0_4 ( slice_at [f32] acc 4 )
    : ~ f32 a0_5 ( slice_at [f32] acc 5 )
    : ~ f32 a0_6 ( slice_at [f32] acc 6 )
    : ~ f32 a0_7 ( slice_at [f32] acc 7 )
    : ~ f32 a0_8 ( slice_at [f32] acc 8 )
    : ~ f32 a0_9 ( slice_at [f32] acc 9 )
    : ~ f32 a0_10 ( slice_at [f32] acc 10 )
    : ~ f32 a0_11 ( slice_at [f32] acc 11 )
    : ~ f32 a0_12 ( slice_at [f32] acc 12 )
    : ~ f32 a0_13 ( slice_at [f32] acc 13 )
    : ~ f32 a0_14 ( slice_at [f32] acc 14 )
    : ~ f32 a0_15 ( slice_at [f32] acc 15 )
    : ~ f32 a1_0 ( slice_at [f32] acc 16 )
    : ~ f32 a1_1 ( slice_at [f32] acc 17 )
    : ~ f32 a1_2 ( slice_at [f32] acc 18 )
    : ~ f32 a1_3 ( slice_at [f32] acc 19 )
    : ~ f32 a1_4 ( slice_at [f32] acc 20 )
    : ~ f32 a1_5 ( slice_at [f32] acc 21 )
    : ~ f32 a1_6 ( slice_at [f32] acc 22 )
    : ~ f32 a1_7 ( slice_at [f32] acc 23 )
    : ~ f32 a1_8 ( slice_at [f32] acc 24 )
    : ~ f32 a1_9 ( slice_at [f32] acc 25 )
    : ~ f32 a1_10 ( slice_at [f32] acc 26 )
    : ~ f32 a1_11 ( slice_at [f32] acc 27 )
    : ~ f32 a1_12 ( slice_at [f32] acc 28 )
    : ~ f32 a1_13 ( slice_at [f32] acc 29 )
    : ~ f32 a1_14 ( slice_at [f32] acc 30 )
    : ~ f32 a1_15 ( slice_at [f32] acc 31 )
    : ~ f32 a2_0 ( slice_at [f32] acc 32 )
    : ~ f32 a2_1 ( slice_at [f32] acc 33 )
    : ~ f32 a2_2 ( slice_at [f32] acc 34 )
    : ~ f32 a2_3 ( slice_at [f32] acc 35 )
    : ~ f32 a2_4 ( slice_at [f32] acc 36 )
    : ~ f32 a2_5 ( slice_at [f32] acc 37 )
    : ~ f32 a2_6 ( slice_at [f32] acc 38 )
    : ~ f32 a2_7 ( slice_at [f32] acc 39 )
    : ~ f32 a2_8 ( slice_at [f32] acc 40 )
    : ~ f32 a2_9 ( slice_at [f32] acc 41 )
    : ~ f32 a2_10 ( slice_at [f32] acc 42 )
    : ~ f32 a2_11 ( slice_at [f32] acc 43 )
    : ~ f32 a2_12 ( slice_at [f32] acc 44 )
    : ~ f32 a2_13 ( slice_at [f32] acc 45 )
    : ~ f32 a2_14 ( slice_at [f32] acc 46 )
    : ~ f32 a2_15 ( slice_at [f32] acc 47 )
    : ~ f32 a3_0 ( slice_at [f32] acc 48 )
    : ~ f32 a3_1 ( slice_at [f32] acc 49 )
    : ~ f32 a3_2 ( slice_at [f32] acc 50 )
    : ~ f32 a3_3 ( slice_at [f32] acc 51 )
    : ~ f32 a3_4 ( slice_at [f32] acc 52 )
    : ~ f32 a3_5 ( slice_at [f32] acc 53 )
    : ~ f32 a3_6 ( slice_at [f32] acc 54 )
    : ~ f32 a3_7 ( slice_at [f32] acc 55 )
    : ~ f32 a3_8 ( slice_at [f32] acc 56 )
    : ~ f32 a3_9 ( slice_at [f32] acc 57 )
    : ~ f32 a3_10 ( slice_at [f32] acc 58 )
    : ~ f32 a3_11 ( slice_at [f32] acc 59 )
    : ~ f32 a3_12 ( slice_at [f32] acc 60 )
    : ~ f32 a3_13 ( slice_at [f32] acc 61 )
    : ~ f32 a3_14 ( slice_at [f32] acc 62 )
    : ~ f32 a3_15 ( slice_at [f32] acc 63 )
    : ~ i k 0
    ~ < k n {
        // (one check for the sixteen)
        : ( Slice f32 ) xk ( slice_window [f32] x * 16 k 16 )
        : f32 x0 ( slice_at [f32] xk 0 )
        : f32 x1 ( slice_at [f32] xk 1 )
        : f32 x2 ( slice_at [f32] xk 2 )
        : f32 x3 ( slice_at [f32] xk 3 )
        : f32 x4 ( slice_at [f32] xk 4 )
        : f32 x5 ( slice_at [f32] xk 5 )
        : f32 x6 ( slice_at [f32] xk 6 )
        : f32 x7 ( slice_at [f32] xk 7 )
        : f32 x8 ( slice_at [f32] xk 8 )
        : f32 x9 ( slice_at [f32] xk 9 )
        : f32 x10 ( slice_at [f32] xk 10 )
        : f32 x11 ( slice_at [f32] xk 11 )
        : f32 x12 ( slice_at [f32] xk 12 )
        : f32 x13 ( slice_at [f32] xk 13 )
        : f32 x14 ( slice_at [f32] xk 14 )
        : f32 x15 ( slice_at [f32] xk 15 )
        : f32 v0 ( slice_at [f32] w0 k )
        = a0_0 + a0_0 * v0 x0
        = a0_1 + a0_1 * v0 x1
        = a0_2 + a0_2 * v0 x2
        = a0_3 + a0_3 * v0 x3
        = a0_4 + a0_4 * v0 x4
        = a0_5 + a0_5 * v0 x5
        = a0_6 + a0_6 * v0 x6
        = a0_7 + a0_7 * v0 x7
        = a0_8 + a0_8 * v0 x8
        = a0_9 + a0_9 * v0 x9
        = a0_10 + a0_10 * v0 x10
        = a0_11 + a0_11 * v0 x11
        = a0_12 + a0_12 * v0 x12
        = a0_13 + a0_13 * v0 x13
        = a0_14 + a0_14 * v0 x14
        = a0_15 + a0_15 * v0 x15
        : f32 v1 ( slice_at [f32] w1 k )
        = a1_0 + a1_0 * v1 x0
        = a1_1 + a1_1 * v1 x1
        = a1_2 + a1_2 * v1 x2
        = a1_3 + a1_3 * v1 x3
        = a1_4 + a1_4 * v1 x4
        = a1_5 + a1_5 * v1 x5
        = a1_6 + a1_6 * v1 x6
        = a1_7 + a1_7 * v1 x7
        = a1_8 + a1_8 * v1 x8
        = a1_9 + a1_9 * v1 x9
        = a1_10 + a1_10 * v1 x10
        = a1_11 + a1_11 * v1 x11
        = a1_12 + a1_12 * v1 x12
        = a1_13 + a1_13 * v1 x13
        = a1_14 + a1_14 * v1 x14
        = a1_15 + a1_15 * v1 x15
        : f32 v2 ( slice_at [f32] w2 k )
        = a2_0 + a2_0 * v2 x0
        = a2_1 + a2_1 * v2 x1
        = a2_2 + a2_2 * v2 x2
        = a2_3 + a2_3 * v2 x3
        = a2_4 + a2_4 * v2 x4
        = a2_5 + a2_5 * v2 x5
        = a2_6 + a2_6 * v2 x6
        = a2_7 + a2_7 * v2 x7
        = a2_8 + a2_8 * v2 x8
        = a2_9 + a2_9 * v2 x9
        = a2_10 + a2_10 * v2 x10
        = a2_11 + a2_11 * v2 x11
        = a2_12 + a2_12 * v2 x12
        = a2_13 + a2_13 * v2 x13
        = a2_14 + a2_14 * v2 x14
        = a2_15 + a2_15 * v2 x15
        : f32 v3 ( slice_at [f32] w3 k )
        = a3_0 + a3_0 * v3 x0
        = a3_1 + a3_1 * v3 x1
        = a3_2 + a3_2 * v3 x2
        = a3_3 + a3_3 * v3 x3
        = a3_4 + a3_4 * v3 x4
        = a3_5 + a3_5 * v3 x5
        = a3_6 + a3_6 * v3 x6
        = a3_7 + a3_7 * v3 x7
        = a3_8 + a3_8 * v3 x8
        = a3_9 + a3_9 * v3 x9
        = a3_10 + a3_10 * v3 x10
        = a3_11 + a3_11 * v3 x11
        = a3_12 + a3_12 * v3 x12
        = a3_13 + a3_13 * v3 x13
        = a3_14 + a3_14 * v3 x14
        = a3_15 + a3_15 * v3 x15
        = k + k 1
    }
    ( slice_put [f32] acc 0 a0_0 )
    ( slice_put [f32] acc 1 a0_1 )
    ( slice_put [f32] acc 2 a0_2 )
    ( slice_put [f32] acc 3 a0_3 )
    ( slice_put [f32] acc 4 a0_4 )
    ( slice_put [f32] acc 5 a0_5 )
    ( slice_put [f32] acc 6 a0_6 )
    ( slice_put [f32] acc 7 a0_7 )
    ( slice_put [f32] acc 8 a0_8 )
    ( slice_put [f32] acc 9 a0_9 )
    ( slice_put [f32] acc 10 a0_10 )
    ( slice_put [f32] acc 11 a0_11 )
    ( slice_put [f32] acc 12 a0_12 )
    ( slice_put [f32] acc 13 a0_13 )
    ( slice_put [f32] acc 14 a0_14 )
    ( slice_put [f32] acc 15 a0_15 )
    ( slice_put [f32] acc 16 a1_0 )
    ( slice_put [f32] acc 17 a1_1 )
    ( slice_put [f32] acc 18 a1_2 )
    ( slice_put [f32] acc 19 a1_3 )
    ( slice_put [f32] acc 20 a1_4 )
    ( slice_put [f32] acc 21 a1_5 )
    ( slice_put [f32] acc 22 a1_6 )
    ( slice_put [f32] acc 23 a1_7 )
    ( slice_put [f32] acc 24 a1_8 )
    ( slice_put [f32] acc 25 a1_9 )
    ( slice_put [f32] acc 26 a1_10 )
    ( slice_put [f32] acc 27 a1_11 )
    ( slice_put [f32] acc 28 a1_12 )
    ( slice_put [f32] acc 29 a1_13 )
    ( slice_put [f32] acc 30 a1_14 )
    ( slice_put [f32] acc 31 a1_15 )
    ( slice_put [f32] acc 32 a2_0 )
    ( slice_put [f32] acc 33 a2_1 )
    ( slice_put [f32] acc 34 a2_2 )
    ( slice_put [f32] acc 35 a2_3 )
    ( slice_put [f32] acc 36 a2_4 )
    ( slice_put [f32] acc 37 a2_5 )
    ( slice_put [f32] acc 38 a2_6 )
    ( slice_put [f32] acc 39 a2_7 )
    ( slice_put [f32] acc 40 a2_8 )
    ( slice_put [f32] acc 41 a2_9 )
    ( slice_put [f32] acc 42 a2_10 )
    ( slice_put [f32] acc 43 a2_11 )
    ( slice_put [f32] acc 44 a2_12 )
    ( slice_put [f32] acc 45 a2_13 )
    ( slice_put [f32] acc 46 a2_14 )
    ( slice_put [f32] acc 47 a2_15 )
    ( slice_put [f32] acc 48 a3_0 )
    ( slice_put [f32] acc 49 a3_1 )
    ( slice_put [f32] acc 50 a3_2 )
    ( slice_put [f32] acc 51 a3_3 )
    ( slice_put [f32] acc 52 a3_4 )
    ( slice_put [f32] acc 53 a3_5 )
    ( slice_put [f32] acc 54 a3_6 )
    ( slice_put [f32] acc 55 a3_7 )
    ( slice_put [f32] acc 56 a3_8 )
    ( slice_put [f32] acc 57 a3_9 )
    ( slice_put [f32] acc 58 a3_10 )
    ( slice_put [f32] acc 59 a3_11 )
    ( slice_put [f32] acc 60 a3_12 )
    ( slice_put [f32] acc 61 a3_13 )
    ( slice_put [f32] acc 62 a3_14 )
    ( slice_put [f32] acc 63 a3_15 )
}

// n values of a row from column k0 on (both multiples of 32), as floats:
// `sc` its scales, `q` its quants.
simd @ __wc_floats ( Slice u ) sc ( Slice u ) q i n ( Slice f32 ) out → v {
    : i nb / n 32
    ? & & >= ( slice_len [u] sc ) * 2 nb >= ( slice_len [u] q ) * 32 nb >= ( slice_len [f32] out ) * 32 nb {} { ^ }
    : ~ i b 0
    ~ < b nb {
        : f32 d ( __wc_half | # i ( slice_at [u] sc * 2 b ) << # i ( slice_at [u] sc + * 2 b 1 ) 8 )
        : ( Slice u ) qb ( slice_window [u] q * 32 b 32 )
        : ( Slice f32 ) ob ( slice_window [f32] out * 32 b 32 )
        // (eight read, then eight written: one register each way)
        : ~ i j 0
        ~ < j 32 {
            : ( Slice u ) q8 ( slice_window [u] qb j 8 )
            : ( Slice f32 ) o8 ( slice_window [f32] ob j 8 )
            : f32 v0 * d # f32 - ^^ # i32 ( slice_at [u] q8 0 ) # i32 128 # i32 128
            : f32 v1 * d # f32 - ^^ # i32 ( slice_at [u] q8 1 ) # i32 128 # i32 128
            : f32 v2 * d # f32 - ^^ # i32 ( slice_at [u] q8 2 ) # i32 128 # i32 128
            : f32 v3 * d # f32 - ^^ # i32 ( slice_at [u] q8 3 ) # i32 128 # i32 128
            : f32 v4 * d # f32 - ^^ # i32 ( slice_at [u] q8 4 ) # i32 128 # i32 128
            : f32 v5 * d # f32 - ^^ # i32 ( slice_at [u] q8 5 ) # i32 128 # i32 128
            : f32 v6 * d # f32 - ^^ # i32 ( slice_at [u] q8 6 ) # i32 128 # i32 128
            : f32 v7 * d # f32 - ^^ # i32 ( slice_at [u] q8 7 ) # i32 128 # i32 128
            ( slice_put [f32] o8 0 v0 )
            ( slice_put [f32] o8 1 v1 )
            ( slice_put [f32] o8 2 v2 )
            ( slice_put [f32] o8 3 v3 )
            ( slice_put [f32] o8 4 v4 )
            ( slice_put [f32] o8 5 v5 )
            ( slice_put [f32] o8 6 v6 )
            ( slice_put [f32] o8 7 v7 )
            = j + j 8
        }
        = b + b 1
    }
}

@ wc_rows ( Slice u ) w ( Slice f32 ) x i r0 i nr i cols → ( Vec f32 ) {
    : i nb / cols 32
    : i rb * nb 34
    // (whole groups of four rows; what is over is cut off at the end)
    : i nr4 * 4 / + nr 3 4
    : ( Vec f32 ) out ( vec_zeroed [f32] * nr4 WC_POS )
    ? | | < r0 0 > * + r0 nr rb ( slice_len [u] w ) > * cols WC_POS ( slice_len [f32] x ) { ^ out } {}
    : ( Slice f32 ) ov ( slice_from_vec [f32] out )
    : ( Vec f32 ) fv ( vec_zeroed [f32] * 4 WC_K )
    : ( Slice f32 ) fs ( slice_from_vec [f32] fv )
    // (a tile of the input stays in the cache for all the rows)
    : ~ i k 0
    ~ < k cols {
        : i n ? < - cols k WC_K - cols k WC_K
        : ( Slice f32 ) xt ( slice_window [f32] x * k WC_POS * n WC_POS )
        : ~ i r 0
        ~ < r nr4 {
            : ~ i j 0
            ~ < j 4 {
                : i at * + + r0 r j rb
                : ( Slice f32 ) to ( slice_window [f32] fs * j n n )
                ? < + r j nr {
                    ( __wc_floats ( slice_window [u] w + at * 2 / k 32 / n 16 ) ( slice_window [u] w + + at * 2 nb k n ) n to )
                } {
                    : ~ i q 0
                    ~ < q n { ( slice_put [f32] to q # f32 0.0 ) = q + q 1 }
                }
                = j + j 1
            }
            ( __wc_ker ( slice_window [f32] fs 0 * 4 n ) xt n ( slice_window [f32] ov * r WC_POS * 4 WC_POS ) )
            = r + r 4
        }
        = k + k n
    }
    ( vec_truncate [f32] out * nr WC_POS )
    ^ out
}

// An f16's value.
@ __wc_half i h → f32 {
    : i e & >> h 10 31
    : i m & h 1023
    : i s << & h 32768 16
    ? == e 0 { ^ * # f32 ( bits_to_f32 | s 864026624 ) # f32 m } {}
    ^ # f32 ( bits_to_f32 | | s << + e 112 23 << m 13 )
}

// ── the threads ─────────────────────────────────────────────────────────

@ __wc_clear ( Slice f32 ) s → v {
    : ~ i k 0
    ~ < k ( slice_len [f32] s ) { ( slice_put [f32] s k # f32 0.0 ) = k + k 1 }
}

@ wc_zero GpuPinned h → v { ( __wc_clear ( gpu_pinned_f32_at h 0 / ( gpu_pinned_bytes h ) 4 ) ) }

// Rows r0 … r0 + nr of the matrix in `w`, times the input in `x`; nr 0: go
// home.
: WcJob { GpuPinned w GpuPinned x i r0 i nr i cols }

: WcDone { i r0 ( Vec f32 ) out }

: WcPool {
    i nt
    ( Channel WcJob ) jobs
    ( Channel WcDone ) done
    ( Vec i ) sent  // one cell: the pieces out
}

@ __wc_work ( Channel WcJob ) jobs ( Channel WcDone ) done → v {
    : ~ b more T
    ~ more {
        ?? ( chan_recv [WcJob] jobs ) {
            T j → {
                : ( Slice u ) w ( gpu_pinned_bytes_at . j w 0 ( gpu_pinned_bytes . j w ) )
                : ( Slice f32 ) x ( gpu_pinned_f32_at . j x 0 / ( gpu_pinned_bytes . j x ) 4 )
                : b _s ( chan_send [WcDone] done @ WcDone { . j r0 ( wc_rows w x . j r0 . j nr . j cols ) } )
            }
            F → { = more F }
        }
    }
}

@ wc_pool i nt → WcPool {
    : ( Channel WcJob ) jobs ( chan_new [WcJob] )
    : ( Channel WcDone ) done ( chan_new [WcDone] )
    : ~ i up 0
    : ~ i k 0
    ~ < k nt {
        : ( Channel WcJob ) j ( Channel_share [WcJob] jobs )
        : ( Channel WcDone ) d ( Channel_share [WcDone] done )
        ?? ( thread_spawn_owned \ → v { ( __wc_work j d ) } ) { T t → { ( thread_detach t ) = up + up 1 } F _ → {} }
        = k + k 1
    }
    ^ @ WcPool { up jobs done ( vec_zeroed [i] 1 ) }
}

% Drop WcPool { @ drop WcPool p → v { ( chan_close [WcJob] . p jobs ) } }

@ wc_send WcPool p GpuPinned w GpuPinned x i r0 i nr i cols → v {
    : ~ i r 0
    ~ < r nr {
        : i n ? < - nr r WC_PIECE - nr r WC_PIECE
        ? ( chan_send [WcJob] . p jobs @ WcJob { ( gpu_pinned_share w ) ( gpu_pinned_share x ) + r0 r n cols } ) {
            ( vec_set [i] . p sent 0 + ( vec_at [i] . p sent 0 ) 1 )
        } {}
        = r + r n
    }
}

// Every piece still out back, its rows not used: after an evaluation that
// stopped between a unit's ask and its get, nobody reads the input any more.
@ wc_drain WcPool p → v {
    ~ > ( vec_at [i] . p sent 0 ) 0 {
        ?? ( chan_recv [WcDone] . p done ) { T _d → {} F → {} }
        ( vec_set [i] . p sent 0 - ( vec_at [i] . p sent 0 ) 1 )
    }
}

// Every piece sent, back: row r of them at row r − r0 of `out`.
@ wc_wait WcPool p GpuPinned out i r0 → b {
    : i room / ( gpu_pinned_bytes out ) 4
    : ~ b ok T
    ~ > ( vec_at [i] . p sent 0 ) 0 {
        ?? ( chan_recv [WcDone] . p done ) {
            T d → {
                : i n ( vec_len [f32] . d out )
                : i at * - . d r0 r0 WC_POS
                ? & >= at 0 <= + at n room { = ok & ok == n ( slice_copy [f32] ( gpu_pinned_f32_at out * 4 at n ) ( slice_from_vec [f32] . d out ) ) } { = ok F }
            }
            F → { = ok F }
        }
        ( vec_set [i] . p sent 0 - ( vec_at [i] . p sent 0 ) 1 )
    }
    ^ ok
}
