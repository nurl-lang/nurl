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
// two blocks, the second one short).
//
// Run from the package root (tests/quant_mv_test.sh does):
//   NURL_STDLIB=<repo> ../../nurl.sh tests/quant_mv_test.nu /tmp/qmv && QMV_FIXTURE=f.gguf /tmp/qmv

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
    : b launched & up & rec ( lk_run p )
    : ( Vec u ) yg ( vec_zeroed [u] * * batch rows 4 )
    : b dn ( gk_dbuf_download_bytes kit yb ( slice_from_vec [u] yg ) )
    // (both transfers count: a buffer a failed copy touched is not compared)
    : b ran & & launched _u dn
    : ( Slice u ) ygv ( slice_from_vec [u] yg )
    : ~ f maxd 0.0
    : ~ f maxy 0.0
    : ~ i bi 0
    ~ < bi batch {
        : ~ i r 0
        ~ < r rows {
            : ~ f ref 0.0
            : ~ i c 0
            ~ < c cols {
                = ref + ref * ( __f32_at wv + * r cols c ) ( __f32_at xv + * bi cols c )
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
    // (as lk_matvec picks it: 9+ positions, 128+ rows)
    : b gemm & & & warp >= batch 9 >= rows 128 | | | | | | == gt 11 == gt 12 == gt 13 == gt 14 == gt 20 == gt 23 == gt 30
    // so does the skinny one at 5..8 positions (not Q3_K), where the device
    // has tensor cores
    : b skinny & & & & warp ( gk_tensor_cores kit ) > batch 4 <= batch 8 | | | | == gt 12 == gt 13 == gt 14 == gt 20 == gt 23
    // int8 x: 1/254 of each group's largest, a random walk over the row
    : f tol ? x8 0.01 ? | gemm skinny 0.002 0.00001
    ? & gemm ! x8 { ( string_push_str what ? ( gk_tensor_cores kit ) ` [tensor-core GEMM, f16 tolerance]` ` [SIMT GEMM]` ) } {}
    ? & skinny ! x8 { ( string_push_str what ` [skinny tensor-core matvec, f16 tolerance]` ) } {}
    ( __ok & ran & > maxy 0.0 < rel tol what det )
}

// The batched expert matvec (lk_matvec_experts_r) over a fused [gate | up]
// expert stack, the shape gemma4 ships: the tensor's rows read as two
// experts of 2·ff rows, `up` the view ff rows into each (`boff` bytes in),
// three assignments routed to experts 1, 0, 1, each with its own x row.
// Where the backend has no batched kernel for the type, nothing to check.
@ __check_exp GpuKit kit Gguf gg i ti b up → v {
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
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    : ( Vec u ) xh ( vec_zeroed [u] * * nasn cols 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * nasn cols {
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
    : GkBuf xb ( gk_dbuf_new kit * nasn cols GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * nasn ff GK_F32 )
    : GkBuf eb ( gk_dbuf_new kit nasn GK_I64 )
    : b ux ( gk_dbuf_upload_bytes kit xb xv )
    : b ue ( gk_dbuf_upload_bytes kit eb ev )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    // (a row is nb / rows bytes; the up view starts ff of them in)
    : b rec ( lk_matvec_experts_r kit w * off / nb rows xb cols yb ff eb ff rstride cols 1 nasn p )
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
                = ref + ref * ( __f32_at wv + * + + * e rstride off r cols c ) ( __f32_at xv + * a cols c )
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
    : String det ( string_from ? & launched dn `` `(not run) ` )
    ( string_push_str det `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    ( __ok & & launched dn & > maxy 0.0 < rel 0.00001 what det )
}

// The experts' grouped prefill GEMM (lk_moe_sort + lk_gemm_experts): the
// tensor's rows as a fused [gate | up] stack of experts (as __check_exp),
// 37 assignments routed by a fixed pattern over them — uneven segments, a
// short last tile — each with its own x row. CUDA only; F from
// lk_gemm_experts (a type without the GEMM) is nothing to check.
@ __check_gexp GpuKit kit Gguf gg i ti b up → v {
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
    : ( Vec u ) wd ?? ( gguf_dequant gg ti ) { T v → v F e → { ( nurl_eprintln ( string_data e ) ) ( nurl_exit 2 ) ^ } }
    : ( Slice u ) wv ( slice_from_vec [u] wd )
    : ( Vec u ) xh ( vec_zeroed [u] * * nasn cols 4 )
    : ( Slice u ) xv ( slice_from_vec [u] xh )
    : ~ i k 0
    ~ < k * nasn cols {
        ( slice_put_u32_le xv * k 4 ( f32_to_bits # f32 * 0.5 ( sin + * 0.23 # f k 0.7 ) ) )
        = k + k 1
    }
    : ( Vec u ) eh ( vec_zeroed [u] * nasn 8 )
    : ( Slice u ) ev ( slice_from_vec [u] eh )
    = k 0
    ~ < k nasn { ( slice_put_u32_le ev * k 8 ? == % k 3 0 0 1 ) = k + k 1 }
    : GkBuf bq ( gk_dbuf_new kit / + nb 3 4 GK_F32 )
    : b upw ( gk_hbuf_upload_bytes kit ( gk_hbuf_of bq 0 / nb 2 F ) ( gguf_tensor_bytes gg t ) )
    : LkW w @ LkW { gt ( gk_bbuf_of bq 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
    : GkBuf xb ( gk_dbuf_new kit * nasn cols GK_F32 )
    : GkBuf yb ( gk_dbuf_new kit * nasn ff GK_F32 )
    : GkBuf eb ( gk_dbuf_new kit nasn GK_I64 )
    : GkBuf perm ( gk_dbuf_new kit nasn GK_I64 )
    : GkBuf seg ( gk_dbuf_new kit + ne 1 GK_I64 )
    : GkBuf toff ( gk_dbuf_new kit + ne 1 GK_I64 )
    : b ux ( gk_dbuf_upload_bytes kit xb xv )
    : b ue ( gk_dbuf_upload_bytes kit eb ev )
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : b sorted ( lk_moe_sort kit eb perm seg toff nasn ne ( lk_gemm_experts_tn kit ) p )
    : b rec ( lk_gemm_experts kit w * off / nb rows xb cols yb ff perm seg toff ff rstride cols 1 nasn ne p )
    ? rec {} { ^ }
    : b launched & & & & upw ux ue sorted ( lk_run p )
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
                = ref + ref * ( __f32_at wv + * + + * e rstride off r cols c ) ( __f32_at xv + * a cols c )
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
    ( string_push_str what ? ( gk_tensor_cores kit ) ` [tensor cores, f16 tolerance]` ` [SIMT]` )
    : String det ( string_from ? & launched dn `` `(not run) ` )
    ( string_push_str det `max |Δ| ` )
    ( string_push_float det maxd ) ( string_push_str det ` of max |y| ` ) ( string_push_float det maxy )
    ( string_push_str det `, relative ` ) ( string_push_float det rel )
    ( __ok & & launched dn & > maxy 0.0 < rel 0.002 what det )
}

@ main → i {
    : String path ?? ( env_get `QMV_FIXTURE` ) { T p → p F → { ( nurl_eprintln `quant_mv_test: set QMV_FIXTURE` ) ^ 2 } }
    : Gguf gg ?? ( gguf_open ( string_data path ) ) { T g → g F e → { ( nurl_eprintln ( string_data e ) ) ^ 2 } }
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `quant_mv_test: no compute device` ) ^ 2 }
    : b cuda ( nurl_str_eq ( gk_backend kit ) `cuda` )
    ( nurl_print `backend ` ) ( nurl_println ( gk_backend kit ) )
    : ~ i ti 0
    ~ < ti ( gguf_n_tensors gg ) {
        ( __check kit gg ti F 1 )
        ( __check kit gg ti F 5 )
        ( __check_exp kit gg ti F )
        ( __check_exp kit gg ti T )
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
            ( __check_gexp kit gg ti F )
            ( __check_gexp kit gg ti T )
        } {}
        = ti + ti 1
    }
    ^ ? > g_fail 0 1 0
}
