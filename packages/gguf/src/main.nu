// gguf — inspect, verify and export GGUF model containers.
//
//   gguf info <file>                  one-line summary
//   gguf dump <file>                  header + all metadata + tensors
//   gguf kv <file> <key>              print one metadata value
//   gguf tensors <file>               tensor table
//   gguf verify <file>                deep structural check (+ overlap)
//   gguf export <file> <tensor> -o out.f32    dequantise to f32-LE
//   gguf gen <out.gguf>               write the reference sample file
//   gguf selftest                     write → parse → compare, bit-exact
//
// The parser treats every input as hostile: malformed, truncated or
// adversarial files produce an error message, never a crash, hang or
// unbounded allocation (see tests/gguf_test.sh, which proves this
// with a corruption battery).

$ `stdlib/core/io.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/floatbits.nu`
$ `gguf.nu`
$ `dequant.nu`
$ `quant.nu`
$ `write.nu`

: i GGUF_CLI_VERSION_MAJOR 0

@ __gg_vt_name i vt → s {
    ? == vt 0 { ^ `u8` } {}
    ? == vt 1 { ^ `i8` } {}
    ? == vt 2 { ^ `u16` } {}
    ? == vt 3 { ^ `i16` } {}
    ? == vt 4 { ^ `u32` } {}
    ? == vt 5 { ^ `i32` } {}
    ? == vt 6 { ^ `f32` } {}
    ? == vt 7 { ^ `bool` } {}
    ? == vt 8 { ^ `str` } {}
    ? == vt 9 { ^ `arr` } {}
    ? == vt 10 { ^ `u64` } {}
    ? == vt 11 { ^ `i64` } {}
    ? == vt 12 { ^ `f64` } {}
    ^ `?`
}

// Render one KV as `key = <type> value` (arrays truncated to 8 elems).
@ __gg_fmt_kv GgufKv a → String {
    : String m ( string_from ( string_data . a key ) )
    ( string_push_str m ` = ` )
    : i vt . a vt
    ? == vt 8 {
        ( string_push_str m `str ` )
        ( string_push_str m ( string_data . a sval ) )
        ^ m
    } {}
    ? == vt 9 {
        ( string_push_str m `[` )
        ( string_push_str m ( __gg_vt_name . a atype ) )
        : ~ i n 0
        ? == . a atype 8 { = n ( vec_len [String] . a astr ) } {
            ? | == . a atype 6 == . a atype 12 { = n ( vec_len [f] . a af ) } {
                = n ( vec_len [i] . a ai )
            }
        }
        ( string_push_str m ` x ` )
        ( string_push_int m n )
        ( string_push_str m `]` )
        : ~ i k 0
        ~ & < k n < k 8 {
            ( string_push_str m ` ` )
            ? == . a atype 8 {
                ?? ( vec_get [String] . a astr k ) {
                    T sv → { ( string_push_str m ( string_data sv ) ) }
                    F → {}
                }
            } {
                ? | == . a atype 6 == . a atype 12 {
                    ?? ( vec_get [f] . a af k ) {
                        T x → { ( string_push_float m x ) }
                        F → {}
                    }
                } {
                    ?? ( vec_get [i] . a ai k ) {
                        T x → { ( string_push_int m x ) }
                        F → {}
                    }
                }
            }
            = k + k 1
        }
        ? > n 8 { ( string_push_str m ` …` ) } {}
        ^ m
    } {}
    ( string_push_str m ( __gg_vt_name vt ) )
    ( string_push_str m ` ` )
    ? | == vt 6 == vt 12 { ( string_push_float m . a fval ) } {
        ? == vt 7 { ( string_push_str m ? != . a ival 0 `true` `false` ) } {
            ( string_push_int m . a ival )
        }
    }
    ^ m
}

@ __gg_fmt_tensor GgufTensor t → String {
    : String m ( string_from ( string_data . t name ) )
    : ~ i pad - 40 ( string_len m )
    ~ > pad 0 {
        ( string_push_char m 32 )
        = pad - pad 1
    }
    ( string_push_str m ` ` )
    : s tn ( gguf_type_name . t gtype )
    ? ( nurl_str_eq tn `?` ) {
        ( string_push_str m `unknown(` )
        ( string_push_int m . t gtype )
        ( string_push_str m `)` )
    } {
        ( string_push_str m tn )
    }
    ( string_push_str m ` [` )
    ( string_push_int m . t d0 )
    ? >= . t nd 2 {
        ( string_push_str m ` ` )
        ( string_push_int m . t d1 )
    } {}
    ? >= . t nd 3 {
        ( string_push_str m ` ` )
        ( string_push_int m . t d2 )
    } {}
    ? >= . t nd 4 {
        ( string_push_str m ` ` )
        ( string_push_int m . t d3 )
    } {}
    ( string_push_str m `] ` )
    ? >= . t nbytes 0 { ( string_push_int m . t nbytes ) } { ( string_push_str m `?` ) }
    ( string_push_str m ` B @ ` )
    ( string_push_int m . t offset )
    ^ m
}

@ __gg_print_owned String m → v {
    ( nurl_print ( string_data m ) )
    ( nurl_print `\n` )
}

@ __gg_err String e → i {
    ( nurl_eprintln ( string_data e ) )
    ^ 1
}

@ __gg_info Gguf g → v {
    : String m ( string_from `GGUF v` )
    ( string_push_int m ( gguf_version g ) )
    ( string_push_str m ` — ` )
    ( string_push_int m ( gguf_n_kv g ) )
    ( string_push_str m ` kv, ` )
    ( string_push_int m ( gguf_n_tensors g ) )
    ( string_push_str m ` tensors, align ` )
    ( string_push_int m ( gguf_align g ) )
    ( string_push_str m `, data ` )
    ( string_push_int m ( gguf_data_size g ) )
    ( string_push_str m ` B` )
    : s arch ( gguf_kv_str_or g `general.architecture` `` )
    ? > ( nurl_str_len arch ) 0 {
        ( string_push_str m `, arch ` )
        ( string_push_str m arch )
    } {}
    : s nm ( gguf_kv_str_or g `general.name` `` )
    ? > ( nurl_str_len nm ) 0 {
        ( string_push_str m `, name ` )
        ( string_push_str m nm )
    } {}
    ( __gg_print_owned m )
}

@ __gg_cmd_dump Gguf g → v {
    ( __gg_info g )
    : ~ i k 0
    ~ < k ( gguf_n_kv g ) {
        ?? ( gguf_kv_at g k ) {
            T a → { ( __gg_print_owned ( __gg_fmt_kv a ) ) }
            F → {}
        }
        = k + k 1
    }
    = k 0
    ~ < k ( gguf_n_tensors g ) {
        ?? ( vec_get [GgufTensor] ( gguf_tensors g ) k ) {
            T t → { ( __gg_print_owned ( __gg_fmt_tensor t ) ) }
            F → {}
        }
        = k + k 1
    }
}

// Deep structural verify: parse invariants already held at open; add
// the pairwise overlap proof for every sizable tensor and count what
// could not be sized.
@ __gg_cmd_verify Gguf g → i {
    : i nt ( gguf_n_tensors g )
    : ~ i unsized 0
    : ~ i k 0
    ~ < k nt {
        ?? ( vec_get [GgufTensor] ( gguf_tensors g ) k ) {
            T t → { ? < . t nbytes 0 { = unsized + unsized 1 } {} }
            F → {}
        }
        = k + k 1
    }
    // In the order of their offsets a tensor shares bytes with one before it
    // exactly when it does with the one of those that reaches furthest.
    : ( Vec GgufTensor ) ts ( gguf_tensors g )
    : ( Vec i ) order ( vec_new [i] )
    = k 0
    ~ < k nt {
        ? >= . ( vec_at [GgufTensor] ts k ) nbytes 0 { ( vec_push [i] order k ) } {}
        = k + k 1
    }
    ( sort_by [i] order \ i x i y → i {
        : i ox . ( vec_at [GgufTensor] ts x ) offset
        : i oy . ( vec_at [GgufTensor] ts y ) offset
        ^ ? < ox oy -1 ? > ox oy 1 - x y
    } )
    : ~ i ova -1
    : ~ i ovb -1
    : ~ i far -1
    = k 0
    ~ < k ( vec_len [i] order ) {
        : i at_ ( vec_at [i] order k )
        : i from . ( vec_at [GgufTensor] ts at_ ) offset
        : i to + from . ( vec_at [GgufTensor] ts at_ ) nbytes
        ? < far 0 { = far at_ } {
            : i ffrom . ( vec_at [GgufTensor] ts far ) offset
            : i fto + ffrom . ( vec_at [GgufTensor] ts far ) nbytes
            ? & < from fto < ffrom to {
                = ova far
                = ovb at_
                = k ( vec_len [i] order )
            } {}
            ? > to fto { = far at_ } {}
        }
        = k + k 1
    }
    ? >= ova 0 {
        : ~ String m ( string_from `gguf: OVERLAP — tensors ` )
        ?? ( vec_get [GgufTensor] ( gguf_tensors g ) ova ) {
            T a → { ( string_push_str m ( string_data . a name ) ) }
            F → {}
        }
        ( string_push_str m ` and ` )
        ?? ( vec_get [GgufTensor] ( gguf_tensors g ) ovb ) {
            T a → { ( string_push_str m ( string_data . a name ) ) }
            F → {}
        }
        ( string_push_str m ` share bytes in the data section` )
        ^ ( __gg_err m )
    } {}
    : String m ( string_from `OK — GGUF v` )
    ( string_push_int m ( gguf_version g ) )
    ( string_push_str m `, ` )
    ( string_push_int m ( gguf_n_kv g ) )
    ( string_push_str m ` kv, ` )
    ( string_push_int m nt )
    ( string_push_str m ` tensors` )
    ? > unsized 0 {
        ( string_push_str m ` (` )
        ( string_push_int m unsized )
        ( string_push_str m ` of unknown type not size-checked)` )
    } {}
    ( string_push_str m `, all offsets aligned, in-bounds and disjoint` )
    ( __gg_print_owned m )
    ^ 0
}

// ── the reference sample (gen + selftest) ───────────────────────────

@ __st_push_f32 ( Vec u ) v f x → v {
    ( bytes_push_u32_le v # u32 ( f32_to_bits # f32 x ) )
}

// Payload builders for the reference tensors — shared between the
// in-memory writer's __st_build and the streaming-writer twin (which
// must produce a byte-identical file).
@ __st_payload_f32 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( __st_push_f32 b 0.0 )
    ( __st_push_f32 b 1.5 )
    ( __st_push_f32 b -2.25 )
    ( __st_push_f32 b 3.75 )
    ( __st_push_f32 b 100.0 )
    ( __st_push_f32 b -0.0078125 )
    ( __st_push_f32 b 6.5 )
    ( __st_push_f32 b -7.0 )
    ^ b
}

@ __st_payload_f16 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_push_u16_le b # u16 0 )
    ( bytes_push_u16_le b # u16 15360 )
    ( bytes_push_u16_le b # u16 49152 )
    ( bytes_push_u16_le b # u16 1 )
    ( bytes_push_u16_le b # u16 1023 )
    ( bytes_push_u16_le b # u16 31744 )
    ( bytes_push_u16_le b # u16 64512 )
    ( bytes_push_u16_le b # u16 32256 )
    ( bytes_push_u16_le b # u16 32768 )
    ^ b
}

@ __st_payload_bf16 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_push_u16_le b # u16 16256 )
    ( bytes_push_u16_le b # u16 49152 )
    ( bytes_push_u16_le b # u16 0 )
    ( bytes_push_u16_le b # u16 32640 )
    ^ b
}

@ __st_payload_q4_0 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_push_u16_le b # u16 15360 )
    : ~ i j 0
    ~ < j 16 {
        ( vec_push [u] b # u | j << - 15 j 4 )
        = j + j 1
    }
    ^ b
}

@ __st_payload_q4_1 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_push_u16_le b # u16 15360 )
    ( bytes_push_u16_le b # u16 51200 )
    : ~ i j 0
    ~ < j 16 {
        ( vec_push [u] b # u | j << - 15 j 4 )
        = j + j 1
    }
    ^ b
}

@ __st_payload_q8_0 → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_push_u16_le b # u16 14336 )
    : ~ i j 0
    ~ < j 31 {
        ( vec_push [u] b # u j )
        = j + j 1
    }
    ( vec_push [u] b # u 200 )
    ^ b
}

// Builds the reference sample: every KV type, and one tensor per
// dequantisable ggml type with hand-picked edge values (f16 subnormal,
// ±inf, NaN, negative quants).
@ __st_build → !GgufW String {
    : GgufW w ?? ( gw_new 32 ) {
        T w2 → w2
        F e → { ^ @ !GgufW String { F e } }
    }
    ( gw_kv_str w `general.architecture` `selftest` )
    ( gw_kv_str w `general.name` `gguf reference sample` )
    ( gw_kv_u32 w `selftest.u32` 4000000000 )
    ( gw_kv_i32 w `selftest.i32` -12345 )
    ( gw_kv_u64 w `selftest.u64` 8589934592 )
    ( gw_kv_i64 w `selftest.i64` -8589934592 )
    ( gw_kv_f32 w `selftest.f32` 1.5 )
    ( gw_kv_f64 w `selftest.f64` -2.25 )
    ( gw_kv_bool w `selftest.bool_t` T )
    ( gw_kv_bool w `selftest.bool_f` F )
    : ( Vec i ) ai ( vec_new [i] )
    ( vec_push [i] ai 3 )
    ( vec_push [i] ai -7 )
    ( vec_push [i] ai 42 )
    ( gw_kv_arr_i32 w `selftest.arr_i32` ai )
    : ( Vec f ) af ( vec_new [f] )
    ( vec_push [f] af 0.5 )
    ( vec_push [f] af -2.25 )
    ( gw_kv_arr_f32 w `selftest.arr_f32` af )
    : ( Vec String ) astr ( vec_new [String] )
    ( vec_push [String] astr ( string_from `alpha` ) )
    ( vec_push [String] astr ( string_from `beta` ) )
    ( vec_push [String] astr ( string_from `gamma` ) )
    ( gw_kv_arr_str w `selftest.arr_str` astr )

    // t_f32: 8 exactly-representable values
    : ( Vec u ) bf32 ( __st_payload_f32 )
    : !v String _r1 ( gw_tensor w `t_f32` 0 2 4 2 1 1 bf32 )

    // t_f16: 9 bit-exact edge cases incl. subnormals, ±inf, NaN, -0
    : ( Vec u ) bf16 ( __st_payload_f16 )
    : !v String _r2 ( gw_tensor w `t_f16` 1 1 9 1 1 1 bf16 )

    // t_bf16: shift-up transport
    : ( Vec u ) bbf ( __st_payload_bf16 )
    : !v String _r3 ( gw_tensor w `t_bf16` 30 1 4 1 1 1 bbf )

    // t_q4_0: one block, d = 1.0, qs[j] = j | (15-j)<<4
    : ( Vec u ) bq4 ( __st_payload_q4_0 )
    : !v String _r4 ( gw_tensor w `t_q4_0` 2 1 32 1 1 1 bq4 )

    // t_q4_1: d = 1.0, m = -8.0 — must decode identically to t_q4_0
    : ( Vec u ) bq41 ( __st_payload_q4_1 )
    : !v String _r5 ( gw_tensor w `t_q4_1` 3 1 32 1 1 1 bq41 )

    // t_q8_0: d = 0.5, q = 0..30 then -56
    : ( Vec u ) bq8 ( __st_payload_q8_0 )
    : !v String _r6 ( gw_tensor w `t_q8_0` 8 1 32 1 1 1 bq8 )
    ^ @ !GgufW String { T w }
}

: STCnt {
    i pass
    i fail
}

@ __st_ck inout STCnt cn b ok s name → v {
    ? ok { = . cn pass + . cn pass 1 } {
        = . cn fail + . cn fail 1
        ( nurl_print `  FAIL ` )
        ( nurl_print name )
        ( nurl_print `\n` )
    }
}

// f64 vector equality against a raw expected pointer + count
@ __st_vec_eq ( Vec f ) got ( Slice f ) exp i n → b {
    ? != ( vec_len [f] got ) n { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ < k n {
        ?? ( vec_get [f] got k ) {
            T x → { ? == x ( slice_at [f] exp k ) {} { = ok F } }
            F → { = ok F }
        }
        = k + k 1
    }
    ^ ok
}

// The streaming twin of __st_build: identical KVs and tensors through
// the gws_* API, one payload deliberately delivered in ragged chunks.
// Success = T; the caller byte-compares the result against the
// in-memory writer's file — the two paths must agree to the byte.
@ __st_stream_twin s outpath → b {
    : GgufS sw ?? ( gws_create outpath 32 ) {
        T sp → sp
        F _ → { ^ F }
    }
    ( gws_kv_str sw `general.architecture` `selftest` )
    ( gws_kv_str sw `general.name` `gguf reference sample` )
    ( gws_kv_u32 sw `selftest.u32` 4000000000 )
    ( gws_kv_i32 sw `selftest.i32` -12345 )
    ( gws_kv_u64 sw `selftest.u64` 8589934592 )
    ( gws_kv_i64 sw `selftest.i64` -8589934592 )
    ( gws_kv_f32 sw `selftest.f32` 1.5 )
    ( gws_kv_f64 sw `selftest.f64` -2.25 )
    ( gws_kv_bool sw `selftest.bool_t` T )
    ( gws_kv_bool sw `selftest.bool_f` F )
    : ( Vec i ) ai ( vec_new [i] )
    ( vec_push [i] ai 3 )
    ( vec_push [i] ai -7 )
    ( vec_push [i] ai 42 )
    ( gws_kv_arr_i32 sw `selftest.arr_i32` ai )
    : ( Vec f ) af ( vec_new [f] )
    ( vec_push [f] af 0.5 )
    ( vec_push [f] af -2.25 )
    ( gws_kv_arr_f32 sw `selftest.arr_f32` af )
    : ( Vec String ) astr ( vec_new [String] )
    ( vec_push [String] astr ( string_from `alpha` ) )
    ( vec_push [String] astr ( string_from `beta` ) )
    ( vec_push [String] astr ( string_from `gamma` ) )
    ( gws_kv_arr_str sw `selftest.arr_str` astr )

    : ~ b ok T
    ?? ( gws_tensor sw `t_f32` 0 2 4 2 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_tensor sw `t_f16` 1 1 9 1 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_tensor sw `t_bf16` 30 1 4 1 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_tensor sw `t_q4_0` 2 1 32 1 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_tensor sw `t_q4_1` 3 1 32 1 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_tensor sw `t_q8_0` 8 1 32 1 1 1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_begin_data sw ) { T _ → {} F _ → { = ok F } }

    // t_f32 arrives in ragged chunks — 13 bytes, then the rest — to
    // prove mid-tensor chunking reassembles exactly.
    : ( Vec u ) p1 ( __st_payload_f32 )
    : ( Vec u ) c1 ( vec_new [u] )
    : ~ i k 0
    ~ < k 13 {
        ?? ( vec_get [u] p1 k ) { T x → { ( vec_push [u] c1 x ) } F → {} }
        = k + k 1
    }
    : ( Vec u ) c2 ( vec_new [u] )
    ~ < k ( vec_len [u] p1 ) {
        ?? ( vec_get [u] p1 k ) { T x → { ( vec_push [u] c2 x ) } F → {} }
        = k + k 1
    }
    ?? ( gws_data sw c1 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_data sw c2 ) { T _ → {} F _ → { = ok F } }
    : ( Vec u ) p2 ( __st_payload_f16 )
    ?? ( gws_data sw p2 ) { T _ → {} F _ → { = ok F } }
    : ( Vec u ) p3 ( __st_payload_bf16 )
    ?? ( gws_data sw p3 ) { T _ → {} F _ → { = ok F } }
    : ( Vec u ) p4 ( __st_payload_q4_0 )
    ?? ( gws_data sw p4 ) { T _ → {} F _ → { = ok F } }
    : ( Vec u ) p5 ( __st_payload_q4_1 )
    ?? ( gws_data sw p5 ) { T _ → {} F _ → { = ok F } }
    : ( Vec u ) p6 ( __st_payload_q8_0 )
    ?? ( gws_data sw p6 ) { T _ → {} F _ → { = ok F } }
    ?? ( gws_finish sw ) { T _ → {} F _ → { = ok F } }
    ^ ok
}

// Streaming-writer misuse must fail with clean errors, and the quant
// encoders must round-trip through the dequant oracle.
@ __st_stream_quant inout STCnt cn s gwpath → v {
    // 1. the twin file is byte-identical to the in-memory writer's
    : !String IoErr tf ( fs_tempfile `/tmp` `gguf-selftest-stream.` )
    : ~ String spath ( string_new )
    ?? tf {
        T p → {
            = spath p
        }
        F _ → {}
    }
    ? > ( string_len spath ) 0 {
        ( __st_ck cn ( __st_stream_twin ( string_data spath ) ) `streaming writer completes` )
        : ~ b same F
        ?? ( read_file_bytes gwpath ) {
            T a → {
                ?? ( read_file_bytes ( string_data spath ) ) {
                    T b2 → {
                        ? == ( vec_len [u] a ) ( vec_len [u] b2 ) {
                            = same T
                            = same ( slice_bytes_eq ( slice_from_vec [u] a ) ( slice_from_vec [u] b2 ) )
                        } {}
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
        ( __st_ck cn same `streaming file is byte-identical to the in-memory writer's` )
        // and it parses
        ?? ( gguf_open ( string_data spath ) ) {
            T g → {
                ( __st_ck cn == ( gguf_n_tensors g ) 6 `streamed file parses (6 tensors)` )
                ( gguf_close g )
            }
            F e → {
                ( __st_ck cn F `streamed file parses` )
            }
        }
        ( file_delete ( string_data spath ) )
    } {}

    // 2. misuse: payload before begin_data, overrun, premature finish,
    //    declare after begin_data — every one a clean `gguf:` error
    : !String IoErr tf2 ( fs_tempfile `/tmp` `gguf-selftest-misuse.` )
    : ~ String mpath ( string_new )
    ?? tf2 {
        T p → {
            = mpath p
        }
        F _ → {}
    }
    ? > ( string_len mpath ) 0 {
        ?? ( gws_create ( string_data mpath ) 32 ) {
            T sw → {
                : ( Vec u ) some ( vec_new [u] )
                ( vec_push [u] some # u 1 )
                : ~ b early_rejected F
                ?? ( gws_data sw some ) {
                    T _ → {}
                    F e → {
                        = early_rejected T
                    }
                }
                ( __st_ck cn early_rejected `gws_data before begin_data rejected` )
                : !v String _rt ( gws_tensor sw `t` 0 1 8 1 1 1 )
                : ~ b dup_rejected F
                ?? ( gws_tensor sw `t` 0 1 8 1 1 1 ) {
                    T _ → {}
                    F e → {
                        = dup_rejected T
                    }
                }
                ( __st_ck cn dup_rejected `duplicate stream tensor rejected` )
                : !v String _rb ( gws_begin_data sw )
                : ~ b late_declare_rejected F
                ?? ( gws_tensor sw `t2` 0 1 8 1 1 1 ) {
                    T _ → {}
                    F e → {
                        = late_declare_rejected T
                    }
                }
                ( __st_ck cn late_declare_rejected `gws_tensor after begin_data rejected` )
                : ~ b early_finish_rejected F
                ?? ( gws_finish sw ) {
                    T _ → {}
                    F e → {
                        = early_finish_rejected T
                    }
                }
                ( __st_ck cn early_finish_rejected `gws_finish without payload rejected` )
                // 33 bytes into a 32-byte tensor = overrun
                : ( Vec u ) big ( vec_new [u] )
                : ~ i k 0
                ~ < k 33 {
                    ( vec_push [u] big # u 0 )
                    = k + k 1
                }
                : ~ b overrun_rejected F
                ?? ( gws_data sw big ) {
                    T _ → {}
                    F e → {
                        = overrun_rejected T
                    }
                }
                ( __st_ck cn overrun_rejected `payload overrun rejected` )
            }
            F _ → {}
        }
        ( file_delete ( string_data mpath ) )
    } {}

    // 3. quant encoders vs the dequant oracle
    // f16: exactly-representable values must round-trip bit-exactly
    : ( Vec u ) xf ( vec_new [u] )
    ( __st_push_f32 xf 1.5 )
    ( __st_push_f32 xf -2.25 )
    ( __st_push_f32 xf 0.0 )
    ( __st_push_f32 xf 65504.0 )
    ?? ( gq_f16_encode xf ) {
        T enc → {
            : ( Vec i ) EB ( vec_new [i] )
            ( vec_push [i] EB 15872 ) ( vec_push [i] EB 49280 ) ( vec_push [i] EB 0 ) ( vec_push [i] EB 31743 )
            : ( Slice u ) EP ( slice_from_vec [u] enc )
            : ~ b ok == ( vec_len [u] enc ) 8
            : ~ i k 0
            ~ < k 4 {
                : i got ( slice_u16_le EP * k 2 )
                ? == got ( vec_at [i] EB k ) {} { = ok F }
                = k + k 1
            }
            ( __st_ck cn ok `gq_f16_encode bit-exact on representable values` )
        }
        F e → {
            ( __st_ck cn F `gq_f16_encode` )
        }
    }
    // bf16: 1.0 / -2.0 / 0.5 are bf16-exact
    : ( Vec u ) xb ( vec_new [u] )
    ( __st_push_f32 xb 1.0 )
    ( __st_push_f32 xb -2.0 )
    ( __st_push_f32 xb 0.5 )
    ( __st_push_f32 xb 0.0 )
    ?? ( gq_bf16_encode xb ) {
        T enc → {
            : ( Vec i ) EB ( vec_new [i] )
            ( vec_push [i] EB 16256 ) ( vec_push [i] EB 49152 ) ( vec_push [i] EB 16128 ) ( vec_push [i] EB 0 )
            : ( Slice u ) EP ( slice_from_vec [u] enc )
            : ~ b ok == ( vec_len [u] enc ) 8
            : ~ i k 0
            ~ < k 4 {
                : i got ( slice_u16_le EP * k 2 )
                ? == got ( vec_at [i] EB k ) {} { = ok F }
                = k + k 1
            }
            ( __st_ck cn ok `gq_bf16_encode bit-exact on representable values` )
        }
        F e → {
            ( __st_ck cn F `gq_bf16_encode` )
        }
    }
    // Q8_0 block with amax 127 → d = 1.0 (f16-exact) → integers survive
    // the round trip untouched.
    : ( Vec u ) xq ( vec_new [u] )
    : ~ i j 0
    ~ < j 32 {
        ( __st_push_f32 xq # f - * j 8 127 )
        = j + j 1
    }
    // block 2: all zeros → d = 0, quants 0
    = j 0
    ~ < j 32 {
        ( __st_push_f32 xq 0.0 )
        = j + j 1
    }
    ?? ( gq_q8_0_encode xq ) {
        T enc → {
            : ~ b ok == ( vec_len [u] enc ) 68
            // decode through the oracle: wrap in a writer+parser round trip
            ?? ( gw_new 32 ) {
                T w → {
                    ?? ( gw_tensor w `q` 8 1 64 1 1 1 enc ) { T _ → {} F _ → { = ok F } }
                    : ( Vec u ) img ( gw_finish w )
                    ?? ( gguf_parse_bytes img ) {
                        T g → {
                            ?? ( gguf_dequant_f64 g 0 ) {
                                T got → {
                                    ? == ( vec_len [f] got ) 64 {} { = ok F }
                                    : ~ i k 0
                                    ~ < k 64 {
                                        : f want ? < k 32 # f - * k 8 127 0.0
                                        ?? ( vec_get [f] got k ) {
                                            T x → { ? == x want {} { = ok F } }
                                            F → { = ok F }
                                        }
                                        = k + k 1
                                    }
                                }
                                F e → {
                                    = ok F
                                }
                            }
                            ( gguf_close g )
                        }
                        F e → {
                            = ok F
                        }
                    }
                }
                F _ → {}
            }
            ( __st_ck cn ok `gq_q8_0_encode exact round trip (d=1 block + zero block)` )
        }
        F e → {
            ( __st_ck cn F `gq_q8_0_encode` )
        }
    }
    // Q8_0 error bound on pseudo-random data: |x − x̂| ≤ 0.65·d per block
    : ( Vec u ) xr ( vec_new [u] )
    : ( Vec f ) xrf ( vec_new [f] )
    : ~ i seed 12345
    = j 0
    ~ < j 96 {
        = seed % + * seed 1103515245 12345 2147483648
        : f x - / # f seed 1073741824.0 1.0
        ( vec_push [f] xrf x )
        ( __st_push_f32 xr x )
        = j + j 1
    }
    ?? ( gq_q8_0_encode xr ) {
        T enc → {
            : ~ b ok T
            : ( Slice u ) EP ( slice_from_vec [u] enc )
            : ~ i b2 0
            ~ < b2 3 {
                : f d ( gg_f16_to_f ( slice_u16_le EP * b2 34 ) )
                : f bound + * 0.65 d 0.000001
                : ~ i k 0
                ~ < k 32 {
                    : ~ f x 0.0
                    ?? ( vec_get [f] xrf + * b2 32 k ) { T v2 → { = x v2 } F → {} }
                    : ~ i q # i ( slice_at [u] EP + + * b2 34 2 k )
                    ? > q 127 { = q - q 256 } {}
                    : f err - x * d # f q
                    : f aerr ? < err 0.0 - 0.0 err err
                    ? <= aerr bound {} { = ok F }
                    = k + k 1
                }
                = b2 + b2 1
            }
            ( __st_ck cn ok `gq_q8_0_encode error within 0.65·d on random data` )
        }
        F e → {
            ( __st_ck cn F `gq_q8_0_encode random` )
        }
    }
    // encoder input validation
    : ~ b q8_badlen_rejected F
    ?? ( gq_q8_0_encode xf ) {
        T _ → {}
        F _ → {
            = q8_badlen_rejected T
        }
    }
    ( __st_ck cn q8_badlen_rejected `Q8_0 encode rejects a non-multiple-of-32 input` )
}

// One file of a two-file split sample: part `no` holding tensor `tn` (8
// f32 values, base `v0`), the first carrying split.tensors.count `cnt`.
@ __st_split_part s path i no i cnt s tn f v0 → b {
    : GgufW w ?? ( gw_new 32 ) { T w2 → w2 F _ → { ^ F } }
    ? == no 0 { ( gw_kv_str w `general.architecture` `selftest` ) } {}
    ( gw_kv_u32 w `split.no` no )
    ( gw_kv_u32 w `split.count` 2 )
    ? == no 0 { ( gw_kv_i32 w `split.tensors.count` cnt ) } {}
    : ( Vec u ) b ( vec_new [u] )
    : ~ i k 0
    ~ < k 8 { ( __st_push_f32 b + v0 # f k ) = k + k 1 }
    : !v String _t ( gw_tensor w tn 0 1 8 1 1 1 b )
    ?? ( gw_write w path ) { T _ → { ^ T } F _ → { ^ F } }
}

// The first value of tensor `tn` of `g` (-1 when absent).
@ __st_first Gguf g s tn → f {
    : i ti ( gguf_find_tensor g tn )
    ? < ti 0 { ^ -1.0 } {}
    ?? ( gguf_tensor_at g ti ) {
        T t → {
            : ( Slice u ) by ( gguf_tensor_bytes g t )
            : i bits | | | # i ( slice_at [u] by 0 ) << # i ( slice_at [u] by 1 ) 8 << # i ( slice_at [u] by 2 ) 16 << # i ( slice_at [u] by 3 ) 24
            ^ # f ( bits_to_f32 bits )
        }
        F → { ^ -1.0 }
    }
}

// Split models: the files gguf-split names beside each other join into one
// table, each tensor read from its own file; a missing part, parts out of
// order, a wrong split.tensors.count and a name in two files are refused.
@ __st_split inout STCnt cn s base → v {
    : String p1 ( gguf_split_path_of base 0 )
    : String p2 ( gguf_split_path_of base 1 )
    ( __st_ck cn ( __st_split_part ( string_data p1 ) 0 2 `a` 1.0 ) `split: write part 1` )
    // alone (part 2 not written yet): one file, one missing
    ?? ( gguf_open ( string_data p1 ) ) {
        T g → { ( __st_ck cn & == ( gguf_n_tensors g ) 1 == ( gguf_parts_missing g ) 1 `split: a lone first part says one is missing` ) }
        F _ → { ( __st_ck cn F `split: a lone first part opens` ) }
    }
    ( __st_ck cn ( __st_split_part ( string_data p2 ) 1 2 `b` 10.0 ) `split: write part 2` )
    ?? ( gguf_open ( string_data p1 ) ) {
        T g → {
            ( __st_ck cn & == ( gguf_n_tensors g ) 2 == ( gguf_parts_missing g ) 0 `split: the parts beside it join` )
            ( __st_ck cn & == ( __st_first g `a` ) 1.0 == ( __st_first g `b` ) 10.0 `split: each tensor read from its own file` )
        }
        F e → { ( __st_ck cn F `split: the parts beside it join` ) }
    }
    : ( Vec String ) rev ( vec_new [String] )
    ( vec_push [String] rev ( string_clone p2 ) )
    ( vec_push [String] rev ( string_clone p1 ) )
    ?? ( gguf_open_parts rev ) { T _ → { ( __st_ck cn F `split: parts out of order refused` ) } F _ → { ( __st_ck cn T `split: parts out of order refused` ) } }
    // a count that does not match
    ( __st_ck cn ( __st_split_part ( string_data p1 ) 0 3 `a` 1.0 ) `split: rewrite part 1` )
    ?? ( gguf_open ( string_data p1 ) ) { T _ → { ( __st_ck cn F `split: a wrong tensor count refused` ) } F _ → { ( __st_ck cn T `split: a wrong tensor count refused` ) } }
    // a name in both files
    ( __st_ck cn ( __st_split_part ( string_data p1 ) 0 2 `b` 1.0 ) `split: rewrite part 1` )
    ?? ( gguf_open ( string_data p1 ) ) { T _ → { ( __st_ck cn F `split: a name in two files refused` ) } F _ → { ( __st_ck cn T `split: a name in two files refused` ) } }
    // two files that both say they are the second
    ( __st_ck cn ( __st_split_part ( string_data p1 ) 1 2 `a` 1.0 ) `split: rewrite part 1 as part 2` )
    ( __st_ck cn ( __st_split_part ( string_data p2 ) 1 2 `b` 10.0 ) `split: rewrite part 2` )
    : ( Vec String ) two ( vec_new [String] )
    ( vec_push [String] two ( string_clone p1 ) )
    ( vec_push [String] two ( string_clone p2 ) )
    ?? ( gguf_open_parts two ) { T _ → { ( __st_ck cn F `split: a first file that is not part 1 refused` ) } F _ → { ( __st_ck cn T `split: a first file that is not part 1 refused` ) } }
    ( file_delete ( string_data p1 ) )
    ( file_delete ( string_data p2 ) )
}

// base-0000k-of-00002.gguf (k = part + 1)
@ gguf_split_path_of s base i part → String {
    : ~ String first ( string_from base )
    ( string_push_str first `-00001-of-00002.gguf` )
    ? == part 0 { ^ first } {}
    ^ ( gguf_split_path ( string_data first ) part 2 )
}

@ __st_run → i {
    : ~ STCnt cn @ STCnt { 0 0 }
    : GgufW w ?? ( __st_build ) {
        T w0 → w0
        F e → {
            ( nurl_eprintln ( string_data e ) )
            ^ 1
        }
    }
    : !String IoErr tf ( fs_tempfile `/tmp` `gguf-selftest.` )
    : ~ String path ( string_new )
    ?? tf {
        T p → {
            = path p
        }
        F _ → {
            ( nurl_eprintln `selftest: cannot create a temp file under /tmp` )
            ^ 1
        }
    }
    : !v String wr ( gw_write w ( string_data path ) )
    ?? wr {
        T _ → {}
        F e → {
            ( nurl_eprintln ( string_data e ) )
            ( file_delete ( string_data path ) )
            ^ 1
        }
    }

    : !Gguf String orr ( gguf_open ( string_data path ) )
    : ~ i rc 0
    ?? orr {
        T g → {
            ( __st_ck cn == ( gguf_version g ) 3 `version is 3` )
            ( __st_ck cn == ( gguf_align g ) 32 `alignment is 32` )
            ( __st_ck cn == ( gguf_n_kv g ) 14 `kv count` )
            ( __st_ck cn == ( gguf_n_tensors g ) 6 `tensor count` )
            ( __st_ck cn != 0 ( nurl_str_eq ( gguf_kv_str_or g `general.architecture` `` ) `selftest` ) `str kv` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.u32` 0 ) 4000000000 `u32 kv` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.i32` 0 ) -12345 `i32 kv (negative)` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.u64` 0 ) 8589934592 `u64 kv (> 32 bit)` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.i64` 0 ) -8589934592 `i64 kv (negative)` )
            ( __st_ck cn == ( gguf_kv_f_or g `selftest.f32` 0.0 ) 1.5 `f32 kv` )
            ( __st_ck cn == ( gguf_kv_f_or g `selftest.f64` 0.0 ) -2.25 `f64 kv` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.bool_t` 0 ) 1 `bool kv true` )
            ( __st_ck cn == ( gguf_kv_int_or g `selftest.bool_f` 1 ) 0 `bool kv false` )
            ( __st_ck cn == ( gguf_kv_int_or g `general.alignment` 0 ) 32 `alignment kv emitted` )
            ( __st_ck cn == ( gguf_kv_int_or g `no.such.key` -1 ) -1 `absent kv falls to default` )

            : i ai_idx ( gguf_find_kv g `selftest.arr_i32` )
            ( __st_ck cn >= ai_idx 0 `arr_i32 present` )
            ? >= ai_idx 0 {
                ?? ( gguf_kv_at g ai_idx ) {
                    T a → {
                        ( __st_ck cn == ( vec_len [i] . a ai ) 3 `arr_i32 length` )
                        : ~ i v1 0
                        ?? ( vec_get [i] . a ai 1 ) { T x → { = v1 x } F → {} }
                        ( __st_ck cn == v1 -7 `arr_i32 negative element` )
                    }
                    F → {}
                }
            } {}
            : i as_idx ( gguf_find_kv g `selftest.arr_str` )
            ( __st_ck cn >= as_idx 0 `arr_str present` )
            ? >= as_idx 0 {
                ?? ( gguf_kv_at g as_idx ) {
                    T a → {
                        ( __st_ck cn == ( vec_len [String] . a astr ) 3 `arr_str length` )
                        : ~ b ok F
                        ?? ( vec_get [String] . a astr 2 ) {
                            T sv → { = ok ( string_eq_raw sv `gamma` ) }
                            F → {}
                        }
                        ( __st_ck cn ok `arr_str element` )
                    }
                    F → {}
                }
            } {}

            // t_f32 round-trips bit-exactly
            : i tf32 ( gguf_find_tensor g `t_f32` )
            ( __st_ck cn >= tf32 0 `t_f32 present` )
            ? >= tf32 0 {
                ?? ( vec_get [GgufTensor] ( gguf_tensors g ) tf32 ) {
                    T t → {
                        ( __st_ck cn & == . t nd 2 & == . t d0 4 == . t d1 2 `t_f32 dims` )
                        ( __st_ck cn == . t nelems 8 `t_f32 nelems` )
                        ( __st_ck cn == . t nbytes 32 `t_f32 nbytes` )
                    }
                    F → {}
                }
                : !( Vec f ) String dr ( gguf_dequant_f64 g tf32 )
                ?? dr {
                    T got → {
                        : ( Vec f ) f32exp ( vec_new [f] )
                        ( vec_push [f] f32exp 0.0 ) ( vec_push [f] f32exp 1.5 ) ( vec_push [f] f32exp -2.25 ) ( vec_push [f] f32exp 3.75 )
                        ( vec_push [f] f32exp 100.0 ) ( vec_push [f] f32exp -0.0078125 ) ( vec_push [f] f32exp 6.5 ) ( vec_push [f] f32exp -7.0 )
                        ( __st_ck cn ( __st_vec_eq got ( slice_from_vec [f] f32exp ) 8 ) `t_f32 dequant values` )
                    }
                    F e → {
                        ( __st_ck cn F `t_f32 dequant` )
                    }
                }
            } {}

            // t_f16: IEEE edge table, bit-for-bit
            : i tf16 ( gguf_find_tensor g `t_f16` )
            ( __st_ck cn >= tf16 0 `t_f16 present` )
            ? >= tf16 0 {
                : !( Vec u ) String dr ( gguf_dequant g tf16 )
                ?? dr {
                    T got → {
                        : ( Vec i ) EP ( vec_new [i] )
                        ( vec_push [i] EP 0 ) ( vec_push [i] EP 1065353216 ) ( vec_push [i] EP 3221225472 ) ( vec_push [i] EP 864026624 ) ( vec_push [i] EP 947896320 ) ( vec_push [i] EP 2139095040 ) ( vec_push [i] EP 4286578688 ) ( vec_push [i] EP 2143289344 ) ( vec_push [i] EP 2147483648 )
                        : ~ b ok == ( vec_len [u] got ) 36
                        : ~ i k 0
                        ~ < k 9 {
                            : ~ i gb -1
                            ?? ( bytes_read_u32_le got * k 4 ) {
                                T x → { = gb # i x }
                                F → {}
                            }
                            ? == gb ( vec_at [i] EP k ) {} { = ok F }
                            = k + k 1
                        }
                        ( __st_ck cn ok `t_f16 bit-exact (incl. subnormal/inf/NaN/-0)` )
                    }
                    F e → {
                        ( __st_ck cn F `t_f16 dequant` )
                    }
                }
            } {}

            // t_bf16
            : i tbf ( gguf_find_tensor g `t_bf16` )
            ? >= tbf 0 {
                : !( Vec u ) String dr ( gguf_dequant g tbf )
                ?? dr {
                    T got → {
                        : ( Vec i ) EP ( vec_new [i] )
                        ( vec_push [i] EP 1065353216 ) ( vec_push [i] EP 3221225472 ) ( vec_push [i] EP 0 ) ( vec_push [i] EP 2139095040 )
                        : ~ b ok == ( vec_len [u] got ) 16
                        : ~ i k 0
                        ~ < k 4 {
                            : ~ i gb -1
                            ?? ( bytes_read_u32_le got * k 4 ) {
                                T x → { = gb # i x }
                                F → {}
                            }
                            ? == gb ( vec_at [i] EP k ) {} { = ok F }
                            = k + k 1
                        }
                        ( __st_ck cn ok `t_bf16 bit-exact` )
                    }
                    F e → {
                        ( __st_ck cn F `t_bf16 dequant` )
                    }
                }
            } { ( __st_ck cn F `t_bf16 present` ) }

            // t_q4_0: element k = k-8 (k<16), 7-(k-16) (k≥16)
            : i tq4 ( gguf_find_tensor g `t_q4_0` )
            : ( Vec f ) q4exp ( vec_new [f] )
            : ~ i k 0
            ~ < k 16 {
                ( vec_push [f] q4exp # f - k 8 )
                = k + k 1
            }
            = k 0
            ~ < k 16 {
                ( vec_push [f] q4exp # f - 7 k )
                = k + k 1
            }
            ? >= tq4 0 {
                : !( Vec f ) String dr ( gguf_dequant_f64 g tq4 )
                ?? dr {
                    T got → {
                        ( __st_ck cn ( __st_vec_eq got ( slice_from_vec [f] q4exp ) 32 ) `t_q4_0 dequant values` )
                    }
                    F e → {
                        ( __st_ck cn F `t_q4_0 dequant` )
                    }
                }
            } { ( __st_ck cn F `t_q4_0 present` ) }

            // t_q4_1 with d=1, m=-8 must equal t_q4_0
            : i tq41 ( gguf_find_tensor g `t_q4_1` )
            ? >= tq41 0 {
                : !( Vec f ) String dr ( gguf_dequant_f64 g tq41 )
                ?? dr {
                    T got → {
                        ( __st_ck cn ( __st_vec_eq got ( slice_from_vec [f] q4exp ) 32 ) `t_q4_1 equals t_q4_0 (d=1, m=-8)` )
                    }
                    F e → {
                        ( __st_ck cn F `t_q4_1 dequant` )
                    }
                }
            } { ( __st_ck cn F `t_q4_1 present` ) }

            // t_q8_0: 0.5*k, last = -28
            : i tq8 ( gguf_find_tensor g `t_q8_0` )
            ? >= tq8 0 {
                : !( Vec f ) String dr ( gguf_dequant_f64 g tq8 )
                ?? dr {
                    T got → {
                        : ( Vec f ) q8exp ( vec_new [f] )
                        = k 0
                        ~ < k 31 {
                            ( vec_push [f] q8exp * 0.5 # f k )
                            = k + k 1
                        }
                        ( vec_push [f] q8exp -28.0 )
                        ( __st_ck cn ( __st_vec_eq got ( slice_from_vec [f] q8exp ) 32 ) `t_q8_0 dequant (incl. negative q)` )
                    }
                    F e → {
                        ( __st_ck cn F `t_q8_0 dequant` )
                    }
                }
            } { ( __st_ck cn F `t_q8_0 present` ) }

            // unknown tensor / bad index are clean errors
            ( __st_ck cn < ( gguf_find_tensor g `no_such_tensor` ) 0 `absent tensor → -1` )
            : !( Vec u ) String bad ( gguf_dequant g 99 )
            ?? bad {
                T got2 → {
                    ( __st_ck cn F `out-of-range dequant must fail` )
                }
                F e → {
                    ( __st_ck cn T `out-of-range dequant fails cleanly` )
                }
            }
            ( gguf_close g )
        }
        F e → {
            ( nurl_eprintln ( string_data e ) )
            = rc 1
        }
    }

    // second path: parse the same image from an in-memory buffer
    ? == rc 0 {
        : !( Vec u ) IoErr br ( read_file_bytes ( string_data path ) )
        ?? br {
            T img → {
                // the Gguf keeps the buffer it parses: hand it a copy, the
                // original is corrupted below
                : !Gguf String pr ( gguf_parse_bytes ( vec_clone [u] img ) )
                ?? pr {
                    T g → {
                        ( __st_ck cn == ( gguf_n_tensors g ) 6 `parse_bytes sees the same tensors` )
                        ( gguf_close g )
                    }
                    F e → {
                        ( __st_ck cn F `parse_bytes` )
                    }
                }
                // corrupt the magic in memory → must fail
                ( vec_set [u] img 0 # u 88 )
                : !Gguf String cr ( gguf_parse_bytes img )
                ?? cr {
                    T g → {
                        ( gguf_close g )
                        ( __st_ck cn F `bad magic must be rejected` )
                    }
                    F e → {
                        ( __st_ck cn T `bad magic rejected` )
                    }
                }
            }
            F _ → { ( __st_ck cn F `re-read sample file` ) }
        }
        // tiny buffer → clean error
        : ( Vec u ) tiny ( vec_new [u] )
        ( vec_push [u] tiny # u 71 )
        ( vec_push [u] tiny # u 71 )
        : !Gguf String tr ( gguf_parse_bytes tiny )
        ?? tr {
            T g → {
                ( gguf_close g )
                ( __st_ck cn F `truncated buffer must be rejected` )
            }
            F e → {
                ( __st_ck cn T `truncated buffer rejected` )
            }
        }
    } {}

    // the streaming writer + quant encoders, against the same sample
    ? == rc 0 { ( __st_stream_quant cn ( string_data path ) ) } {}
    ? == rc 0 { ( __st_split cn ( string_data path ) ) } {}

    ( file_delete ( string_data path ) )
    ? != rc 0 { ^ rc } {}
    : String m ( string_from `selftest: ` )
    ( string_push_int m . cn pass )
    ( string_push_str m ` passed, ` )
    ( string_push_int m . cn fail )
    ( string_push_str m ` failed` )
    ( __gg_print_owned m )
    ^ ? > . cn fail 0 1 0
}

// String vs raw-literal equality (helper for selftest)
@ string_eq_raw String a s raw → b {
    ^ ? ( nurl_str_eq ( string_data a ) raw ) T F
}

@ main → i {
    : ArgParser p ( args_new `gguf` `Inspect, verify and export GGUF model containers (parser treats every file as untrusted input).` )
    ( args_opt p `output` 111 `FILE` `for export: write the f32-LE tensor here` )
    ( args_flag p `help` 104 `show this help` )
    ( args_flag p `version` 0 `print the version` )
    ? ( args_parse_argv p ) {} {
        ( nurl_eprintln ( args_error p ) )
        ^ 2
    }
    ? ( args_present p `help` ) {
        : String u ( args_usage p )
        ( nurl_print ( string_data u ) )
        ( nurl_print `\ncommands:\n  info <file> · dump <file> · kv <file> <key> · tensors <file>\n  verify <file> · export <file> <tensor> -o out.f32\n  gen <out.gguf> · selftest\n` )
        ^ 0
    } {}
    ? ( args_present p `version` ) {
        ( nurl_print `gguf ` ) ( nurl_print ( pkg_version ) ) ( nurl_print `\n` )
        ^ 0
    } {}
    ? < ( args_positional_count p ) 1 {
        ( nurl_eprintln `usage: gguf <info|dump|kv|tensors|verify|export|gen|selftest> … (gguf --help)` )
        ^ 2
    } {}
    : ( Vec String ) pos ( args_positionals p )
    : ~ s cmd ``
    ?? ( vec_get [String] pos 0 ) {
        T c → { = cmd ( string_data c ) }
        F → {}
    }
    : ~ String a1 ( string_new )
    ? >= ( args_positional_count p ) 2 {
        ?? ( vec_get [String] pos 1 ) {
            T v2 → {
                = a1 ( string_from ( string_data v2 ) )
            }
            F → {}
        }
    } {}
    : ~ String a2 ( string_new )
    ? >= ( args_positional_count p ) 3 {
        ?? ( vec_get [String] pos 2 ) {
            T v2 → {
                = a2 ( string_from ( string_data v2 ) )
            }
            F → {}
        }
    } {}

    ? ( nurl_str_eq cmd `selftest` ) {
        : i rc ( __st_run )
        ^ rc
    } {}

    ? ( nurl_str_eq cmd `gen` ) {
        ? == ( string_len a1 ) 0 {
            ^ ( __gg_err ( string_from `gguf: gen needs an output path` ) )
        } {}
        : GgufW w ?? ( __st_build ) {
            T w0 → w0
            F e → { ^ ( __gg_err e ) }
        }
        : !v String wr ( gw_write w ( string_data a1 ) )
        : ~ i rc 0
        ?? wr {
            T _ → {}
            F e → { = rc ( __gg_err e ) }
        }
        ^ rc
    } {}

    // every remaining command opens a file first
    ? == ( string_len a1 ) 0 {
        ^ ( __gg_err ( string_from `gguf: this command needs a file argument (gguf --help)` ) )
    } {}
    : !Gguf String orr ( gguf_open ( string_data a1 ) )
    : ~ i rc 0
    ?? orr {
        T g → {
            ? ( nurl_str_eq cmd `info` ) {
                ( __gg_info g )
            } {
                ? ( nurl_str_eq cmd `dump` ) {
                    ( __gg_cmd_dump g )
                } {
                    ? ( nurl_str_eq cmd `tensors` ) {
                        : ~ i k 0
                        ~ < k ( gguf_n_tensors g ) {
                            ?? ( vec_get [GgufTensor] ( gguf_tensors g ) k ) {
                                T t → { ( __gg_print_owned ( __gg_fmt_tensor t ) ) }
                                F → {}
                            }
                            = k + k 1
                        }
                    } {
                        ? ( nurl_str_eq cmd `verify` ) {
                            = rc ( __gg_cmd_verify g )
                        } {
                            ? ( nurl_str_eq cmd `kv` ) {
                                : i idx ( gguf_find_kv g ( string_data a2 ) )
                                ? < idx 0 {
                                    = rc ( __gg_err ( string_from `gguf: no such metadata key` ) )
                                } {
                                    ?? ( gguf_kv_at g idx ) {
                                        T a → { ( __gg_print_owned ( __gg_fmt_kv a ) ) }
                                        F → {}
                                    }
                                }
                            } {
                                ? ( nurl_str_eq cmd `export` ) {
                                    : i idx ( gguf_find_tensor g ( string_data a2 ) )
                                    ? < idx 0 {
                                        = rc ( __gg_err ( string_from `gguf: no such tensor` ) )
                                    } {
                                        : !( Vec u ) String dr ( gguf_dequant g idx )
                                        ?? dr {
                                            T raw → {
                                                : ?String oo ( args_value p `output` )
                                                ?? oo {
                                                    T out → {
                                                        : !v IoErr wr2 ( write_file_bytes ( string_data out ) raw )
                                                        ?? wr2 {
                                                            T _ → {
                                                                : String m ( string_from `wrote ` )
                                                                ( string_push_int m ( vec_len [u] raw ) )
                                                                ( string_push_str m ` bytes of f32-LE` )
                                                                ( __gg_print_owned m )
                                                            }
                                                            F _ → { = rc ( __gg_err ( string_from `gguf: cannot write the output file` ) ) }
                                                        }
                                                    }
                                                    F → { = rc ( __gg_err ( string_from `gguf: export needs -o FILE` ) ) }
                                                }
                                            }
                                            F e → { = rc ( __gg_err e ) }
                                        }
                                    }
                                } {
                                    ( nurl_eprintln `gguf: unknown command (gguf --help)` )
                                    = rc 2
                                }
                            }
                        }
                    }
                }
            }
            ( gguf_close g )
        }
        F e → { = rc ( __gg_err e ) }
    }
    ^ rc
}
