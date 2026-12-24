// packages/nurllama/src/vision.nu — image input: a model's vision tower.
//
// A vision-language GGUF ships its vision tower apart, as an "mmproj" GGUF
// (general.architecture `clip`): a ViT that turns an image into rows of the
// language model's own embedding width, one row an image token. The
// language model then reads those rows where its prompt holds the image's
// placeholder tokens, instead of the placeholder's own embedding (model.nu:
// llm_set_media).
//
// Two towers run here, by clip.projector_type.
//
// `qwen3vl_merger` — Qwen3-VL's, which Qwen3.5, Qwen3.8 and Qwen4 share:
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
// `pixtral` — NemoChonk's (Pix, below): no biases, no position table, RMSNorm
// and a gated SiLU MLP, 30 blocks, 14 × 14 patches, a merger that reads four
// patches channel by channel.
//
// A tower runs in f32 with the weights as BF16 (an F16 or quantised tower is
// widened on the host). Attention takes gpukit's flash kernel, whose tile
// wants a 64- or 128-wide head: Qwen's 72-wide heads are zero-padded to 128,
// which changes no score (a zero adds nothing to a dot product) and no output
// column the tower keeps. The MLP's 4304 hidden columns are padded to 4320 for
// the BF16 GEMM's 32-column steps the same way (zero weights, zero bias).
//
// Qwen's tower (0.8 GB) stays on its device. Pixtral's (3.3 GB) does not: its
// matrices go up a block at a time while an image is read, out of the mapped
// file, and the memory it works in is the caller's to give (vis_scratch) — a
// model that streams its experts lends it from their cache (model.nu:
// llm_lend), so that between images the tower takes nothing from it.
//
//   vis_open      GpuKit kit b warp s path → !Vis String
//   vis_scratch   Vis v i w i h → ( Vec i )         the buffers it works in, in floats
//   vis_encode    Vis v Image im ( Vec GkBuf ) lent → !VisOut String
//   vis_need      s path → VisNeed                  device bytes to set aside

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/sysinfo.nu`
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

: VisQ {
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

// A tower: one of the two.
: Vis {
    i proj  // the language model's width: a token's row
    i max_tok  // the most tokens an image becomes
    i dev_bytes  // what it holds on its device between images
    ? VisQ qwen
    ? Pix pix
}

// What a tower takes of a device: `bytes` — for good, or (`lent`) only while
// it reads an image, from the model's expert cache where there is one.
: VisNeed { i bytes b lent }

// An encoded image: its tokens' rows (f32, proj wide, row-major over the
// token grid nx × ny).
: VisOut {
    ( Vec u ) rows
    i nx
    i ny
}

// The tokens an image may become, at most: NURLLAMA_IMAGE_TOKENS, else `def`
// — from 8 to 16384 (Qwen3-VL's own ceiling).
@ __vis_max_tokens i def → i {
    : ~ i n def
    ?? ( env_get `NURLLAMA_IMAGE_TOKENS` ) {
        T v → { ?? ( string_to_int v ) { T x → { = n x } F _ → {} } }
        F → {}
    }
    ? < n 8 { = n 8 } {}
    ? > n 16384 { = n 16384 } {}
    ^ n
}

// Qwen's default: a 1024 × 1024 image's.
: i VISQ_TOKENS 1024

@ __vis_fail [A] s msg → !A String { ^ @ !A String { F ( string_from msg ) } }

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
@ __vis_up_floats inout VisQ v ( Vec f ) xs i n → GkBuf {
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
@ __vis_vec inout VisQ v Gguf g s name i n → GkBuf {
    : ( Vec f ) xs ( __vis_floats g name )
    ? == ( vec_len [f] xs ) 0 { ^ ( gk_buf_none GK_F32 ) } {}
    ^ ( __vis_up_floats v xs n )
}

// Tensor `ti`'s rows × cols values as BF16 bytes, whatever its type,
// `padc` zero bytes behind every row; empty when it does not read.
@ __vis_widened Gguf g i ti i rows i cols i padc → ( Vec u ) {
    : ~ ( Vec u ) out ( vec_new [u] )
    ?? ( gguf_dequant g ti ) {
        T raw → {
            ? < ( vec_len [u] raw ) * * rows cols 4 { ^ out } {}
            = out ( vec_with_cap [u] + * rows + * 2 cols padc 4 )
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
        F _e → {}
    }
    ^ out
}

// The BF16 matrix whose nb bytes lie at the front of `b`.
@ __vis_bf16 GkBuf b i nb → LkW {
    ^ @ LkW { 30 ( gk_bbuf_of b 0 nb ) ( gk_buf_none GK_F32 ) ( gk_hbuf_of b 0 / nb 2 T ) ( gk_buf_none GK_F32 ) }
}

// The f32 matrix that is `b`.
@ __vis_f32w GkBuf b → LkW {
    : i n ( gk_buf_len b )
    ^ @ LkW { 0 ( gk_bbuf_of b 0 * n 4 ) ( gk_buf_view b 0 n ) ( gk_hbuf_none ) ( gk_buf_none GK_F32 ) }
}

// A matrix of rows × cols (ne1 × ne0) onto the device as BF16, each row
// widened with zero columns to `pcols` and zero rows added to `prows`. A
// BF16 tensor goes up as it is stored; any other type through f32.
@ __vis_mat inout VisQ v Gguf g s name i prows i pcols → LkW {
    : i ti ( gguf_find_tensor g name )
    ? < ti 0 { ^ ( lk_w_none ) } {}
    : ~ i cols 0
    : ~ i rows 0
    : ~ i gt -1
    ?? ( gguf_tensor_at g ti ) {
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
        ?? ( gguf_tensor_at g ti ) {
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
        = out ( __vis_widened g ti rows cols padc )
        ? == ( vec_len [u] out ) 0 { ^ ( lk_w_none ) } {}
        : b _r ( vec_resize_zeroed [u] out nb )
    }
    : b _z ( vec_resize_zeroed [u] out + nb % - 4 % nb 4 4 )
    : GkBuf b ( gk_dbuf_new . v kit / ( vec_len [u] out ) 4 GK_F32 )
    ? ( gk_buf_ok b ) {} { ^ ( lk_w_none ) }
    ? ( gk_dbuf_upload_bytes . v kit b ( slice_from_vec [u] out ) ) {} { ^ ( lk_w_none ) }
    = . v dev_bytes + . v dev_bytes ( vec_len [u] out )
    ^ ( __vis_bf16 b nb )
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

// Is this the projector of a Pixtral tower?
@ __vis_is_pix Gguf g → b { ^ != 0 ( nurl_str_eq ( gguf_kv_str_or g `clip.projector_type` `` ) `pixtral` ) }

// Why this file does not run projector `g` ("" it does).
@ __vis_check Gguf g → s {
    ? ( nurl_str_eq ( gguf_kv_str_or g `general.architecture` `` ) `clip` ) {} { ^ `not a vision projector (general.architecture is not clip)` }
    ? < ( gguf_find_tensor g `v.patch_embd.weight` ) 0 { ^ `the projector has no v.patch_embd.weight` } {}
    ? ( __vis_is_pix g ) { ^ ( __pix_check g ) } {}
    ? ( nurl_str_eq ( gguf_kv_str_or g `clip.projector_type` `` ) `qwen3vl_merger` ) {} { ^ `the projector is neither a qwen3vl_merger (Qwen3-VL, Qwen3.5, Qwen3.8, Qwen4) nor a pixtral (NemoChonk) — the two nurllama runs` }
    ? >= ( gguf_find_tensor g `v.deepstack.0.fc1.weight` ) 0 { ^ `a projector with deepstack layers (Qwen3-VL's own) is not supported` } {}
    ^ ``
}

// What the tower at `path` takes of a device: 0 bytes when the file is not
// one.
@ vis_need s path → VisNeed {
    ?? ( gguf_open path ) {
        T g → {
            ? == ( nurl_str_len ( __vis_check g ) ) 0 {} { ^ @ VisNeed { 0 F } }
            ? ( __vis_is_pix g ) { ^ @ VisNeed { ( __pix_bytes g ) T } } {}
            ^ @ VisNeed { ( __visq_bytes g ) F }
        }
        F _e → { ^ @ VisNeed { 0 F } }
    }
}

// Qwen's: its weights as they go up, the activations of the largest image
// and a margin for gpukit's attention.
@ __visq_bytes Gguf g → i {
    : i ne ( __vis_kv_i g `clip.vision.embedding_length` 1152 )
    : i nffp ( __vis_pad32 ( __vis_kv_i g `clip.vision.feed_forward_length` 4304 ) )
    : i nl ( __vis_kv_i g `clip.vision.block_count` 27 )
    : i proj ( __vis_kv_i g `clip.vision.projection_dim` 2048 )
    : i nh ( __vis_kv_i g `clip.vision.attention.head_count` 16 )
    : i w + * nl + + * * 3 ne ne * ne ne * * 2 ne nffp + * * 16 ne ne * * 4 ne proj
    : i mt ( __vis_max_tokens VISQ_TOKENS )
    : i np * mt 4
    : i act * 4 + + + * np 768 * * 3 np ne * np nffp + * * * 4 np nh 128 + * * mt 4 ne * mt proj
    ^ + + * w 2 act 67108864
}

// The tower at `path`, on `kit` (`warp`: it runs the CUDA kernel shapes).
@ vis_open GpuKit kit b warp s path → !Vis String {
    ? warp {} { ^ ( __vis_fail [Vis] `image input needs a CUDA device` ) }
    // (its device current on this thread: another may be, after a model's
    // load or run)
    : b _bt ( gk_bind_thread kit )
    ?? ( gguf_open path ) {
        T g → {
            : s why ( __vis_check g )
            ? > ( nurl_str_len why ) 0 { ^ ( __vis_fail [Vis] why ) } {}
            ? ( __vis_is_pix g ) {
                ?? ( __pix_open kit warp path g ) {
                    T p → { ^ @ !Vis String { T @ Vis { . p proj . p max_tok . p dev_bytes @ ?VisQ { F } @ ?Pix { T p } } } }
                    F e → { ^ @ !Vis String { F e } }
                }
            } {}
            ?? ( __visq_open kit warp g ) {
                T q → { ^ @ !Vis String { T @ Vis { . q proj . q max_tok . q dev_bytes @ ?VisQ { T q } @ ?Pix { F } } } }
                F e → { ^ @ !Vis String { F e } }
            }
        }
        F e → {
            : String m ( string_from `cannot open the vision projector: ` )
            ( string_push_str m ( string_data e ) )
            ^ @ !Vis String { F m }
        }
    }
}

// The buffers an image of w × h is read in, in floats — what vis_encode
// takes as `lent`; none for a tower that has its own.
@ vis_scratch Vis v i w i h → ( Vec i ) {
    ?? . v pix {
        T p → {
            : ( Vec i ) g ( __pix_grid p w h . p max_tok )
            ^ ( __pix_scratch p ( vec_at [i] g 0 ) ( vec_at [i] g 1 ) )
        }
        F → { ^ ( vec_new [i] ) }
    }
}

// The image's token rows: nx × ny tokens of proj floats. `lent`: the buffers
// vis_scratch asked for (none: the tower makes them for this image).
@ vis_encode Vis v Image im ( Vec GkBuf ) lent → !VisOut String {
    ? & > . im width 0 > . im height 0 {} { ^ ( __vis_fail [VisOut] `the image is empty` ) }
    ?? . v pix { T p → { ^ ( __pix_encode p im lent ) } F → {} }
    ?? . v qwen { T q → { ^ ( __visq_encode q im ) } F → {} }
    ^ ( __vis_fail [VisOut] `no vision tower is loaded` )
}

@ __visq_open GpuKit kit b warp Gguf g → !VisQ String {
    : i ne ( __vis_kv_i g `clip.vision.embedding_length` 1152 )
    : i nff ( __vis_kv_i g `clip.vision.feed_forward_length` 4304 )
    : i nh ( __vis_kv_i g `clip.vision.attention.head_count` 16 )
    : i ps ( __vis_kv_i g `clip.vision.patch_size` 16 )
    : i mg ( __vis_kv_i g `clip.vision.spatial_merge_size` 2 )
    : i proj ( __vis_kv_i g `clip.vision.projection_dim` 2048 )
    : i nl ( __vis_kv_i g `clip.vision.block_count` 27 )
    ? | | | != mg 2 != ps 16 != % ne nh 0 > / ne nh 128 { ^ ( __vis_fail [VisQ] `the projector's shape is not one this tower runs (patch 16, merge 2, heads at most 128 wide)` ) } {}
    ? != % / ne nh 4 0 { ^ ( __vis_fail [VisQ] `the projector's head width is not a multiple of 4` ) } {}
    : ~ VisQ v @ VisQ {
        ( GpuKit_share kit ) warp ne nff ( __vis_pad32 nff ) nh / ne nh ps mg proj 48
        ( gguf_kv_f_or g `clip.vision.attention.layer_norm_epsilon` 0.000001 )
        ( __vis_kv_f3 g `clip.vision.image_mean` 0.5 ) ( __vis_kv_f3 g `clip.vision.image_std` 0.5 )
        8 ( __vis_max_tokens VISQ_TOKENS )
        ( lk_w_none ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [VisLayer] )
        ( gk_buf_none GK_F32 ) ( gk_buf_none GK_F32 ) ( lk_w_none ) ( gk_buf_none GK_F32 ) ( lk_w_none ) ( gk_buf_none GK_F32 ) 0
    }
    // the patch conv: both temporal kernels summed, f32
    : ( Vec f ) p0 ( __vis_floats g `v.patch_embd.weight` )
    : ( Vec f ) p1 ( __vis_floats g `v.patch_embd.weight.1` )
    : i pn * ne * * 3 ps ps
    ? != ( vec_len [f] p0 ) pn { ^ ( __vis_fail [VisQ] `the projector's patch conv is not 3 × 16 × 16 a channel` ) } {}
    : ~ ( Vec f ) ps2 ( vec_with_cap [f] pn )
    : ~ i k 0
    ~ < k pn {
        ( vec_push [f] ps2 + ( vec_at [f] p0 k ) ? == ( vec_len [f] p1 ) pn ( vec_at [f] p1 k ) 0.0 )
        = k + k 1
    }
    : GkBuf pw ( __vis_up_floats v ps2 pn )
    ? ( gk_buf_ok pw ) {} { ^ ( __vis_fail [VisQ] `the device would not take the projector's weights` ) }
    = . v patch ( __vis_f32w pw )
    = . v patch_b ( __vis_floats g `v.patch_embd.bias` )
    = . v pos ( __vis_floats g `v.position_embd.weight` )
    ? | != ( vec_len [f] . v patch_b ) ne != ( vec_len [f] . v pos ) * * 48 48 ne { ^ ( __vis_fail [VisQ] `the projector's patch bias or 48 × 48 position table is missing` ) } {}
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
            ^ @ !VisQ String { F m }
        }
        ? & & & & & & & ( lk_w_ok . ly o ) ( gk_buf_ok . ly o_b ) ( gk_buf_ok . ly ln2_w ) ( gk_buf_ok . ly ln2_b ) ( lk_w_ok . ly up ) ( gk_buf_ok . ly up_b ) ( lk_w_ok . ly down ) ( gk_buf_ok . ly down_b ) {} {
            : String m ( string_from `the projector's block ` ) ( string_push_int m L ) ( string_push_str m ` is missing a tensor or would not go to the device` )
            ^ @ !VisQ String { F m }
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
        ^ ( __vis_fail [VisQ] `the projector's post norm or merger is missing a tensor or would not go to the device` )
    }
    ^ @ !VisQ String { T v }
}

// The size an image of w × h is resized to (HF's smart_resize for Qwen-VL,
// as llama.cpp's mtmd does it): each side rounded (half to even) to a
// multiple of 32, then scaled down or up by one factor until the pixels
// fit the token budget — and the final grid held to it. [width, height].
@ __visq_size VisQ v i w i h → ( Vec i ) {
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
@ __vis_inputs VisQ v Image im i pw i ph inout ( Vec u ) pin inout ( Vec u ) add → v {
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

@ __visq_encode VisQ v Image im0 → !VisOut String {
    : b _bt ( gk_bind_thread . v kit )
    : ( Vec i ) sz ( __visq_size v . im0 width . im0 height )
    : i tw ( vec_at [i] sz 0 )
    : i th ( vec_at [i] sz 1 )
    : Image rgb ? == . im0 channels 3 ( image_clone im0 ) ( image_convert im0 3 )
    : Image im ? & == tw . rgb width == th . rgb height rgb ( image_resize_bicubic rgb tw th )
    ? & == . im width tw == . im height th {} { ^ ( __vis_fail [VisOut] `the image would not resize` ) }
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
    ? & & & & & ( gk_buf_ok din ) ( gk_buf_ok x ) ( gk_buf_ok xn ) ( gk_buf_ok t ) ( gk_buf_ok big ) ( gk_buf_ok m1 ) {} { ^ ( __vis_fail [VisOut] `the device has no room for the image's activations` ) }
    ? & & & & ( gk_buf_ok qp ) ( gk_buf_ok kp ) ( gk_buf_ok vp ) ( gk_buf_ok op ) ( gk_buf_ok out ) {} { ^ ( __vis_fail [VisOut] `the device has no room for the image's activations` ) }
    ? & ( gk_dbuf_upload_bytes kit din ( slice_from_vec [u] pin ) ) ( gk_dbuf_upload_bytes kit t ( slice_from_vec [u] add ) ) {} { ^ ( __vis_fail [VisOut] `the device would not take the image` ) }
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
    ? ok {} { ^ ( __vis_fail [VisOut] `the device failed encoding the image` ) }
    : ~ ( Vec u ) rows ( vec_zeroed [u] * * nt . v proj 4 )
    ? ( gk_dbuf_download_bytes kit out ( slice_from_vec [u] rows ) ) {} { ^ ( __vis_fail [VisOut] `the device failed encoding the image` ) }
    ^ @ !VisOut String { T @ VisOut { rows / pw 2 / ph 2 } }
}

// ── a Pixtral tower ─────────────────────────────────────────────────────
//
//   preprocess   RGB over white, its longer side at most 1540 pixels, each
//                side then stretched to the next multiple of 28 with OpenCV's
//                bicubic (INTER_CUBIC: four taps, no antialiasing) on floats,
//                scaled by the projector's mean and deviation
//   patches      14 × 14 pixels, in the order Qwen's are: a token's four are
//                consecutive rows
//   embed        a 14 × 14 conv, RMSNorm
//   30 blocks    RMSNorm → Q, K, V → 2-D rotary (a head's first 64 dims turn
//                with the patch's row, the other 64 with its column, a pair
//                two neighbours) → attention over every patch → out-projection
//                → residual; RMSNorm → gated SiLU MLP → residual
//   merger       RMSNorm, four patches as one row — channel by channel, each
//                one's four values together — Linear → Linear → GELU → Linear
//
// The norms and the conv (6 MB) stay on the device; the blocks' matrices and
// the merger's come from the file for every image, through two pieces of
// page-locked memory into two slots of the device: one block's are read while
// those of the block before go up, and those while the one before that runs.

// A block: its norms, and where its matrices are in the file — Q, K, V, out,
// gate, up, down.
: PixLayer { GkBuf ln1 GkBuf ln2 ( Vec i ) mats }

: Pix {
    GpuKit kit
    b warp
    Gguf g
    ? PFile file  // to read the matrices from (none: one has to be made BF16, out of `g`)
    ? PFile direct  // … past the page cache
    i ne  // the tower's width (2048)
    i nff  // its MLP's (6144)
    i nh  // heads (16), 128 wide
    i ps  // patch side (14)
    i proj  // the language model's width
    i side  // an image's longer side, at most, in pixels (1540)
    i max_tok
    f eps
    f base  // the rotary's
    ( Vec f ) mean
    ( Vec f ) std
    LkW patch
    GkBuf pre
    GkBuf norm
    ( Vec PixLayer ) layers
    ( Vec i ) mm  // the merger's matrix and the two behind it
    i slot  // floats the largest set of matrices uploaded at once takes
    i dev_bytes
}

: i PIX_HD 128

@ __pix_check Gguf g → s {
    ? ( nurl_str_eq ( gguf_kv_str_or g `clip.vision.image_resize_algo` `` ) `bicubic_opencv` ) {} { ^ `a pixtral projector whose images are not resized as NemoChonk's (clip.vision.image_resize_algo bicubic_opencv) is not supported` }
    ? | < ( gguf_find_tensor g `mm.patch_merger.weight` ) 0 < ( gguf_find_tensor g `mm.input_norm.weight` ) 0 { ^ `a pixtral projector without a patch merger is not supported` } {}
    ^ ``
}

@ __pix_side Gguf g → i { ^ ( __vis_kv_i g `clip.vision.preproc_image_size` ( __vis_kv_i g `clip.vision.image_size` 1540 ) ) }

// The most tokens an image becomes: the projector's own ceiling, or fewer
// (NURLLAMA_IMAGE_TOKENS).
@ __pix_max_tokens i side i ps → i {
    : i a / + side - * 2 ps 1 * 2 ps
    : i n ( __vis_max_tokens * a a )
    ^ ? < n * a a n * a a
}

// Whole 256-byte lines.
@ __pix_line i nf → i { ^ * / + nf 63 64 64 }

// The floats the matrices `tis` take on the device, one behind another:
// BF16, and as they are where the file has f32 and `keep`.
@ __pix_floats Gguf g ( Vec i ) tis b keep → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [i] tis ) {
        ?? ( gguf_tensor_at g ( vec_at [i] tis k ) ) {
            T t → { = n + n ( __pix_line ? & keep == . t gtype 0 * . t d0 . t d1 / + * . t d0 . t d1 1 2 ) }
            F → {}
        }
        = k + k 1
    }
    ^ n
}

@ __pix_mats Gguf g i L → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    : ~ i k 0
    ~ < k 7 {
        : String nm ( string_from `v.blk.` )
        ( string_push_int nm L )
        ( string_push_str nm ? == k 0 `.attn_q.weight` ? == k 1 `.attn_k.weight` ? == k 2 `.attn_v.weight` ? == k 3 `.attn_out.weight` ? == k 4 `.ffn_gate.weight` ? == k 5 `.ffn_up.weight` `.ffn_down.weight` )
        ( vec_push [i] o ( gguf_find_tensor g ( string_data nm ) ) )
        = k + k 1
    }
    ^ o
}

@ __pix_mm Gguf g → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o ( gguf_find_tensor g `mm.patch_merger.weight` ) )
    ( vec_push [i] o ( gguf_find_tensor g `mm.1.weight` ) )
    ( vec_push [i] o ( gguf_find_tensor g `mm.2.weight` ) )
    ^ o
}

// Is tensor `ti` a matrix of rows × cols?
@ __pix_is Gguf g i ti i rows i cols → b {
    ? < ti 0 { ^ F } {}
    ^ ?? ( gguf_tensor_at g ti ) { T t → & == . t d0 cols == . t d1 rows F → F }
}

// The floats of a slot: a block's matrices, or the merger's.
@ __pix_slot Gguf g → i {
    : i a ( __pix_floats g ( __pix_mats g 0 ) F )
    : i b ( __pix_floats g ( __pix_mm g ) T )
    ^ ? > a b a b
}

// The buffers for `np` patches of `kin` values, in floats (the largest
// first): QKV or the MLP's gate; its other half, what attention gives, or the
// patches themselves; two slots of matrices; the residual, its norm, a block's
// output.
@ __pix_need i np i kin i ne i nff i slot → ( Vec i ) {
    : i two ? > nff ne nff ne
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o * np ? > nff * 3 ne nff * 3 ne )
    ( vec_push [i] o * np ? > two kin two kin )
    ( vec_push [i] o slot )
    ( vec_push [i] o slot )
    ( vec_push [i] o * np ne )
    ( vec_push [i] o * np ne )
    ( vec_push [i] o * np ne )
    ^ o
}

@ __pix_scratch Pix p i nx i ny → ( Vec i ) { ^ ( __pix_need * 4 * nx ny * 3 * . p ps . p ps . p ne . p nff . p slot ) }

// The device bytes the largest image is read in.
@ __pix_bytes Gguf g → i {
    : i ps ( __vis_kv_i g `clip.vision.patch_size` 14 )
    : i mt ( __pix_max_tokens ( __pix_side g ) ps )
    : ( Vec i ) need ( __pix_need * 4 mt * 3 * ps ps ( __vis_kv_i g `clip.vision.embedding_length` 2048 ) ( __vis_kv_i g `clip.vision.feed_forward_length` 6144 ) ( __pix_slot g ) )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [i] need ) { = n + n ( vec_at [i] need k ) = k + k 1 }
    ^ + * 4 n 67108864
}

// A vector tensor of `n` floats onto the device (none: it is not there, or
// of another length).
@ __pix_vec GpuKit kit Gguf g s name i n → GkBuf {
    : ( Vec f ) xs ( __vis_floats g name )
    ? == ( vec_len [f] xs ) n {} { ^ ( gk_buf_none GK_F32 ) }
    : GkBuf b ( gk_dbuf_new kit n GK_F32 )
    ? & ( gk_buf_ok b ) ( gk_dbuf_upload kit b xs ) { ^ b } {}
    ^ ( gk_buf_none GK_F32 )
}

// Is a tensor in the file as the device wants it (BF16; f32, with `keep`)?
@ __pix_plain GgufTensor t b keep → b { ^ | == . t gtype 30 & keep == . t gtype 0 }

@ __pix_all_plain Gguf g ( Vec i ) tis b keep → b {
    : ~ b r T
    : ~ i k 0
    ~ < k ( vec_len [i] tis ) {
        // (and in the file the projector was opened by, not another part of it)
        = r & r ?? ( gguf_tensor_at g ( vec_at [i] tis k ) ) { T t → & == . t part 0 ( __pix_plain t keep ) F → F }
        = k + k 1
    }
    ^ r
}

@ __pix_open GpuKit kit b warp s path Gguf g → !Pix String {
    : i ne ( __vis_kv_i g `clip.vision.embedding_length` 2048 )
    : i nff ( __vis_kv_i g `clip.vision.feed_forward_length` 6144 )
    : i nh ( __vis_kv_i g `clip.vision.attention.head_count` 16 )
    : i ps ( __vis_kv_i g `clip.vision.patch_size` 14 )
    : i proj ( __vis_kv_i g `clip.vision.projection_dim` 3072 )
    : i nl ( __vis_kv_i g `clip.vision.block_count` 30 )
    : i side ( __pix_side g )
    ? | | | != 2 ( __vis_kv_i g `clip.vision.spatial_merge_size` 1 ) != ne * nh PIX_HD != 0 % nff 32 > proj * 4 ne {
        ^ ( __vis_fail [Pix] `the projector's shape is not one this tower runs (merge 2, heads 128 wide, an MLP in whole 32s)` )
    } {}
    ? | | < ps 1 < side * 2 ps > side 16384 { ^ ( __vis_fail [Pix] `the projector's patch or image size is out of range` ) } {}
    : GkBuf pw ( __pix_vec kit g `v.patch_embd.weight` * ne * 3 * ps ps )
    : ~ Pix p @ Pix {
        ( GpuKit_share kit ) warp g @ ?PFile { F } @ ?PFile { F }
        ne nff nh ps proj side ( __pix_max_tokens side ps )
        ( gguf_kv_f_or g `clip.vision.attention.layer_norm_epsilon` 0.00001 ) ( gguf_kv_f_or g `clip.rope.freq_base` 10000.0 )
        ( __vis_kv_f3 g `clip.vision.image_mean` 0.5 ) ( __vis_kv_f3 g `clip.vision.image_std` 0.5 )
        ( __vis_f32w pw ) ( __pix_vec kit g `v.pre_ln.weight` ne ) ( __pix_vec kit g `mm.input_norm.weight` ne )
        ( vec_new [PixLayer] ) ( __pix_mm g ) ( __pix_slot g ) * 4 + * ne * 3 * ps ps * 2 ne
    }
    ? & & ( gk_buf_ok pw ) ( gk_buf_ok . p pre ) ( gk_buf_ok . p norm ) {} { ^ ( __vis_fail [Pix] `the projector's patch conv or a norm is missing or would not go to the device` ) }
    ? & & ( __pix_is g ( vec_at [i] . p mm 0 ) ne * 4 ne ) ( __pix_is g ( vec_at [i] . p mm 1 ) proj ne ) ( __pix_is g ( vec_at [i] . p mm 2 ) proj proj ) {} {
        ^ ( __vis_fail [Pix] `the projector's merger is missing a matrix or has one of another shape` )
    }
    : ~ b plain ( __pix_all_plain g . p mm T )
    : ~ i L 0
    ~ < L nl {
        : String pre ( string_from `v.blk.` )
        ( string_push_int pre L )
        : PixLayer ly @ PixLayer {
            ( __pix_vec kit g ( string_data ( string_concat pre ( string_from `.ln1.weight` ) ) ) ne )
            ( __pix_vec kit g ( string_data ( string_concat pre ( string_from `.ln2.weight` ) ) ) ne )
            ( __pix_mats g L )
        }
        : ~ b ok & ( gk_buf_ok . ly ln1 ) ( gk_buf_ok . ly ln2 )
        : ~ i k 0
        ~ < k 7 {
            = ok & ok ( __pix_is g ( vec_at [i] . ly mats k ) ? | == k 4 == k 5 nff ne ? == k 6 nff ne )
            = k + k 1
        }
        ? ok {} {
            : String m ( string_from `the projector's block ` ) ( string_push_int m L ) ( string_push_str m ` is missing a tensor, or has one of another shape` )
            ^ @ !Pix String { F m }
        }
        = plain & plain ( __pix_all_plain g . ly mats F )
        = . p dev_bytes + . p dev_bytes * 8 ne
        ( vec_push [PixLayer] . p layers ly )
        = L + L 1
    }
    ? plain {
        ?? ( pfile_open path PFILE_READ ) { T f → { = . p file @ ?PFile { T f } } F _ → {} }
        ?? ( gguf_tensor_at g ( vec_at [i] . p mm 0 ) ) { T t → { = . p direct ( gguf_tensor_direct g t ) } F → {} }
    } {}
    ^ @ !Pix String { T p }
}

// The token grid of an image of w × h, [across, down]: its size, the longer
// side brought down to `side` (both rounded, half to even), in whole tokens,
// the last one begun. Where that is more than `most` tokens, the image is
// brought down further, its shape kept.
@ __pix_grid Pix p i w i h i most → ( Vec i ) {
    : i fac * 2 . p ps
    : i big ? > w h w h
    : ~ f r / # f big # f . p side
    ? < r 1.0 { = r 1.0 } {}
    : ~ i nx 0
    : ~ i ny 0
    : ~ b more T
    ~ more {
        : i rw # i ( float_round_even / # f w r )
        : i rh # i ( float_round_even / # f h r )
        = nx + / - ? < rw 1 1 rw 1 fac 1
        = ny + / - ? < rh 1 1 rh 1 fac 1
        ? <= * nx ny most { = more F } {
            : f q ( float_sqrt / # f * nx ny # f most )
            = r * r ? > q 1.005 q 1.005
        }
    }
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o nx ) ( vec_push [i] o ny )
    ^ o
}

// An image over white as RGB (Pillow's paste: the same rounding).
@ __pix_rgb Image im → Image {
    ? == . im channels 3 { ^ ( image_clone im ) } {}
    ? == . im channels 1 { ^ ( image_convert im 3 ) } {}
    : Image a ? == . im channels 4 ( image_clone im ) ( image_convert im 4 )
    : i n * . a width . a height
    : ( Vec u ) d ( vec_with_cap [u] * n 3 )
    : ~ i k 0
    ~ < k n {
        : i al # i ( vec_at [u] . a data + * k 4 3 )
        : ~ i c 0
        ~ < c 3 {
            : i t + + * # i ( vec_at [u] . a data + * k 4 c ) al * 255 - 255 al 128
            ( vec_push [u] d # u >> + t >> t 8 8 )
            = c + c 1
        }
        = k + k 1
    }
    ^ @ Image { . a width . a height 3 d }
}

// OpenCV's INTER_CUBIC along one axis, `n` pixels made `m`: for each, the
// first of its four neighbours (before the edges are held) and their weights.
: PixTaps { ( Vec i ) at ( Vec f ) w }

@ __pix_taps i n i m → PixTaps {
    : ( Vec i ) at ( vec_with_cap [i] m )
    : ( Vec f ) w ( vec_with_cap [f] * 4 m )
    : f scale / # f n # f m
    : f a -0.75
    : ~ i k 0
    ~ < k m {
        : f pos - * + # f k 0.5 scale 0.5
        : f fl ( float_floor pos )
        : f x - pos fl
        : f y - 1.0 x
        : f w0 * * * a x y y
        : f w1 + * * - * + a 2.0 x + a 3.0 x x 1.0
        : f w2 + * * - * + a 2.0 y + a 3.0 y y 1.0
        ( vec_push [i] at - # i fl 1 )
        ( vec_push [f] w w0 ) ( vec_push [f] w w1 ) ( vec_push [f] w w2 ) ( vec_push [f] w - - - 1.0 w0 w1 w2 )
        = k + k 1
    }
    ^ @ PixTaps { at w }
}

@ __pix_hold i x i n → i { ^ ? < x 0 0 ? >= x n - n 1 x }

// The tower's input: the image at tw × th, normalised, patch after patch in
// token order (3 · ps · ps floats each, a channel at a time, as the conv's
// kernel is). Row by row: the source rows four taps need are resized across
// once each and kept while they are needed.
@ __pix_pixels Pix p Image im i tw i th → ( Vec f ) {
    : i ps . p ps
    : i kin * 3 * ps ps
    : i mx / tw * 2 ps
    : i w . im width
    : i h . im height
    : ( Vec f ) out ( vec_zeroed [f] * 3 * tw th )
    : PixTaps tx ( __pix_taps w tw )
    : PixTaps ty ( __pix_taps h th )
    // where column x lies within its row of tokens
    : ( Vec i ) cx ( vec_with_cap [i] tw )
    : ~ i x 0
    ~ < x tw {
        : i q / x ps
        ( vec_push [i] cx + * kin + * 4 / q 2 % q 2 % x ps )
        = x + x 1
    }
    : ( Vec f ) rows ( vec_zeroed [f] * 4 * 3 tw )
    : ( Vec i ) tag ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [i] tag -1 ) = k + k 1 }
    : ( Vec i ) use ( vec_zeroed [i] 4 )
    : ~ i y 0
    ~ < y th {
        : i y0 ( vec_at [i] . ty at y )
        = k 0
        ~ < k 4 {
            : i sy ( __pix_hold + y0 k h )
            : i s % sy 4
            ( vec_set [i] use k * s * 3 tw )
            ? != ( vec_at [i] tag s ) sy {
                ( __pix_across im sy tx rows * s * 3 tw tw )
                ( vec_set [i] tag s sy )
            } {}
            = k + k 1
        }
        : i q / y ps
        : i ro + * kin + * 4 * mx / q 2 * 2 % q 2 * ps % y ps
        : f v0 ( vec_at [f] . ty w * 4 y )
        : f v1 ( vec_at [f] . ty w + * 4 y 1 )
        : f v2 ( vec_at [f] . ty w + * 4 y 2 )
        : f v3 ( vec_at [f] . ty w + * 4 y 3 )
        : i u0 ( vec_at [i] use 0 )
        : i u1 ( vec_at [i] use 1 )
        : i u2 ( vec_at [i] use 2 )
        : i u3 ( vec_at [i] use 3 )
        : ~ i c 0
        ~ < c 3 {
            : f mean ( vec_at [f] . p mean c )
            : f std ( vec_at [f] . p std c )
            : i co + ro * c * ps ps
            = x 0
            ~ < x tw {
                : i e + * 3 x c
                : f v + + + * v0 ( vec_at [f] rows + u0 e ) * v1 ( vec_at [f] rows + u1 e ) * v2 ( vec_at [f] rows + u2 e ) * v3 ( vec_at [f] rows + u3 e )
                ( vec_set [f] out + co ( vec_at [i] cx x ) / - / v 255.0 mean std )
                = x + x 1
            }
            = c + c 1
        }
        = y + y 1
    }
    ^ out
}

// Row `sy` of the image resized across, into `rows` from `o` on.
@ __pix_across Image im i sy PixTaps tx ( Vec f ) rows i o i tw → v {
    : i w . im width
    : i ro * * sy w 3
    : ~ i x 0
    ~ < x tw {
        : i x0 ( vec_at [i] . tx at x )
        : i a0 + ro * 3 ( __pix_hold x0 w )
        : i a1 + ro * 3 ( __pix_hold + x0 1 w )
        : i a2 + ro * 3 ( __pix_hold + x0 2 w )
        : i a3 + ro * 3 ( __pix_hold + x0 3 w )
        : f w0 ( vec_at [f] . tx w * 4 x )
        : f w1 ( vec_at [f] . tx w + * 4 x 1 )
        : f w2 ( vec_at [f] . tx w + * 4 x 2 )
        : f w3 ( vec_at [f] . tx w + * 4 x 3 )
        : ~ i c 0
        ~ < c 3 {
            ( vec_set [f] rows + o + * 3 x c + + + * w0 # f ( vec_at [u] . im data + a0 c ) * w1 # f ( vec_at [u] . im data + a1 c ) * w2 # f ( vec_at [u] . im data + a2 c ) * w3 # f ( vec_at [u] . im data + a3 c ) )
            = c + c 1
        }
        = x + x 1
    }
}

// The matrices `tis` as they lie in `slot`, one behind another (__pix_floats).
@ __pix_views Pix p ( Vec i ) tis b keep GkBuf slot → ( Vec LkW ) {
    : ( Vec LkW ) ws ( vec_new [LkW] )
    : ~ i at 0
    : ~ i k 0
    ~ < k ( vec_len [i] tis ) {
        ?? ( gguf_tensor_at . p g ( vec_at [i] tis k ) ) {
            T t → {
                : b f32 & keep == . t gtype 0
                : i nv * . t d0 . t d1
                : i nf ? f32 nv / + nv 1 2
                : GkBuf d ( gk_buf_view slot at nf )
                ( vec_push [LkW] ws ? f32 ( __vis_f32w d ) ( __vis_bf16 d * 2 nv ) )
                = at + at ( __pix_line nf )
            }
            F → {}
        }
        = k + k 1
    }
    ^ ws
}

// The bytes a read asks for at once, and how many reads are under way.
: i PIX_READ 4194304

: i PIX_LANES 4

// The file to read an image's matrices from: through the page cache where it
// has room to keep the tower for the next image, else past it — a model whose
// experts fill the RAM leaves it none, and the disk is then several times
// faster alone.
@ __pix_file Pix p → ?PFile {
    ?? . p direct {
        T d → {
            : i all * * 4 . p slot ( vec_len [PixLayer] . p layers )
            : i avail ?? ( sys_mem_available ) { T x → x F → 0 }
            ? < avail * 2 all { ^ @ ?PFile { T ( PFile_share d ) } } {}
        }
        F → {}
    }
    ^ ?? . p file { T f → @ ?PFile { T ( PFile_share f ) } F → @ ?PFile { F } }
}

// A step's matrices being read into page-locked memory: for each read the
// bytes it has to bring, for each matrix where its first byte will be. A read
// is in whole pages of the file and the memory, as a direct one has to be.
: PixRead { GpuReading r ( Vec i ) want ( Vec i ) at }

// The page-locked bytes a step takes, at most.
@ __pix_host_bytes Pix p → i { ^ + * 4 . p slot * 8 * 2 PFILE_DIRECT_ALIGN }

@ __pix_read Pix p PFile f ( Vec i ) tis GpuPinned host → PixRead {
    : i pg PFILE_DIRECT_ALIGN
    : ( Vec GpuPinRead ) rs ( vec_new [GpuPinRead] )
    : ( Vec i ) want ( vec_new [i] )
    : ( Vec i ) at ( vec_new [i] )
    : ~ i h 0
    : ~ i k 0
    ~ < k ( vec_len [i] tis ) {
        ?? ( gguf_tensor_at . p g ( vec_at [i] tis k ) ) {
            T t → {
                : i pos ( gguf_tensor_pos . p g t )
                : i skip % pos pg
                : i len + skip . t nbytes
                ( vec_push [i] at + h skip )
                : ~ i o 0
                ~ < o len {
                    : i need ? < - len o PIX_READ - len o PIX_READ
                    ( vec_push [GpuPinRead] rs @ GpuPinRead { + h o ( PFile_share f ) + - pos skip o * / + need - pg 1 pg pg } )
                    ( vec_push [i] want need )
                    = o + o need
                }
                = h + h * / + len - pg 1 pg pg
            }
            F → {}
        }
        = k + k 1
    }
    ^ @ PixRead { ( gpu_pinned_read_start host rs PIX_LANES ) want at }
}

// Have they all come?
@ __pix_read_done PixRead x → b {
    : ( Vec i ) got ( gpu_pinned_read_wait . x r )
    : i n ( vec_len [i] . x want )
    : ~ b ok & > n 0 == n ( vec_len [i] got )
    : ~ i k 0
    ~ & ok < k n { = ok >= ( vec_at [i] got k ) ( vec_at [i] . x want k ) = k + k 1 }
    ^ ok
}

// The copies that take them from there to their places in `slot`.
@ __pix_ups Pix p ( Vec i ) tis PixRead x GpuPinned host GkBuf slot → ( Vec GkPinCopy ) {
    : ( Vec GkPinCopy ) ups ( vec_new [GkPinCopy] )
    : ~ i at 0
    : ~ i k 0
    ~ < k ( vec_len [i] tis ) {
        ?? ( gguf_tensor_at . p g ( vec_at [i] tis k ) ) {
            T t → {
                : i nf / + . t nbytes 3 4
                ( vec_push [GkPinCopy] ups @ GkPinCopy { ( gk_buf_view slot at nf ) ( gpu_pinned_share host ) ( vec_at [i] . x at k ) } )
                = at + at ( __pix_line nf )
            }
            F → {}
        }
        = k + k 1
    }
    ^ ups
}

// The matrices `tis` into `slot` out of the mapped file: where there is no
// page-locked memory to read them into, or they are of another type (made
// BF16 here, for every image).
@ __pix_load Pix p ( Vec i ) tis b keep GkBuf slot → b {
    : ~ b ok T
    : ~ i at 0
    : ~ i k 0
    ~ & ok < k ( vec_len [i] tis ) {
        : i ti ( vec_at [i] tis k )
        ?? ( gguf_tensor_at . p g ti ) {
            T t → {
                : b f32 & keep == . t gtype 0
                : i nv * . t d0 . t d1
                : i nf ? f32 nv / + nv 1 2
                : GkBuf d ( gk_buf_view slot at nf )
                ? ( __pix_plain t keep ) { = ok ( gk_dbuf_upload_bytes . p kit d ( gguf_tensor_bytes . p g t ) ) } {
                    : ( Vec u ) wide ( __vis_widened . p g ti . t d1 . t d0 0 )
                    = ok & > ( vec_len [u] wide ) 0 ( gk_dbuf_upload_bytes . p kit d ( slice_from_vec [u] wide ) )
                }
                // (out of this process's memory again: the page cache has it)
                ( gguf_tensor_dontneed . p g t 0 . t nbytes )
                = at + at ( __pix_line nf )
            }
            F → { = ok F }
        }
        = k + k 1
    }
    ^ ok
}

// The 2-D rotary over n rows of nh heads, hd wide, in place: pair c of a head
// (dims 2c and 2c + 1) turns by pos · base^(−2k / hd), with the patch's row
// and k = 2c in the head's first half, with its column and k = 2(c − hd/4) + 1
// in the other. Patch p is in token order, as in __vis_qkv.
@ __pix_rope GpuKit kit GkBuf x i n i mx i nh i hd f base inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `x` x ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `mx` mx ) ( gk_call_i64 c `nh` nh ) ( gk_call_i64 c `hd` hd )
    ( gk_call_f64 c `base` base )
    ^ ( _lk_ew kit c `nl_pix_rope` `if (gid < n * nh * (hd / 2)) {
    long long p = gid / (nh * (hd / 2));
    long long c = gid % (hd / 2);
    long long quarter = hd / 4;
    long long blk = p / 4;
    long long yy = (blk / mx) * 2 + (p % 4) / 2;
    long long xx = (blk % mx) * 2 + p % 2;
    float pos = c < quarter ? (float)yy : (float)xx;
    long long k = c < quarter ? 2 * c : 2 * (c - quarter) + 1;
    float th = pos * powf((float)base, -2.0f * (float)k / (float)hd);
    float cs = cosf(th);
    float sn = sinf(th);
    float a = LD(x, 2 * gid);
    float b = LD(x, 2 * gid + 1);
    ST(x, 2 * gid, a * cs - b * sn);
    ST(x, 2 * gid + 1, a * sn + b * cs);
}` * * n nh / hd 2 plan )
}

// Four patches' rows (ne wide) as one, channel by channel: y[c · 4 + s] is
// channel c of patch s.
@ __pix_gather GpuKit kit GkBuf x GkBuf y i nt i ne inout ( Vec GkLaunch ) plan → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_i64 c `nt` nt ) ( gk_call_i64 c `ne` ne )
    ^ ( _lk_ew kit c `nl_pix_gather` `if (gid < nt * 4 * ne) {
    long long t = gid / (4 * ne);
    long long r = gid % (4 * ne);
    ST(y, gid, LD(x, (t * 4 + r % 4) * ne + r / 4));
}` * * nt 4 ne plan )
}

// The buffers for a grid of tokens: the lent ones, or — none lent — new ones;
// empty when the device has no room.
@ __pix_bufs Pix p ( Vec i ) grid ( Vec GkBuf ) lent → ( Vec GkBuf ) {
    : ( Vec i ) need ( __pix_scratch p ( vec_at [i] grid 0 ) ( vec_at [i] grid 1 ) )
    : ~ ( Vec GkBuf ) bs ( vec_new [GkBuf] )
    : ~ i k 0
    ~ < k ( vec_len [i] need ) {
        : i nf ( vec_at [i] need k )
        ( vec_push [GkBuf] bs ?? ( vec_get [GkBuf] lent k ) { T b → ( gk_buf_view b 0 nf ) F → ( gk_dbuf_new . p kit nf GK_F32 ) } )
        ? ( gk_buf_ok ( vec_at [GkBuf] bs k ) ) {} { ^ ( vec_new [GkBuf] ) }
        = k + k 1
    }
    ^ bs
}

@ __pix_encode Pix p Image im0 ( Vec GkBuf ) lent → !VisOut String {
    : GpuKit kit . p kit
    : b _bt ( gk_bind_thread kit )
    // (memory of its own, where none is lent, may be short: the image is then
    // read smaller, not refused)
    : ~ ( Vec i ) grid ( __pix_grid p . im0 width . im0 height . p max_tok )
    : ~ ( Vec GkBuf ) bs ( __pix_bufs p grid lent )
    ~ & == 0 ( vec_len [GkBuf] bs ) > * ( vec_at [i] grid 0 ) ( vec_at [i] grid 1 ) 8 {
        = grid ( __pix_grid p . im0 width . im0 height * / * ( vec_at [i] grid 0 ) ( vec_at [i] grid 1 ) 4 3 )
        = bs ( __pix_bufs p grid ( vec_new [GkBuf] ) )
    }
    ? == 0 ( vec_len [GkBuf] bs ) { ^ ( __vis_fail [VisOut] `the device has no room to read the image in` ) } {}
    : i nx ( vec_at [i] grid 0 )
    : i ny ( vec_at [i] grid 1 )
    : i nt * nx ny
    : i n * 4 nt
    : i ne . p ne
    : i nff . p nff
    : i kin * 3 * . p ps . p ps
    : i nl ( vec_len [PixLayer] . p layers )
    : ~ i k 0
    : GkBuf x ( vec_at [GkBuf] bs 4 )
    : GkBuf xn ( vec_at [GkBuf] bs 5 )
    : GkBuf t ( vec_at [GkBuf] bs 6 )
    : GkBuf big ( vec_at [GkBuf] bs 0 )
    : GkBuf two ( vec_at [GkBuf] bs 1 )
    : i m * n ne
    : GkBuf qv ( gk_buf_view big 0 m )
    : GkBuf kv ( gk_buf_view big m m )
    : GkBuf vv ( gk_buf_view big * 2 m m )
    : GkBuf at ( gk_buf_view two 0 m )
    // step k's matrices: block k's, and behind the last block the merger's
    : ( Vec ( Vec i ) ) mats ( vec_new [( Vec i )] )
    = k 0
    ~ < k nl { ( vec_push [( Vec i )] mats ( vec_clone [i] . ( vec_at [PixLayer] . p layers k ) mats ) ) = k + k 1 }
    ( vec_push [( Vec i )] mats ( vec_clone [i] . p mm ) )
    // two pieces of page-locked memory, and the first two steps' matrices on
    // their way into them while the image is made ready
    : ~ ( Vec GpuPinned ) hosts ( vec_new [GpuPinned] )
    : ( Vec PixRead ) rds ( vec_new [PixRead] )
    : ?PFile file ( __pix_file p )
    ?? file {
        T f → {
            = k 0
            ~ < k 2 {
                : GpuPinned h ( gk_pinned kit ( __pix_host_bytes p ) )
                ? ( gpu_pinned_ok h ) { ( vec_push [GpuPinned] hosts h ) } {}
                = k + k 1
            }
            ? == 2 ( vec_len [GpuPinned] hosts ) {
                ( vec_push [PixRead] rds ( __pix_read p f ( vec_at [( Vec i )] mats 0 ) ( vec_at [GpuPinned] hosts 0 ) ) )
                ( vec_push [PixRead] rds ( __pix_read p f ( vec_at [( Vec i )] mats 1 ) ( vec_at [GpuPinned] hosts 1 ) ) )
            } {}
        }
        F → {}
    }
    : b feed == 2 ( vec_len [PixRead] rds )
    : Image rgb ( __pix_rgb im0 )
    : ( Vec f ) px ( __pix_pixels p rgb * * 2 . p ps nx * * 2 . p ps ny )
    : ~ b ok ( gk_dbuf_upload kit ( gk_buf_view two 0 * n kin ) px )
    : ~ ( Vec GkLaunch ) p0 ( vec_new [GkLaunch] )
    = ok & ok ( lk_matvec kit . p warp . p patch 0 two 0 t 0 ne kin n p0 )
    = ok & ok ( lk_rmsnorm kit t . p pre x ne . p eps n p0 )
    = ok & ok ( lk_run p0 )
    : f scale / 1.0 ( float_sqrt # f PIX_HD )
    // (behind the kernels that read each slot last)
    : ~ GpuMark even ( gk_mark kit )
    : ~ GpuMark odd ( gk_mark kit )
    = k 0
    ~ & ok <= k nl {
        : i side % k 2
        : b last == k nl
        : GkBuf slot ( vec_at [GkBuf] bs + 2 side )
        ? feed {
            : GpuPinned h ( vec_at [GpuPinned] hosts side )
            ?? ( vec_remove [PixRead] rds 0 ) {
                T r → {
                    // (a read that failed — a file system that opens a file
                    // for direct reads and refuses them: out of the mapping)
                    ? ( __pix_read_done r ) {
                        : GkXfer x ( gk_xfer_after kit ? == side 0 even odd ( __pix_ups p ( vec_at [( Vec i )] mats k ) r h slot ) ( vec_new [GkPinCopy] ) )
                        = ok ( gk_xfer_wait x )
                    } { = ok ( __pix_load p ( vec_at [( Vec i )] mats k ) last slot ) }
                }
                F → { = ok F }
            }
            ? & ok <= + k 2 nl {
                ?? file { T f → { ( vec_push [PixRead] rds ( __pix_read p f ( vec_at [( Vec i )] mats + k 2 ) h ) ) } F → {} }
            } {}
        } { = ok ( __pix_load p ( vec_at [( Vec i )] mats k ) last slot ) }
        ? ok {
            : ( Vec LkW ) ws ( __pix_views p ( vec_at [( Vec i )] mats k ) last slot )
            ? last { = ok ( __pix_merge p ws nt x xn t big two ) } {
                = ok ( __pix_block p ( vec_at [PixLayer] . p layers k ) ws n nx x xn t big qv kv vv at two scale )
            }
            ? == side 0 { = even ( gk_mark kit ) } { = odd ( gk_mark kit ) }
        } {}
        = k + k 1
    }
    ( gpu_staging_free )
    : ~ ( Vec u ) rows ( vec_zeroed [u] * * nt . p proj 4 )
    ? & ok ( gk_dbuf_download_bytes kit ( gk_buf_view xn 0 * nt . p proj ) ( slice_from_vec [u] rows ) ) {} { ^ ( __vis_fail [VisOut] `the device failed reading the image` ) }
    ^ @ !VisOut String { T @ VisOut { rows nx ny } }
}

// The merger over the residual x, launched: the tokens' rows into xn.
@ __pix_merge Pix p ( Vec LkW ) w i nt GkBuf x GkBuf xn GkBuf t GkBuf big GkBuf two → b {
    : GpuKit kit . p kit
    : i ne . p ne
    : ~ ( Vec GkLaunch ) pm ( vec_new [GkLaunch] )
    : ~ b ok ( lk_rmsnorm kit x . p norm xn ne . p eps * 4 nt pm )
    = ok & ok ( __pix_gather kit xn t nt ne pm )
    = ok & ok ( lk_matvec kit . p warp ( vec_at [LkW] w 0 ) 0 t 0 two 0 ne * 4 ne nt pm )
    = ok & ok ( lk_matvec kit . p warp ( vec_at [LkW] w 1 ) 0 two 0 big 0 . p proj ne nt pm )
    = ok & ok ( __vis_gelu kit big * nt . p proj T pm )
    = ok & ok ( lk_matvec kit . p warp ( vec_at [LkW] w 2 ) 0 big 0 xn 0 . p proj . p proj nt pm )
    ^ & ok ( lk_run pm )
}

// One block over the residual x, launched: its matrices are `w`.
@ __pix_block Pix p PixLayer ly ( Vec LkW ) w i n i nx GkBuf x GkBuf xn GkBuf t GkBuf big GkBuf qv GkBuf kv GkBuf vv GkBuf at GkBuf two f scale → b {
    : GpuKit kit . p kit
    : b warp . p warp
    : i ne . p ne
    : i nff . p nff
    : ~ ( Vec GkLaunch ) pa ( vec_new [GkLaunch] )
    : ~ b ok ( lk_rmsnorm kit x . ly ln1 xn ne . p eps n pa )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 0 ) 0 xn 0 qv 0 ne ne n pa )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 1 ) 0 xn 0 kv 0 ne ne n pa )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 2 ) 0 xn 0 vv 0 ne ne n pa )
    = ok & ok ( __pix_rope kit qv n nx . p nh PIX_HD . p base pa )
    = ok & ok ( __pix_rope kit kv n nx . p nh PIX_HD . p base pa )
    = ok & ok ( lk_run pa )
    = ok & ok ( gkd_attention_batch kit at qv kv vv ( gk_buf_none GK_F32 ) 1 . p nh n n PIX_HD scale )
    : ~ ( Vec GkLaunch ) pb ( vec_new [GkLaunch] )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 3 ) 0 at 0 t 0 ne ne n pb )
    = ok & ok ( lk_addv kit x t * n ne pb )
    = ok & ok ( lk_rmsnorm kit x . ly ln2 xn ne . p eps n pb )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 4 ) 0 xn 0 big 0 nff ne n pb )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 5 ) 0 xn 0 two 0 nff ne n pb )
    = ok & ok ( lk_silumul kit big two * n nff pb )
    = ok & ok ( lk_matvec kit warp ( vec_at [LkW] w 6 ) 0 big 0 t 0 ne nff n pb )
    = ok & ok ( lk_addv kit x t * n ne pb )
    ^ & ok ( lk_run pb )
}
