// packages/nurllama/src/vision.nu — image input: a model's vision tower.
//
// A vision-language GGUF ships its vision tower apart, as an "mmproj" GGUF
// (general.architecture `clip`): a ViT that turns an image into rows of the
// language model's own embedding width, one row an image token. The
// language model then reads those rows where its prompt holds the image's
// placeholder tokens (<|image_pad|>), instead of the placeholder's own
// embedding (model.nu: llm_set_media).
//
// The tower here is Qwen3-VL's (clip.projector_type `qwen3vl_merger`),
// which Qwen3.5, Qwen3.8 and Qwen4 share:
//
//   preprocess   RGB, resized (Pillow's bicubic) to a multiple of 32 on each
//                side, as near the image's own size as the token budget
//                allows (HF's smart_resize), scaled to [-1, 1]
//   patches      16 × 16 pixels, ordered so each 2 × 2 block of patches —
//                one image token — is four consecutive rows
//   embed        a 16 × 16 conv (the two temporal kernels of the checkpoint
//                summed: a still image is one frame twice) + bias + the
//                learned 48 × 48 position table, resized bilinearly
//                (corners aligned) to the patch grid
//   27 blocks    LayerNorm → QKV → 2-D rotary (half the pairs turn with the
//                patch's row, half with its column) → attention over every
//                patch → out-projection → residual; LayerNorm → GELU MLP →
//                residual
//   merger       LayerNorm, four patches' rows side by side (an image token),
//                Linear → GELU → Linear to the language model's width
//
// It runs on the language model's own device (its GpuKit), in f32 with the
// weights as BF16 (an F16 or quantised tower is widened on the host).
// Attention takes gpukit's flash kernel, whose tile wants a 64- or
// 128-wide head: the 72-wide heads are zero-padded to 128, which changes
// no score (a zero adds nothing to a dot product) and no output column the
// tower keeps. The MLP's 4304 hidden columns are padded to 4320 for the
// BF16 GEMM's 32-column steps the same way (zero weights, zero bias).
//
//   vis_open      GpuKit kit b warp s path → !Vis String
//   vis_grid      Vis v i w i h → ( Vec i )         [tokens across, down]
//   vis_encode    Vis v Image im → !VisOut String
//   vis_reserve   s path i max_tokens → i           device bytes to set aside

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/ext/env.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/dequant.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `deps/gpukit/src/devops.nu`
$ `deps/image/src/image.nu`
$ `kernels.nu`

// One ViT block's weights.
: VisLayer {
    GkBuf ln1_w
    GkBuf ln1_b
    LkW qkv
    GkBuf qkv_b
    LkW o
    GkBuf o_b
    GkBuf ln2_w
    GkBuf ln2_b
    LkW up
    GkBuf up_b
    LkW down
    GkBuf down_b
}

: Vis {
    GpuKit kit
    b warp
    i ne  // the tower's width (1152)
    i nff  // its MLP's (4304)…
    i nffp  // …padded to the GEMM's 32 columns
    i nh  // heads (16)
    i hd  // head width (72)
    i ps  // patch side (16)
    i merge  // patches a token side (2)
    i proj  // the language model's width: a token's row
    i side  // the position table's grid side (48)
    f eps
    ( Vec f ) mean
    ( Vec f ) std
    i min_tok
    i max_tok
    LkW patch  // f32, ne × 3·ps·ps: both temporal kernels summed
    ( Vec f ) patch_b  // host: added with the position rows
    ( Vec f ) pos  // host, side² × ne
    ( Vec VisLayer ) layers
    GkBuf post_w
    GkBuf post_b
    LkW mm0
    GkBuf mm0_b
    LkW mm2
    GkBuf mm2_b
    i dev_bytes
}

// An encoded image: its tokens' rows (f32, proj wide, row-major over the
// token grid nx × ny).
: VisOut {
    ( Vec u ) rows
    i nx
    i ny
}

// The image tokens a side of the tower's budget may hold, at most:
// NURLLAMA_IMAGE_TOKENS (default 1024 — a 1024 × 1024 image), from 8 to
// 16384 (Qwen3-VL's own ceiling).
@ vis_max_tokens → i {
    : ~ i n 1024
    ?? ( env_get `NURLLAMA_IMAGE_TOKENS` ) {
        T v → { ?? ( string_to_int v ) { T x → { = n x } F _ → {} } }
        F → {}
    }
    ? < n 8 { = n 8 } {}
    ? > n 16384 { = n 16384 } {}
    ^ n
}

@ __vis_err s msg → !Vis String { ^ @ !Vis String { F ( string_from msg ) } }

@ __vis_f32_at ( Vec u ) b i k → f {
    : i o * k 4
    : i bits | | | # i ( vec_at [u] b o ) << # i ( vec_at [u] b + o 1 ) 8 << # i ( vec_at [u] b + o 2 ) 16 << # i ( vec_at [u] b + o 3 ) 24
    ^ # f ( bits_to_f32 bits )
}

// A tensor's values as host floats (any type gguf_dequant reads); empty
// when it is absent.
@ __vis_floats Gguf g s name → ( Vec f ) {
    : ~ ( Vec f ) out ( vec_new [f] )
    : i ti ( gguf_find_tensor g name )
    ? < ti 0 { ^ out } {}
    ?? ( gguf_dequant g ti ) {
        T raw → {
            : i n / ( vec_len [u] raw ) 4
            = out ( vec_with_cap [f] n )
            : ~ i k 0
            ~ < k n { ( vec_push [f] out ( __vis_f32_at raw k ) ) = k + k 1 }
        }
        F _e → {}
    }
    ^ out
}

// Host floats onto the device, zero-padded to `n` (none when they do not fit).
@ __vis_up_floats inout Vis v ( Vec f ) xs i n → GkBuf {
    ? | < n 1 > ( vec_len [f] xs ) n { ^ ( gk_buf_none GK_F32 ) } {}
    : ~ ( Vec u ) by ( vec_with_cap [u] * n 4 )
    : ~ i k 0
    ~ < k ( vec_len [f] xs ) { ( bytes_push_f32_le by # f32 ( vec_at [f] xs k ) ) = k + k 1 }
    : b _z ( vec_resize_zeroed [u] by * n 4 )
    : GkBuf b ( gk_dbuf_new . v kit n GK_F32 )
    ? ( gk_buf_ok b ) {} { ^ b }
    ? ( gk_dbuf_upload_bytes . v kit b ( slice_from_vec [u] by ) ) {} { ^ ( gk_buf_none GK_F32 ) }
    = . v dev_bytes + . v dev_bytes * n 4
    ^ b
}

// A vector tensor (a norm, a bias) onto the device as f32, zero-padded to `n`.
@ __vis_vec inout Vis v Gguf g s name i n → GkBuf {
    : ( Vec f ) xs ( __vis_floats g name )
    ? == ( vec_len [f] xs ) 0 { ^ ( gk_buf_none GK_F32 ) } {}
    ^ ( __vis_up_floats v xs n )
}

// A matrix of rows × cols (ne1 × ne0) onto the device as BF16, each row
// widened with zero columns to `pcols` and zero rows added to `prows`. A
// BF16 tensor goes up as it is stored; any other type through f32.
@ __vis_mat inout Vis v Gguf g s name i prows i pcols → LkW {
    : i ti ( gguf_find_tensor g name )
    ? < ti 0 { ^ ( lk_w_none ) } {}
    : ~ i cols 0
    : ~ i rows 0
    : ~ i gt -1
    ?? ( vec_get [GgufTensor] ( gguf_tensors g ) ti ) {
        T t → {
            = cols . t d0
            = rows . t d1
            = gt . t gtype
        }
        F → { ^ ( lk_w_none ) }
    }
    ? | | > cols pcols > rows prows < cols 1 { ^ ( lk_w_none ) } {}
    : i nb * * prows pcols 2
    : ~ ( Vec u ) out ( vec_with_cap [u] + nb 4 )
    : i padc * - pcols cols 2
    ? == gt 30 {
        ?? ( vec_get [GgufTensor] ( gguf_tensors g ) ti ) {
            T t → {
                : ( Slice u ) raw ( gguf_tensor_bytes g t )
                ? < ( slice_len [u] raw ) * * rows cols 2 { ^ ( lk_w_none ) } {}
                ? == padc 0 { ( bytes_extend_slice out ( slice_window [u] raw 0 * * rows cols 2 ) ) } {
                    : ~ i r 0
                    ~ < r rows {
                        ( bytes_extend_slice out ( slice_window [u] raw * * r cols 2 * cols 2 ) )
                        : b _p ( vec_resize_zeroed [u] out + ( vec_len [u] out ) padc )
                        = r + r 1
                    }
                }
            }
            F → { ^ ( lk_w_none ) }
        }
    } {
        ?? ( gguf_dequant g ti ) {
            T raw → {
                ? < ( vec_len [u] raw ) * * rows cols 4 { ^ ( lk_w_none ) } {}
                : ~ i r 0
                ~ < r rows {
                    : ~ i c 0
                    ~ < c cols {
                        : i o * + * r cols c 4
                        : i bits | | | # i ( vec_at [u] raw o ) << # i ( vec_at [u] raw + o 1 ) 8 << # i ( vec_at [u] raw + o 2 ) 16 << # i ( vec_at [u] raw + o 3 ) 24
                        ( bytes_push_u16_le out # u16 ( f32_bits_to_bf16_bits bits ) )
                        = c + c 1
                    }
                    : b _p ( vec_resize_zeroed [u] out + ( vec_len [u] out ) padc )
                    = r + r 1
                }
            }
            F _e → { ^ ( lk_w_none ) }
        }
    }
    : b _z ( vec_resize_zeroed [u] out + nb % - 4 % nb 4 4 )
    : GkBuf b ( gk_dbuf_new . v kit / ( vec_len [u] out ) 4 GK_F32 )
    ? ( gk_buf_ok b ) {} { ^ ( lk_w_none ) }
    ? ( gk_dbuf_upload_bytes . v kit b ( slice_from_vec [u] out ) ) {} { ^ ( lk_w_none ) }
    = . v dev_bytes + . v dev_bytes ( vec_len [u] out )
    ^ @ LkW { 30 ( gk_bbuf_of b 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_of b 0 / nb 2 T ) ( gk_buf_none GK_F32 ) }
}

@ __vis_pad32 i n → i { ^ * / + n 31 32 32 }

@ __vis_kv_i Gguf g s key i def → i { ^ ( gguf_kv_int_or g key def ) }

// The tower's float list at `key` (image_mean / image_std), or `def` three times.
@ __vis_kv_f3 Gguf g s key f def → ( Vec f ) {
    : ~ ( Vec f ) o ( vec_new [f] )
    : i ki ( gguf_find_kv g key )
    ? >= ki 0 {
        ?? ( gguf_kv_at g ki ) {
            T a → {
                : ~ i k 0
                ~ < k ( vec_len [f] . a af ) { ( vec_push [f] o ( vec_at [f] . a af k ) ) = k + k 1 }
            }
            F → {}
        }
    } {}
    ? == ( vec_len [f] o ) 3 { ^ o } {}
    : ~ ( Vec f ) d ( vec_new [f] )
    ( vec_push [f] d def ) ( vec_push [f] d def ) ( vec_push [f] d def )
    ^ d
}

// A projector this file runs: a Qwen3-VL merger tower.
@ __vis_check Gguf g → s {
    ? ( nurl_str_eq ( gguf_kv_str_or g `general.architecture` `` ) `clip` ) {} { ^ `not a vision projector (general.architecture is not clip)` }
    : s pt ( gguf_kv_str_or g `clip.projector_type` `` )
    ? ( nurl_str_eq pt `qwen3vl_merger` ) {} { ^ `the projector type is not qwen3vl_merger (Qwen3-VL, Qwen3.5, Qwen3.8, Qwen4) — the only one nurllama runs` }
    ? >= ( gguf_find_tensor g `v.deepstack.0.fc1.weight` ) 0 { ^ `a projector with deepstack layers (Qwen3-VL's own) is not supported` } {}
    ? < ( gguf_find_tensor g `v.patch_embd.weight` ) 0 { ^ `the projector has no v.patch_embd.weight` } {}
    ^ ``
}

// Device bytes a tower at `path` takes with images of up to `max_tok`
// tokens: its weights as they go up, the activations of the largest image
// and a margin for gpukit's attention. 0 when the file is not one.
@ vis_reserve s path i max_tok → i {
    ?? ( gguf_open path ) {
        T g → {
            ? == ( string_len ( string_from ( __vis_check g ) ) ) 0 {} { ^ 0 }
            : i ne ( __vis_kv_i g `clip.vision.embedding_length` 1152 )
            : i nffp ( __vis_pad32 ( __vis_kv_i g `clip.vision.feed_forward_length` 4304 ) )
            : i nl ( __vis_kv_i g `clip.vision.block_count` 27 )
            : i proj ( __vis_kv_i g `clip.vision.projection_dim` 2048 )
            : i nh ( __vis_kv_i g `clip.vision.attention.head_count` 16 )
            : i w + * nl + + * * 3 ne ne * ne ne * * 2 ne nffp + * * 16 ne ne * * 4 ne proj
            : i np * max_tok 4
            : i act * 4 + + + * np 768 * * 3 np ne * np nffp + * * * 4 np nh 128 + * * max_tok 4 ne * max_tok proj
            ^ + + * w 2 act 67108864
        }
        F _e → { ^ 0 }
    }
}

@ vis_open GpuKit kit b warp s path → !Vis String {
    ? warp {} { ^ ( __vis_err `image input needs a CUDA device` ) }
    // (its device current on this thread: another may be, after a model's
    // load or run)
    : b _bt ( gk_bind_thread kit )
    ?? ( gguf_open path ) {
        T g → {
            : s why ( __vis_check g )
            ? > ( string_len ( string_from why ) ) 0 { ^ ( __vis_err why ) } {}
            : i ne ( __vis_kv_i g `clip.vision.embedding_length` 1152 )
            : i nff ( __vis_kv_i g `clip.vision.feed_forward_length` 4304 )
            : i nh ( __vis_kv_i g `clip.vision.attention.head_count` 16 )
            : i ps ( __vis_kv_i g `clip.vision.patch_size` 16 )
            : i mg ( __vis_kv_i g `clip.vision.spatial_merge_size` 2 )
            : i proj ( __vis_kv_i g `clip.vision.projection_dim` 2048 )
            : i nl ( __vis_kv_i g `clip.vision.block_count` 27 )
            ? | | | != mg 2 != ps 16 != % ne nh 0 > / ne nh 128 { ^ ( __vis_err `the projector's shape is not one this tower runs (patch 16, merge 2, heads at most 128 wide)` ) } {}
            ? != % / ne nh 4 0 { ^ ( __vis_err `the projector's head width is not a multiple of 4` ) } {}
            : ~ Vis v @ Vis {
                ( GpuKit_share kit ) warp ne nff ( __vis_pad32 nff ) nh / ne nh ps mg proj 48
                ( gguf_kv_f_or g `clip.vision.attention.layer_norm_epsilon` 0.000001 )
                ( __vis_kv_f3 g `clip.vision.image_mean` 0.5 ) ( __vis_kv_f3 g `clip.vision.image_std` 0.5 )
                8 ( vis_max_tokens )
                ( lk_w_none ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [VisLayer] )
                ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( lk_w_none ) ( gk_buf_none GK_F32 ) ( lk_w_none ) ( gk_buf_none GK_F32 ) 0
            }
            // the patch conv: both temporal kernels summed, f32
            : ( Vec f ) p0 ( __vis_floats g `v.patch_embd.weight` )
            : ( Vec f ) p1 ( __vis_floats g `v.patch_embd.weight.1` )
            : i pn * ne * * 3 ps ps
            ? != ( vec_len [f] p0 ) pn { ^ ( __vis_err `the projector's patch conv is not 3 × 16 × 16 a channel` ) } {}
            : ~ ( Vec f ) ps2 ( vec_with_cap [f] pn )
            : ~ i k 0
            ~ < k pn {
                ( vec_push [f] ps2 + ( vec_at [f] p0 k ) ? == ( vec_len [f] p1 ) pn ( vec_at [f] p1 k ) 0.0 )
                = k + k 1
            }
            : GkBuf pw ( __vis_up_floats v ps2 pn )
            ? ( gk_buf_ok pw ) {} { ^ ( __vis_err `the device would not take the projector's weights` ) }
            = . v patch @ LkW { 0 ( gk_bbuf_of pw 0 * pn 4 ) ( gk_buf_view pw 0 pn ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
            = . v patch_b ( __vis_floats g `v.patch_embd.bias` )
            = . v pos ( __vis_floats g `v.position_embd.weight` )
            ? | != ( vec_len [f] . v patch_b ) ne != ( vec_len [f] . v pos ) * * 48 48 ne { ^ ( __vis_err `the projector's patch bias or 48 × 48 position table is missing` ) } {}
            : i nffp . v nffp
            : ~ i L 0
            ~ < L nl {
                : String pre ( string_from `v.blk.` )
                ( string_push_int pre L )
                : String n_ln1w ( string_concat pre ( string_from `.ln1.weight` ) )
                : String n_ln1b ( string_concat pre ( string_from `.ln1.bias` ) )
                : String n_qkvw ( string_concat pre ( string_from `.attn_qkv.weight` ) )
                : String n_qkvb ( string_concat pre ( string_from `.attn_qkv.bias` ) )
                : String n_ow ( string_concat pre ( string_from `.attn_out.weight` ) )
                : String n_ob ( string_concat pre ( string_from `.attn_out.bias` ) )
                : String n_ln2w ( string_concat pre ( string_from `.ln2.weight` ) )
                : String n_ln2b ( string_concat pre ( string_from `.ln2.bias` ) )
                : String n_upw ( string_concat pre ( string_from `.ffn_up.weight` ) )
                : String n_upb ( string_concat pre ( string_from `.ffn_up.bias` ) )
                : String n_dnw ( string_concat pre ( string_from `.ffn_down.weight` ) )
                : String n_dnb ( string_concat pre ( string_from `.ffn_down.bias` ) )
                : VisLayer ly @ VisLayer {
                    ( __vis_vec v g ( string_data n_ln1w ) ne ) ( __vis_vec v g ( string_data n_ln1b ) ne )
                    ( __vis_mat v g ( string_data n_qkvw ) * 3 ne ne ) ( __vis_vec v g ( string_data n_qkvb ) * 3 ne )
                    ( __vis_mat v g ( string_data n_ow ) ne ne ) ( __vis_vec v g ( string_data n_ob ) ne )
                    ( __vis_vec v g ( string_data n_ln2w ) ne ) ( __vis_vec v g ( string_data n_ln2b ) ne )
                    ( __vis_mat v g ( string_data n_upw ) nffp ne ) ( __vis_vec v g ( string_data n_upb ) nffp )
                    ( __vis_mat v g ( string_data n_dnw ) ne nffp ) ( __vis_vec v g ( string_data n_dnb ) ne )
                }
                ? & & & ( gk_buf_ok . ly ln1_w ) ( gk_buf_ok . ly ln1_b ) ( lk_w_ok . ly qkv ) ( gk_buf_ok . ly qkv_b ) {} {
                    : String m ( string_from `the projector's block ` ) ( string_push_int m L ) ( string_push_str m ` is missing a tensor or would not go to the device` )
                    ^ @ !Vis String { F m }
                }
                ? & & & & & & & ( lk_w_ok . ly o ) ( gk_buf_ok . ly o_b ) ( gk_buf_ok . ly ln2_w ) ( gk_buf_ok . ly ln2_b ) ( lk_w_ok . ly up ) ( gk_buf_ok . ly up_b ) ( lk_w_ok . ly down ) ( gk_buf_ok . ly down_b ) {} {
                    : String m ( string_from `the projector's block ` ) ( string_push_int m L ) ( string_push_str m ` is missing a tensor or would not go to the device` )
                    ^ @ !Vis String { F m }
                }
                ( vec_push [VisLayer] . v layers ly )
                = L + L 1
            }
            = . v post_w ( __vis_vec v g `v.post_ln.weight` ne )
            = . v post_b ( __vis_vec v g `v.post_ln.bias` ne )
            = . v mm0 ( __vis_mat v g `mm.0.weight` * 4 ne * 4 ne )
            = . v mm0_b ( __vis_vec v g `mm.0.bias` * 4 ne )
            = . v mm2 ( __vis_mat v g `mm.2.weight` proj * 4 ne )
            = . v mm2_b ( __vis_vec v g `mm.2.bias` proj )
            ? & & & & & ( gk_buf_ok . v post_w ) ( gk_buf_ok . v post_b ) ( lk_w_ok . v mm0 ) ( gk_buf_ok . v mm0_b ) ( lk_w_ok . v mm2 ) ( gk_buf_ok . v mm2_b ) {} {
                ^ ( __vis_err `the projector's post norm or merger is missing a tensor or would not go to the device` )
            }
            ^ @ !Vis String { T v }
        }
        F e → {
            : String m ( string_from `cannot open the vision projector: ` )
            ( string_push_str m ( string_data e ) )
            ^ @ !Vis String { F m }
        }
    }
}

// The size an image of w × h is resized to (HF's smart_resize for Qwen-VL,
// as llama.cpp's mtmd does it): each side rounded (half to even) to a
// multiple of 32, then scaled down or up by one factor until the pixels
// fit the token budget — and the final grid held to it. [width, height].
@ vis_size Vis v i w i h → ( Vec i ) {
    : i fac * . v ps . v merge
    : f fd # f fac
    : i minp * * . v min_tok fac fac
    : i maxp * * . v max_tok fac fac
    : f hf # f h
    : f wf # f w
    : ~ i hb * # i ( float_round_even / hf fd ) fac
    : ~ i wb * # i ( float_round_even / wf fd ) fac
    ? > * hb wb maxp {
        : f beta ( float_sqrt / * hf wf # f maxp )
        = hb * # i ( float_floor / / hf beta fd ) fac
        = wb * # i ( float_floor / / wf beta fd ) fac
    } {
        ? < * hb wb minp {
            : f beta ( float_sqrt / # f minp * hf wf )
            = hb * # i ( float_ceil / * hf beta fd ) fac
            = wb * # i ( float_ceil / * wf beta fd ) fac
        } {}
    }
    ? < hb fac { = hb fac } {}
    ? < wb fac { = wb fac } {}
    // (the rounding, the clamp and an extreme aspect ratio can leave the
    // grid outside the budget — a tiny one, or 32 × 8192: it gives up a
    // row or a column until it fits, and gains one while it is short and
    // one fits, each time the one that keeps the image's shape best; a
    // grid already in range is left as it is)
    : ~ i gw / wb fac
    : ~ i gh / hb fac
    ~ > * gw gh . v max_tok {
        ? == gw 1 { = gh - gh 1 } {
            ? | == gh 1 <= ( __vis_skew - gw 1 gh w h ) ( __vis_skew gw - gh 1 w h ) { = gw - gw 1 } { = gh - gh 1 }
        }
    }
    : ~ b grow T
    ~ & grow < * gw gh . v min_tok {
        : b ca <= * + gw 1 gh . v max_tok
        : b cb <= * gw + gh 1 . v max_tok
        ? & ca | ! cb <= ( __vis_skew + gw 1 gh w h ) ( __vis_skew gw + gh 1 w h ) { = gw + gw 1 } {
            ? cb { = gh + gh 1 } { = grow F }
        }
    }
    : ~ ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o * gw fac ) ( vec_push [i] o * gh fac )
    ^ o
}

// How far a grid of gw × gh is from an image of w × h's shape: 1 the same,
// more the further (either way).
@ __vis_skew i gw i gh i w i h → f {
    : f r / # f * gw h # f * gh w
    ^ ? > r 1.0 r / 1.0 r
}

// The token grid of an image of w × h: [tokens across, tokens down].
@ vis_grid Vis v i w i h → ( Vec i ) {
    : ( Vec i ) s ( vis_size v w h )
    : i f * . v ps . v merge
    : ~ ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o / ( vec_at [i] s 0 ) f ) ( vec_push [i] o / ( vec_at [i] s 1 ) f )
    ^ o
}

// Q, K and V of every patch out of the QKV rows (n × 3·nh·hd), into three
// head-padded buffers (n × nh × 128, zeros past hd), Q and K turned by the
// tower's 2-D rotary on the way: pair j of a head (dims j and j + hd/2)
// turns with the patch's row for j < hd/4 and its column after, at
// θ = pos · 10000^(−2·(j mod hd/4) / (hd/2)). Patch p is in token order:
// token p/4 of a grid mx wide, sub-patch (p%4)/2 down, p%2 across.
@ __vis_qkv GpuKit kit GkBuf qkv GkBuf q GkBuf k GkBuf vv i n i mx i nh i hd inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `qkv` qkv ) ( gk_call_dev c `q` q ) ( gk_call_dev c `k` k ) ( gk_call_dev c `v` vv )
    ( gk_call_i64 c `n` n ) ( gk_call_i64 c `mx` mx ) ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `hd` hd )
    ^ ( _lk_rec kit c `nl_vis_qkv` `if (gid < n * nh * 128) {
    long long p = gid / (nh * 128);
    long long r = gid % (nh * 128);
    long long h = r / 128;
    long long d = r % 128;
    long long o = p * nh * 128 + h * 128 + d;
    if (d >= hd) {
        ST(q, o, 0.0f);
        ST(k, o, 0.0f);
        ST(v, o, 0.0f);
    } else {
        long long ne = nh * hd;
        long long half = hd / 2;
        long long quarter = hd / 4;
        long long src = p * 3 * ne + h * hd;
        long long j = d < half ? d : d - half;
        long long blk = p / 4;
        long long yy = (blk / mx) * 2 + (p % 4) / 2;
        long long xx = (blk % mx) * 2 + p % 2;
        float pos = j < quarter ? (float)yy : (float)xx;
        long long jj = j < quarter ? j : j - quarter;
        float th = pos * powf(10000.0f, -2.0f * (float)jj / (float)half);
        float cs = cosf(th);
        float sn = sinf(th);
        float q0 = LD(qkv, src + j);
        float q1 = LD(qkv, src + j + half);
        float k0 = LD(qkv, src + ne + j);
        float k1 = LD(qkv, src + ne + j + half);
        ST(q, o, d < half ? q0 * cs - q1 * sn : q0 * sn + q1 * cs);
        ST(k, o, d < half ? k0 * cs - k1 * sn : k0 * sn + k1 * cs);
        ST(v, o, LD(qkv, src + 2 * ne + d));
    }
}` ( gk_grid * * n nh 128 256 ) 256 plan )
}

// GELU in place: the tanh form (the ViT's MLP: gelu_pytorch_tanh) or the
// exact erf form (the merger's nn.GELU).
@ __vis_gelu GpuKit kit GkBuf x i n b exact inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_i64 c `n` n )
    ? exact {
        ^ ( _lk_rec kit c `nl_vis_gelu_erf` `if (gid < n) { float v = LD(x, gid); ST(x, gid, 0.5f * v * (1.0f + erff(v * 0.70710678118654752f))); }` ( gk_grid n 256 ) 256 plan )
    } {}
    ^ ( _lk_rec kit c `nl_vis_gelu` `if (gid < n) {
    float v = LD(x, gid);
    float cc = 0.7978845608028654f * (v + 0.044715f * v * v * v);
    ST(x, gid, 0.5f * v * (1.0f + tanhf(cc)));
}` ( gk_grid n 256 ) 256 plan )
}

// The image as the tower's input: its patches' pixels (n × 3·ps·ps, f32,
// channel-major inside a patch as the conv's kernel is) and, per patch,
// the conv bias plus its position row (n × ne) — both in token order.
// `im` is RGB at the resized size.
@ __vis_inputs Vis v Image im i pw i ph inout ( Vec u ) pin inout ( Vec u ) add → v {
    : i ps . v ps
    : i ne . v ne
    : i mx / pw 2
    : i n * pw ph
    : i side . v side
    : i iw . im width
    : f sy ? > ph 1 / # f - side 1 # f - ph 1 0.0
    : f sx ? > pw 1 / # f - side 1 # f - pw 1 0.0
    : ~ i p 0
    ~ < p n {
        : i blk / p 4
        : i py + * / blk mx 2 / % p 4 2
        : i px + * % blk mx 2 % p 2
        : ~ i c 0
        ~ < c 3 {
            : f mean ( vec_at [f] . v mean c )
            : f std ( vec_at [f] . v std c )
            : ~ i ky 0
            ~ < ky ps {
                : i row * + * py ps ky iw
                : ~ i kx 0
                ~ < kx ps {
                    : i px8 # i ( vec_at [u] . im data + * + row + * px ps kx 3 c )
                    ( bytes_push_f32_le pin # f32 / - / # f px8 255.0 mean std )
                    = kx + kx 1
                }
                = ky + ky 1
            }
            = c + c 1
        }
        // the position row: bilinear between the table's four neighbours
        : f fy * # f py sy
        : f fx * # f px sx
        : i y0 # i ( float_floor fy )
        : i x0 # i ( float_floor fx )
        : i y1 ? < + y0 1 side + y0 1 - side 1
        : i x1 ? < + x0 1 side + x0 1 - side 1
        : f wy - fy # f y0
        : f wx - fx # f x0
        : i r00 * + * y0 side x0 ne
        : i r01 * + * y0 side x1 ne
        : i r10 * + * y1 side x0 ne
        : i r11 * + * y1 side x1 ne
        : ~ i e 0
        ~ < e ne {
            : f top + * - 1.0 wx ( vec_at [f] . v pos + r00 e ) * wx ( vec_at [f] . v pos + r01 e )
            : f bot + * - 1.0 wx ( vec_at [f] . v pos + r10 e ) * wx ( vec_at [f] . v pos + r11 e )
            ( bytes_push_f32_le add # f32 + ( vec_at [f] . v patch_b e ) + * - 1.0 wy top * wy bot )
            = e + e 1
        }
        = p + p 1
    }
}

@ __vis_out_err s msg → !VisOut String { ^ @ !VisOut String { F ( string_from msg ) } }

// The image's token rows: nx × ny tokens of proj floats.
@ vis_encode Vis v Image im0 → !VisOut String {
    : b _bt ( gk_bind_thread . v kit )
    ? & > . im0 width 0 > . im0 height 0 {} { ^ ( __vis_out_err `the image is empty` ) }
    : ( Vec i ) sz ( vis_size v . im0 width . im0 height )
    : i tw ( vec_at [i] sz 0 )
    : i th ( vec_at [i] sz 1 )
    : Image rgb ? == . im0 channels 3 ( image_clone im0 ) ( image_convert im0 3 )
    : Image im ? & == tw . rgb width == th . rgb height rgb ( image_resize_bicubic rgb tw th )
    ? & == . im width tw == . im height th {} { ^ ( __vis_out_err `the image would not resize` ) }
    : GpuKit kit . v kit
    : b warp . v warp
    : i ne . v ne
    : i nh . v nh
    : i hd . v hd
    : i nffp . v nffp
    : i pw / tw . v ps
    : i ph / th . v ps
    : i n * pw ph
    : i nt / n 4
    : i kin * * 3 . v ps . v ps
    : ~ ( Vec u ) pin ( vec_with_cap [u] * * n kin 4 )
    : ~ ( Vec u ) add ( vec_with_cap [u] * * n ne 4 )
    ( __vis_inputs v im pw ph pin add )
    // the activations: x the residual, xn its norm, t a block's output, big
    // the QKV rows and the MLP's hidden ones, four head-padded buffers for
    // attention, m1 the merger's hidden rows
    : i wide ? > nffp * 3 ne nffp * 3 ne
    : GkBuf din ( gk_dbuf_new kit * n kin GK_F32 )
    : GkBuf x ( gk_dbuf_new kit * n ne GK_F32 )
    : GkBuf xn ( gk_dbuf_new kit * n ne GK_F32 )
    : GkBuf t ( gk_dbuf_new kit * n ne GK_F32 )
    : GkBuf big ( gk_dbuf_new kit * n wide GK_F32 )
    : i padn * * n nh 128
    : GkBuf qp ( gk_dbuf_new kit padn GK_F32 )
    : GkBuf kp ( gk_dbuf_new kit padn GK_F32 )
    : GkBuf vp ( gk_dbuf_new kit padn GK_F32 )
    : GkBuf op ( gk_dbuf_new kit padn GK_F32 )
    : GkBuf m1 ( gk_dbuf_new kit * * nt 4 ne GK_F32 )
    : GkBuf out ( gk_dbuf_new kit * nt . v proj GK_F32 )
    ? & & & & & ( gk_buf_ok din ) ( gk_buf_ok x ) ( gk_buf_ok xn ) ( gk_buf_ok t ) ( gk_buf_ok big ) ( gk_buf_ok m1 ) {} { ^ ( __vis_out_err `the device has no room for the image's activations` ) }
    ? & & & & ( gk_buf_ok qp ) ( gk_buf_ok kp ) ( gk_buf_ok vp ) ( gk_buf_ok op ) ( gk_buf_ok out ) {} { ^ ( __vis_out_err `the device has no room for the image's activations` ) }
    ? & ( gk_dbuf_upload_bytes kit din ( slice_from_vec [u] pin ) ) ( gk_dbuf_upload_bytes kit t ( slice_from_vec [u] add ) ) {} { ^ ( __vis_out_err `the device would not take the image` ) }
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok ( lk_matvec kit warp . v patch 0 din 0 x 0 ne kin n p )
    = ok & ok ( lk_addv kit x t * n ne p )
    = ok & ok ( lk_run p )
    : f scale / 1.0 ( float_sqrt # f hd )
    : f eps . v eps
    : ~ i L 0
    ~ & ok < L ( vec_len [VisLayer] . v layers ) {
        : VisLayer ly ( vec_at [VisLayer] . v layers L )
        : ~ ( Vec GkLaunch ) pa ( vec_new [GkLaunch] )
        = ok & ok ( lk_layernorm kit x . ly ln1_w . ly ln1_b xn ne eps n pa )
        = ok & ok ( lk_matvec kit warp . ly qkv 0 xn 0 big 0 * 3 ne ne n pa )
        = ok & ok ( lk_addrow kit big . ly qkv_b * 3 ne n pa )
        = ok & ok ( __vis_qkv kit big qp kp vp n / pw 2 nh hd pa )
        = ok & ok ( lk_run pa )
        = ok & ok ( gkd_attention_batch kit op qp kp vp ( gk_buf_none GK_F32 ) 1 nh n n 128 scale )
        : ~ ( Vec GkLaunch ) pb ( vec_new [GkLaunch] )
        = ok & ok ( lk_copy2d kit xn 0 hd op 0 128 hd * n nh pb )
        = ok & ok ( lk_matvec kit warp . ly o 0 xn 0 t 0 ne ne n pb )
        = ok & ok ( lk_addrow kit t . ly o_b ne n pb )
        = ok & ok ( lk_addv kit x t * n ne pb )
        = ok & ok ( lk_layernorm kit x . ly ln2_w . ly ln2_b xn ne eps n pb )
        = ok & ok ( lk_matvec kit warp . ly up 0 xn 0 big 0 nffp ne n pb )
        = ok & ok ( lk_addrow kit big . ly up_b nffp n pb )
        = ok & ok ( __vis_gelu kit big * n nffp F pb )
        = ok & ok ( lk_matvec kit warp . ly down 0 big 0 t 0 ne nffp n pb )
        = ok & ok ( lk_addrow kit t . ly down_b ne n pb )
        = ok & ok ( lk_addv kit x t * n ne pb )
        = ok & ok ( lk_run pb )
        = L + L 1
    }
    : ~ ( Vec GkLaunch ) pm ( vec_new [GkLaunch] )
    = ok & ok ( lk_layernorm kit x . v post_w . v post_b xn ne eps n pm )
    = ok & ok ( lk_matvec kit warp . v mm0 0 xn 0 m1 0 * 4 ne * 4 ne nt pm )
    = ok & ok ( lk_addrow kit m1 . v mm0_b * 4 ne nt pm )
    = ok & ok ( __vis_gelu kit m1 * * nt 4 ne T pm )
    = ok & ok ( lk_matvec kit warp . v mm2 0 m1 0 out 0 . v proj * 4 ne nt pm )
    = ok & ok ( lk_addrow kit out . v mm2_b . v proj nt pm )
    = ok & ok ( lk_run pm )
    ? ok {} { ^ ( __vis_out_err `the device failed encoding the image` ) }
    : ~ ( Vec u ) rows ( vec_zeroed [u] * * nt . v proj 4 )
    ? ( gk_dbuf_download_bytes kit out ( slice_from_vec [u] rows ) ) {} { ^ ( __vis_out_err `the device failed encoding the image` ) }
    ^ @ !VisOut String { T @ VisOut { rows / pw 2 / ph 2 } }
}
