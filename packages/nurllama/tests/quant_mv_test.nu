// nurllama/tests/quant_mv_test.nu — the device matvecs of the quant types
// that have no small public model of their own (Q2_K, Q3_K, IQ4_NL, IQ4_XS:
// importance-matrix mixes such as unsloth's UD-Q4_K_XL scatter them among
// the K-quants) against the host dequant oracle.
//
// Reads a GGUF written by tests/quant_mv_test.sh (QMV_FIXTURE=path) holding
// random blocks of each type, and for every tensor and batch size checks
// lk_matvec's x · Wᵀ against gguf_dequant's weights multiplied out in
// doubles: the portable kernel always, the CUDA warp form too when the
// device is a GPU — at batch 13 and 70 too: from 9 positions the K-quant and
// IQ4_XS weights take the tensor-core GEMM (64 positions a block, so 70 is
// two blocks, the second one short). On CUDA the int8 GEMM (lk_gemm8) is
// checked on its own as well, Q8_0 included, against x rounded as it
// rounds it (__check_g8).
//
// Run from the package root (tests/quant_mv_test.sh does):
//   NURL_STDLIB=<repo> ../../nurl.sh tests/quant_mv_test.nu /tmp/qmv && QMV_FIXTURE=f.gguf /tmp/qmv
// (QMV_COUNT_DEVICES=1 /tmp/qmv prints the CUDA devices it can see.)

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/env.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/dequant.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`
$ `src/gemm8.nu`

: ~ i g_fail 0

@ __ok b cond String what String detail → v {
    ? cond { ( nurl_print `  PASS ` ) } { ( nurl_print `  FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print ( string_data what ) )
    ( nurl_print ` ` )
    ( nurl_println ( string_data detail ) )
}

@ __f32_at ( Slice u ) b i i → f {
    ^ # f ( bits_to_f32 ( slice_u32_le b * i 4 ) )
}

// One tensor through one kernel shape at one batch size.
@ __check GpuKit kit Gguf gg i ti b warp i batch → v { ( __check3 kit gg ti warp batch F F ) }

@ __check2 GpuKit kit Gguf gg i ti b warp i batch b x8 → v { ( __check3 kit gg ti warp batch x8 F ) }

// x8: the integer batched matvec (lk_matvec_x8: x as int8 in groups of 32),
// or — where it does not apply — no check at all. split: lk_matvec_sk with
// a scratch for the K splits (a prefill GEMM of few tiles takes them).
@ __check3 GpuKit kit Gguf gg i ti b warp i batch b x8 b split → v {
    : GgufTensor t ( vec_at [GgufTensor] ( gguf_tensors gg ) ti )
    : i cols . t d0
    : i rows . t d1
    : i nb . t nbytes
    // the oracle's weights, f32 as the device would see them dequantised
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    // x: a fixed pattern of both signs and several magnitudes
    : ( Vec u ) xh ( vec_zeroed [u] * * batch cols 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * batch cols {
        ( slice_put_u32_le xv * k 4 ( f32_to_bits # f32 * 0.5 ( sin + * 0.37 # f k 0.1 ) ) )
        = k + k 1
    }
    // the weight up as its GGUF bytes, the way model.nu uploads one
    : GkBuf bq ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
    : b up ( gk_hbuf_upload_bytes kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
    // (bf16: its halves too, read as bfloat16 — as model.nu's __lm_w_of)
    : LkW w @ LkW { . t gtype ( gk_bbuf_of bq 0 nb ) ( gk_buf_none GK_F32 ) ? == . t gtype 30 ( gk_hbuf_of bq 0 / nb 2 T ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf xb ( gk_dbuf_new kit * batch cols GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * batch rows GK_F32 )
    : b _u ( gk_dbuf_upload_bytes kit xb xv )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : GkBuf xq ( gk_dbuf_new kit + / * batch cols 4 1 GK_F32 )
    : GkBuf xd ( gk_dbuf_new kit + / * batch cols 32 1 GK_F32 )
    ? & x8 ! ( lk_x8_ok kit warp w 0 cols batch xq ) { ^ } {}
    : i nsm ( gk_sm_count kit )
    : GkBuf sk ? split ( gk_dbuf_new kit * ? > nsm 0 nsm 1 16384 GK_F32 ) ( gk_buf_none GK_F32 )
    : b rec ? x8 ( lk_matvec_x8 kit w 0 xb 0 yb 0 rows cols batch xq xd T p ) ? split ( lk_matvec_sk kit warp w 0 xb 0 yb 0 rows cols batch sk nsm p ) ( lk_matvec kit warp w 0 xb 0 yb 0 rows cols batch p )
    // (the launches recorded: a split-K GEMM is two, the split and its join)
    : i nl ( vec_len [GkLaunch] p )
    : b launched & up & rec ( lk_run p )
    : ( Vec u ) yg ( vec_zeroed [u] * * batch rows 4 )
    : b dn ( gk_dbuf_download_bytes kit yb ( slice_from_vec [u] yg ) )
    // (both transfers count: a buffer a failed copy touched is not compared)
    : b ran & & launched _u dn
    : ( Slice u ) ygv ( slice_from_vec [u] yg )
    // (x8: x as lk_quant_x8 rounds it, so what is left is f32's
    // accumulation and the weights' own f16 products)
    : ( Vec f ) xr ? x8 ( __x_rounded xv * batch cols F ) ( vec_new [f] )
    : ~ f maxd 0.0
    : ~ f maxy 0.0
    : ~ i bi 0
    ~ < bi batch {
        : ~ i r 0
        ~ < r rows {
            : ~ f ref 0.0
            : ~ i c 0
            ~ < c cols {
                : f xc ? x8 ( vec_at [f] xr + * bi cols c ) ( __f32_at xv + * bi cols c )
                = ref + ref * ( __f32_at wv + * r cols c ) xc
                = c + c 1
            }
            : f got ( __f32_at ygv + * bi rows r )
            : f d ( fabs - got ref )
            // (a NaN or infinity fails the case outright: it compares false)
            ? | != got got > ( fabs got ) 1.0e30 { = maxd 1.0e30 } {}
            ? > d maxd { = maxd d } {}
            ? > ( fabs ref ) maxy { = maxy ( fabs ref ) } {}
            = r + r 1
        }
        = bi + bi 1
    }
    : f rel ? > maxy 0.0 / maxd maxy 1.0
    : String what ( string_from ( gguf_type_name . t gtype ) )
    ( string_push_str what ? warp ` warp` ` portable` )
    ( string_push_str what ? x8 ` int8-x` `` )
    ( string_push_str what ? split ` split-K` `` )
    ( string_push_str what ` batch ` ) ( string_push_int what batch )
    ( string_push_str what ` (` ) ( string_push_int what rows ) ( string_push_str what `x` ) ( string_push_int what cols )
    ( string_push_str what `)` )
    : String det ( string_from ? up ? rec ? launched ? _u ? dn `` `(the result download failed) ` `(the x upload failed) ` `(the launch failed) ` `(no kernel) ` `(the upload failed) ` )
    ( string_push_str det `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    // the tensor-core GEMM rounds weights and x to f16 (11-bit mantissas):
    // its error is f16's, not f32's
    : i gt . t gtype
    // (as lk_matvec picks it: lk_gemm_min+ positions — NURLLAMA_GEMM_MIN,
    // 9 by default — 128+ rows)
    : b gemm & & & & warp >= g_lk_tc 1 >= batch ( lk_gemm_min ) >= rows 128 | | | | | | == gt 11 == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 == gt 30
    // so does the skinny one at 5..8 positions (not Q3_K), where the device
    // has tensor cores
    : b skinny & & & & & warp ( gk_tensor_cores kit ) >= g_lk_tc 1 > batch 4 <= batch 8 | | | | == gt 12 == gt 13 == gt 14 == gt 20 == gt 23
    // int8 x: against x rounded as lk_quant_x8 rounds it, f32's own error
    // (measured on an RTX A2000: 0.9e-7 to 3e-7, Q4_K and Q5_K included)
    : f tol ? x8 0.000001 ? | gemm skinny 0.002 0.00001
    // (BF16 takes the SIMT GEMM on every device: f16 would overflow it)
    ? & gemm ! x8 { ( string_push_str what ? & ( gk_tensor_cores kit ) != gt 30 ` [tensor-core GEMM, f16 tolerance]` ` [SIMT GEMM]` ) } {}
    ? & skinny ! x8 { ( string_push_str what ` [skinny tensor-core matvec, f16 tolerance]` ) } {}
    // a split the check must see taken: BF16 at least 1024 wide (a split
    // is at least 512 k) — the 2304-wide fixture, 2 or 4 tiles at batch 13
    // / 70 — on a device of SMs enough for two splits a tile
    // (__lk_gemm_rec). The others may stay one launch (too few K blocks):
    // they are compared all the same.
    : i ntile * / + rows 127 128 / + batch - g_lk_gemm_n 1 g_lk_gemm_n
    : b want2 & & & & split gemm == gt 30 >= cols 1024 >= nsm * 2 ntile
    ? want2 { ( string_push_str what ` [split + join]` ) } {}
    ? & want2 != nl 2 {
        ( string_push_str det `; recorded ` ) ( string_push_int det nl ) ( string_push_str det ` launches, not the split and its join` )
    } {}
    ( __ok & & ran | ! want2 == nl 2 & > maxy 0.0 < rel tol what det )
}

// The batched expert matvec (lk_matvec_experts_r) over a fused [gate | up]
// expert stack, the shape gemma4 ships: the tensor's rows read as two
// experts of 2·ff rows, `up` the view ff rows into each (`boff` bytes in),
// three assignments routed to experts 1, 0, 1, `xk` a position (x row
// assignment / xk: 1, each its own row, the down projection's shape; 2,
// assignments sharing a row, as gate and up read x), the rows `pad` floats
// wider than cols (xs = cols + pad: an xs off a multiple of 4 puts x rows
// off the float4 the word-wide forms load).
// Where the backend has no batched kernel for the type, nothing to check.
@ __check_exp GpuKit kit Gguf gg i ti b up i pad i xk → v {
    : GgufTensor t ( vec_at [GgufTensor] ( gguf_tensors gg ) ti )
    : i cols . t d0
    : i rows . t d1
    : i nb . t nbytes
    : i gt . t gtype
    ? ( lk_experts_supported kit gt ) {} { ^ }
    : i ff / rows 4
    : i rstride * ff 2
    : i off ? up ff 0
    : i nasn 3
    : i xs + cols pad
    : i nx / + nasn - xk 1 xk
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    : ( Vec u ) xh ( vec_zeroed [u] * * nx xs 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * nx xs {
        ( slice_put_u32_le xv * k 4 ( f32_to_bits # f32 * 0.5 ( sin + * 0.29 # f k 0.3 ) ) )
        = k + k 1
    }
    // the expert of each assignment, as the router writes them: i64
    : ( Vec u ) eh ( vec_zeroed [u] * nasn 8 )
    : ( Slice u ) ev ( slice_from_vec [u] eh )
    ( slice_put_u32_le ev 0 1 )
    ( slice_put_u32_le ev 16 1 )
    : GkBuf bq ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
    : b upw ( gk_hbuf_upload_bytes kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
    : LkW w @ LkW { gt ( gk_bbuf_of bq 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf xb ( gk_dbuf_new kit * nx xs GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * nasn ff GK_F32 )
    : GkBuf eb ( gk_dbuf_new kit nasn GK_I64 )
    : b ux ( gk_dbuf_upload_bytes kit xb xv )
    : b ue ( gk_dbuf_upload_bytes kit eb ev )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    // (a row is nb / rows bytes; the up view starts ff of them in)
    : b rec ( lk_matvec_experts_r kit w * off / nb rows xb xs yb ff eb ff rstride cols xk nasn p )
    : b launched & & & upw ux ue & rec ( lk_run p )
    : ( Vec u ) yg ( vec_zeroed [u] * * nasn ff 4 )
    : b dn ( gk_dbuf_download_bytes kit yb ( slice_from_vec [u] yg ) )
    : ( Slice u ) ygv ( slice_from_vec [u] yg )
    : ~ f maxd 0.0
    : ~ f maxy 0.0
    : ~ i a 0
    ~ < a nasn {
        : i e ? == a 1 0 1
        : ~ i r 0
        ~ < r ff {
            : ~ f ref 0.0
            : ~ i c 0
            ~ < c cols {
                = ref + ref * ( __f32_at wv + * + + * e rstride off r cols c ) ( __f32_at xv + * / a xk xs c )
                = c + c 1
            }
            : f got ( __f32_at ygv + * a ff r )
            : f d ( fabs - got ref )
            ? | != got got > ( fabs got ) 1.0e30 { = maxd 1.0e30 } {}
            ? > d maxd { = maxd d } {}
            ? > ( fabs ref ) maxy { = maxy ( fabs ref ) } {}
            = r + r 1
        }
        = a + a 1
    }
    : f rel ? > maxy 0.0 / maxd maxy 1.0
    : String what ( string_from ( gguf_type_name gt ) )
    ( string_push_str what ? up ` experts, up view of a fused stack` ` experts, gate view of a fused stack` )
    ? != pad 0 { ( string_push_str what `, x rows ` ) ( string_push_int what xs ) ( string_push_str what ` apart` ) } {}
    ? > xk 1 { ( string_push_str what `, ` ) ( string_push_int what xk ) ( string_push_str what ` assignments a position` ) } {}
    : String det ( string_from ? & launched dn `` `(not run) ` )
    ( string_push_str det `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    ( __ok & & launched dn & > maxy 0.0 < rel 0.00001 what det )
}

// x (n f32 values, n a multiple of 32: no group spans two positions) as
// the device rounds it to int8 - per 32 values, a scale d from their
// largest |x| and q = roundf(x / d), in f32 - and back: q·d. `g8`: as
// lk_quant_g8 does it (d = max / 127, 1 / d its inverse); else as
// lk_quant_x8 does (d = max · (1 / 127), 127 / max its inverse).
@ __x_rounded ( Slice u ) xv i n b g8 → ( Vec f ) {
    : ~ ( Vec f ) xr ( vec_new [f] )
    : ~ i g 0
    ~ < g / n 32 {
        : ~ f am 0.0
        : ~ i j 0
        ~ < j 32 {
            : f a ( fabs ( __f32_at xv + * g 32 j ) )
            ? > a am { = am a } {}
            = j + j 1
        }
        : f d ? g8 # f # f32 / am 127.0 # f # f32 * am # f # f32 / 1.0 127.0
        : f id ? g8 ? > d 0.0 # f # f32 / 1.0 d 0.0 ? > am 0.0 # f # f32 / 127.0 am 0.0
        = j 0
        ~ < j 32 {
            ( vec_push [f] xr * d ( round # f # f32 * ( __f32_at xv + * g 32 j ) id ) )
            = j + j 1
        }
        = g + g 1
    }
    ^ xr
}

// Does the int8 GEMM take this type (lk_g8_ok's list)?
@ __g8_type i gt → b { ^ | | | | | == gt 8 == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 }

// The int8 tensor-core GEMM (lk_gemm8, CUDA's prefill) on its own: x is
// quantised on the device (lk_quant_g8), and the oracle rounds x as that
// kernel does — per 32 values of a position, d = max|x| / 127 and q =
// roundf(x · (1 / d)), in f32 — then multiplies out in doubles. Every
// integer dot is exact, so what is left is f32's accumulation and, for
// Q4_K / Q5_K, the mins' f16 product. Q8_0 goes up as model.nu loads it:
// repacked into its split per-row layout. Batch 13 is one short 64-wide
// tile, 70 one short 128-wide tile, 200 two, with the tail tiles split
// along K across the device's SMs (lk_g8_fixup).
@ __check_g8 GpuKit kit Gguf gg i ti i batch → v {
    : GgufTensor t ( vec_at [GgufTensor] ( gguf_tensors gg ) ti )
    : i cols . t d0
    : i rows . t d1
    : i nb . t nbytes
    : i gt . t gtype
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    : ( Vec u ) xh ( vec_zeroed [u] * * batch cols 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * batch cols {
        ( slice_put_u32_le xv * k 4 ( f32_to_bits # f32 * 0.5 ( sin + * 0.37 # f k 0.1 ) ) )
        = k + k 1
    }
    : GkBuf bq ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
    : ~ b up F
    ? == gt 8 {
        : GkBuf stg ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
        : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
        : b us ( gk_hbuf_upload_bytes kit ( gk_hbuf_of stg 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
        : b rr ( lk_q8_repack kit ( gk_bbuf_of stg 0 nb ) ( gk_bbuf_of bq 0 nb ) / cols 32 / nb 34 rp )
        = up & & us rr ( lk_run rp )
    } { = up ( gk_hbuf_upload_bytes kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) ) }
    : LkW w @ LkW { gt ( gk_bbuf_of bq 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf xb ( gk_dbuf_new kit * batch cols GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * batch rows GK_F32 )
    : b ux ( gk_dbuf_upload_bytes kit xb xv )
    : GkBuf xq ( gk_dbuf_new kit + / * batch cols 4 1 GK_F32 )
    : GkBuf xd ( gk_dbuf_new kit + / * batch cols 32 1 GK_F32 )
    : GkBuf xs ( gk_dbuf_new kit + / * batch cols 32 1 GK_F32 )
    : i nsm ( gk_sm_count kit )
    : GkBuf sk ( gk_dbuf_new kit ? > nsm 0 * nsm 16384 1 GK_F32 )
    : String what ( string_from ( gguf_type_name gt ) )
    ( string_push_str what ` int8 GEMM batch ` ) ( string_push_int what batch )
    ? ( lk_g8_ok kit w 0 rows cols batch xq ) {} { ( __ok F what ( string_from `lk_g8_ok refused it` ) ) ^ }
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b rec ( lk_gemm8 kit w 0 xb 0 yb 0 rows cols batch xq xd xs T sk nsm F p )
    : b launched & & up ux & rec ( lk_run p )
    : ( Vec u ) yg ( vec_zeroed [u] * * batch rows 4 )
    : b dn ( gk_dbuf_download_bytes kit yb ( slice_from_vec [u] yg ) )
    : b ran & launched dn
    : ( Slice u ) ygv ( slice_from_vec [u] yg )
    : ( Vec f ) xr ( __x_rounded xv * batch cols T )
    : ~ f maxd 0.0
    : ~ f maxy 0.0
    : ~ i bi 0
    ~ < bi batch {
        : ~ i r 0
        ~ < r rows {
            : ~ f ref 0.0
            : ~ i c 0
            ~ < c cols {
                = ref + ref * ( __f32_at wv + * r cols c ) ( vec_at [f] xr + * bi cols c )
                = c + c 1
            }
            : f got ( __f32_at ygv + * bi rows r )
            : f dd ( fabs - got ref )
            ? | != got got > ( fabs got ) 1.0e30 { = maxd 1.0e30 } {}
            ? > dd maxd { = maxd dd } {}
            ? > ( fabs ref ) maxy { = maxy ( fabs ref ) } {}
            = r + r 1
        }
        = bi + bi 1
    }
    : f rel ? > maxy 0.0 / maxd maxy 1.0
    : String det ( string_from `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    // (measured on an RTX A2000: 1.2e-7 to 1.5e-7, f32's own; Q4_K / Q5_K
    // 1.3e-5 to 3.2e-5, the mins' f16)
    : f tol ? | == gt 12 == gt 13 0.0002 0.000001
    ( __ok & ran & > maxy 0.0 < rel tol what det )
}

// The experts' grouped prefill GEMM (lk_moe_sort + lk_gemm_experts): the
// tensor's rows as a fused [gate | up] stack of experts (as __check_exp),
// 37 assignments routed by a fixed pattern over them — uneven segments, a
// short last tile — each with its own x row. CUDA only; a type or width
// lk_gemm_experts has no GEMM for is nothing to check (__gexp_takes), and
// for one it has, a record that fails is a failure.
@ __gexp_takes i gt i cols → b {
    ? | | | | | == gt 8 == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 {} { ^ F }
    ^ == 0 % cols ? | == gt 8 == gt 20 32 256
}

// `xk` assignments a position, as __check_exp: 1 each its own x row, 2
// pairs sharing one (gate / up's shape).
@ __check_gexp GpuKit kit Gguf gg i ti b up i xk → v {
    : GgufTensor t ( vec_at [GgufTensor] ( gguf_tensors gg ) ti )
    : i cols . t d0
    : i rows . t d1
    : i nb . t nbytes
    : i gt . t gtype
    : i ne 2
    : i ff / rows 4
    : i rstride * ff 2
    : i off ? up ff 0
    : i nasn 37
    : i nx / + nasn - xk 1 xk
    ? & != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) ( __gexp_takes gt cols ) {} { ^ }
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    : ( Vec u ) xh ( vec_zeroed [u] * * nx cols 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * nx cols {
        ( slice_put_u32_le xv * k 4 ( f32_to_bits # f32 * 0.5 ( sin + * 0.23 # f k 0.7 ) ) )
        = k + k 1
    }
    : ( Vec u ) eh ( vec_zeroed [u] * nasn 8 )
    : ( Slice u ) ev ( slice_from_vec [u] eh )
    = k 0
    ~ < k nasn { ( slice_put_u32_le ev * k 8 ? == % k 3 0 0 1 ) = k + k 1 }
    : GkBuf bq ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
    // (Q8_0 goes up as model.nu loads it — its split per-row layout, what
    // the grouped GEMM's decoding reads — as __check_g8 does; a split row
    // is as long as a block row, so the experts' views are where they were)
    : ~ b upw F
    ? == gt 8 {
        : GkBuf stg ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
        : ~ ( Vec GkLaunch ) rp ( vec_new [GkLaunch] )
        : b us ( gk_hbuf_upload_bytes kit ( gk_hbuf_of stg 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
        : b rr ( lk_q8_repack kit ( gk_bbuf_of stg 0 nb ) ( gk_bbuf_of bq 0 nb ) / cols 32 / nb 34 rp )
        = upw & & us rr ( lk_run rp )
    } { = upw ( gk_hbuf_upload_bytes kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) ) }
    : LkW w @ LkW { gt ( gk_bbuf_of bq 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf xb ( gk_dbuf_new kit * nx cols GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * nasn ff GK_F32 )
    : GkBuf eb ( gk_dbuf_new kit nasn GK_I64 )
    : GkBuf perm ( gk_dbuf_new kit nasn GK_I64 )
    : GkBuf seg ( gk_dbuf_new kit + ne 1 GK_I64 )
    : GkBuf toff ( gk_dbuf_new kit + ne 1 GK_I64 )
    : b ux ( gk_dbuf_upload_bytes kit xb xv )
    : b ue ( gk_dbuf_upload_bytes kit eb ev )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b sorted ( lk_moe_sort kit eb perm seg toff nasn ne ( lk_gemm_experts_tn kit ) p )
    : b rec ( lk_gemm_experts kit w * off / nb rows xb cols yb ff perm seg toff ff rstride cols xk nasn ne p )
    : b launched & & & & & upw ux ue sorted rec ( lk_run p )
    : ( Vec u ) yg ( vec_zeroed [u] * * nasn ff 4 )
    : b dn ( gk_dbuf_download_bytes kit yb ( slice_from_vec [u] yg ) )
    : ( Slice u ) ygv ( slice_from_vec [u] yg )
    : ~ f maxd 0.0
    : ~ f maxy 0.0
    : ~ i a 0
    ~ < a nasn {
        : i e ? == % a 3 0 0 1
        : ~ i r 0
        ~ < r ff {
            : ~ f ref 0.0
            : ~ i c 0
            ~ < c cols {
                = ref + ref * ( __f32_at wv + * + + * e rstride off r cols c ) ( __f32_at xv + * / a xk cols c )
                = c + c 1
            }
            : f got ( __f32_at ygv + * a ff r )
            : f d ( fabs - got ref )
            ? | != got got > ( fabs got ) 1.0e30 { = maxd 1.0e30 } {}
            ? > d maxd { = maxd d } {}
            ? > ( fabs ref ) maxy { = maxy ( fabs ref ) } {}
            = r + r 1
        }
        = a + a 1
    }
    : f rel ? > maxy 0.0 / maxd maxy 1.0
    : String what ( string_from ( gguf_type_name gt ) )
    ( string_push_str what ? up ` grouped expert GEMM, up view` ` grouped expert GEMM, gate view` )
    ? > xk 1 { ( string_push_str what `, ` ) ( string_push_int what xk ) ( string_push_str what ` assignments a position` ) } {}
    ( string_push_str what ? ( gk_tensor_cores kit ) ` [tensor cores, f16 tolerance]` ` [SIMT]` )
    : String det ( string_from ? sorted ? rec ? & launched dn `` `(not run) ` `(the GEMM record failed) ` `(the sort record failed) ` )
    ( string_push_str det `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    ( __ok & & launched dn & > maxy 0.0 < rel 0.002 what det )
}

@ main → i {
    // (QMV_COUNT_DEVICES: print the CUDA devices this process can open —
    // CUDA_VISIBLE_DEVICES honoured — for the script's per-device loop.
    // gpu_device_count is 0 for a driver that failed to initialise as for
    // no device, and the driver's status is the gpu package's (unsafe)
    // cuda_init: the script tells the two apart against nvidia-smi's list)
    ?? ( env_get `QMV_COUNT_DEVICES` ) {
        T _ → {
            : String nd ( string_from `` )
            ( string_push_int nd ( gpu_device_count ) )
            ( nurl_println ( string_data nd ) )
            ^ 0
        }
        F → {}
    }
    : String path ?? ( env_get `QMV_FIXTURE` ) { T p → p F → { ( nurl_eprintln `quant_mv_test: set QMV_FIXTURE` ) ^ 2 } }
    : Gguf gg ?? ( gguf_open ( string_data path ) ) { T g → g F e → { ( nurl_eprintln ( string_data e ) ) ^ 2 } }
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `quant_mv_test: no compute device` ) ^ 2 }
    : b cuda ( nurl_str_eq ( gk_backend kit ) `cuda` )
    ( nurl_print `backend ` ) ( nurl_println ( gk_backend kit ) )
    : ~ i ti 0
    ~ < ti ( gguf_n_tensors gg ) {
        : i gt . ( vec_at [GgufTensor] ( gguf_tensors gg ) ti ) gtype
        // (the int8 GEMM's MMAs need tensor cores: a device without them —
        // before sm_80 — has no int8 GEMM to check; on one with them a
        // refusal is a failure, __check_g8's)
        ? & & cuda ( gk_tensor_cores kit ) ( __g8_type gt ) {
            ( __check_g8 kit gg ti 13 )
            ( __check_g8 kit gg ti 70 )
            ( __check_g8 kit gg ti 200 )
        } {}
        // (the Q8_0 tensor is here for the int8 GEMM and the grouped one:
        // its matvecs read the repacked layout, and the q8_0 model tests
        // hold them)
        ? != gt 8 {
            ( __check kit gg ti F 1 )
            ( __check kit gg ti F 5 )
            ( __check_exp kit gg ti F 0 1 )
            ( __check_exp kit gg ti T 0 1 )
            ( __check_exp kit gg ti T 1 1 )
            ( __check_exp kit gg ti F 0 2 )
            ? cuda {
                ( __check kit gg ti T 1 )
                ( __check kit gg ti T 3 )
                ( __check2 kit gg ti T 3 T )
                ( __check2 kit gg ti T 8 T )
                ( __check kit gg ti T 5 )
                ( __check kit gg ti T 13 )
                ( __check kit gg ti T 70 )
                ( __check3 kit gg ti T 13 F T )
                ( __check3 kit gg ti T 70 F T )
            } {}
        } {}
        // (Q8_0 too: __check_gexp repacks it as model.nu does)
        ? cuda {
            ( __check_gexp kit gg ti F 1 )
            ( __check_gexp kit gg ti T 1 )
            ( __check_gexp kit gg ti F 2 )
        } {}
        = ti + ti 1
    }
    ^ ? > g_fail 0 1 0
}
