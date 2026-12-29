// packages/nurllama/src/dflash.nu — a DFlash draft model.
//
// Some models come with a small one that drafts for them, a block of tokens
// at a time (`dflash-*.gguf`; its architecture is DFlash 2's, as llama.cpp's
// src/models/dflash2.cpp runs it). It reads no text of its own: its attention's
// keys and values are made of the main model's hidden states, five layers'
// inputs a position, squeezed into one by `fc`. To draft behind position
// n − 1 it takes the token at n and a mask token for each of the following
// block − 1 positions through its few layers — all of them at once, every
// position seeing the others — and the main model's own output matrix gives
// each its candidates. A small table of token pairs then picks a path through
// them, one position after the other.
//
// The drafts are only proposals (spec.nu): what a generation says is the
// main model's, whatever comes from here. So the drafter may live on another
// device than the model's, and does where there is one with room for it: a
// second card too slow to hold a part of the model is quick enough for this.
//
//   ( df_need path )               → i          the device memory it takes
//   ( df_open kit path taps )      → !Dfl String
//   ( df_feed d rows pos )         → b          its context goes on: positions
//                                               pos …, their hidden states in
//                                               d.in[k] from row 0 on
//   ( df_block d emb pos )         → b          the block at pos (its tokens'
//                                               embeddings, f32): d.h, d.gate
//   ( df_walk d last ids vals k )  → ( Vec i )  the drafts, out of each
//                                               position's k candidates

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/dequant.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `kernels.nu`

// The positions of hidden states handed over at once: the drafter's window.
: i DF_CHUNK 256

: DfLayer {
    LkW q
    LkW k
    LkW v
    LkW o
    LkW gate
    LkW up
    LkW down
    LkW aconv
    LkW fconv
    GkBuf an
    GkBuf fn
    GkBuf qn
    GkBuf kn
    GkBuf abase
    GkBuf fbase
    GkBuf kc
    GkBuf vc
}

: Dfl {
    GpuKit kit
    Gguf gg
    i ne
    i nl
    i nh
    i nkv
    i hd
    i nff
    i block
    i mask
    i topk
    i rank
    i ck  // the convolutions' taps …
    i cg  // … and the values that share a coefficient
    i win
    f eps
    f base
    ( Vec LkW ) fc  // a hidden state's part of `fc` each
    GkBuf encn
    GkBuf outn
    LkW sel
    ( Vec DfLayer ) lay
    ( Vec GkBuf ) in  // win × ne: the main model's hidden states, one a tap
    // rows of DF_CHUNK positions
    GkBuf x
    GkBuf xn
    GkBuf c
    GkBuf t
    GkBuf qd
    GkBuf qr
    GkBuf kd
    GkBuf kr
    GkBuf vd
    GkBuf ao
    GkBuf part
    GkBuf g
    GkBuf u
    GkBuf dyn
    GkBuf gated  // block × rank: the selector's gate
    GkBuf sk
    i nsm
    // the context's rows: positions at[0] … at[1] − 1 are there, at[2] the
    // position of the caches' first row
    // (a cell of three, for a drafter is handed about as a value)
    ( Vec i ) at
    i cap
}

@ __df_i Gguf g s key i def → i {
    : ~ String k ( string_from `dflash.` )
    ( string_push_str k key )
    ^ ( gguf_kv_int_or g ( string_data k ) def )
}

@ __df_f Gguf g s key f def → f {
    : ~ String k ( string_from `dflash.` )
    ( string_push_str k key )
    ^ ( gguf_kv_f_or g ( string_data k ) def )
}

// The layers of the main model whose inputs it reads.
@ df_taps Gguf g → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i at ( gguf_find_kv g `dflash.target_layers` )
    ? >= at 0 { ?? ( gguf_kv_at g at ) { T a → { ( vec_extend_range [i] out . a ai 0 ( vec_len [i] . a ai ) ) } F → {} } } {}
    ^ out
}

// Why it does not draft for the model `gg` ("": it does).
// (`most`: the candidates a position that the model's head can give it)
@ df_misfit Gguf gg Gguf g2 i most → String {
    ? != 0 ( nurl_str_eq ( gguf_kv_str_or g2 `general.architecture` `` ) `dflash` ) {} { ^ ( string_from `not a DFlash model` ) }
    : ~ String ek ( string_from ( gguf_kv_str_or gg `general.architecture` `` ) )
    : ~ String bk ( string_clone ek )
    ( string_push_str ek `.embedding_length` )
    ( string_push_str bk `.block_count` )
    ? != ( gguf_kv_int_or gg ( string_data ek ) 0 ) ( __df_i g2 `embedding_length` -1 ) { ^ ( string_from `another embedding width than the model's` ) } {}
    : ( Vec i ) taps ( df_taps g2 )
    ? == ( vec_len [i] taps ) 0 { ^ ( string_from `it names no layers of the model` ) } {}
    : ~ i k 0
    ~ < k ( vec_len [i] taps ) {
        : i L ( vec_at [i] taps k )
        ? | < L 0 >= L ( gguf_kv_int_or gg ( string_data bk ) 0 ) { ^ ( string_from `it reads layers the model does not have` ) } {}
        = k + k 1
    }
    // (the selector's: the variant run here)
    ? | | < ( gguf_find_tensor g2 `selector_hidden.weight` ) 0 < ( gguf_find_tensor g2 `selector_predecessor.weight` ) 0 < ( gguf_find_tensor g2 `selector_successor.weight` ) 0 {
        ^ ( string_from `a DFlash model without a selector, or without one of its tables` )
    } {}
    : i top ( __df_i g2 `selector_top_k` 0 )
    ? | < top 1 > top most { ^ ( string_from `its selector takes more candidates than nurllama gives, or none` ) } {}
    : i block ( __df_i g2 `block_size` 0 )
    ? | < block 2 > block DF_BLOCK_MAX { ^ ( string_from `it drafts blocks of a size nurllama does not run` ) } {}
    // (a verified block's hidden states are handed over at once: `in`)
    ? < ( __df_i g2 `attention.sliding_window` 2048 ) block { ^ ( string_from `it attends fewer positions than it drafts` ) } {}
    ^ ( string_new )
}

// The longest block it may draft.
: i DF_BLOCK_MAX 64

// The rows of keys and values it keeps: two windows and a chunk.
@ __df_cap i win → i { ^ + * 2 win DF_CHUNK }

@ __df_host s name → b { ^ | != 0 ( nurl_str_eq name `selector_predecessor.weight` ) != 0 ( nurl_str_eq name `selector_successor.weight` ) }

@ df_need s path → i {
    ?? ( gguf_open path ) {
        T g → {
            : ~ i t 0
            : ( Vec GgufTensor ) ts ( gguf_tensors g )
            : ~ i k 0
            ~ < k ( vec_len [GgufTensor] ts ) {
                : GgufTensor x ( vec_at [GgufTensor] ts k )
                ? ( __df_host ( string_data . x name ) ) {} { = t + t . x nbytes }
                = k + k 1
            }
            : i ne ( __df_i g `embedding_length` 0 )
            : i win ( __df_i g `attention.sliding_window` 2048 )
            : i kvd * ( __df_i g `attention.head_count_kv` ( __df_i g `attention.head_count` 0 ) ) ( __df_i g `attention.key_length` 0 )
            = t + t * * * 4 win ne ( vec_len [i] ( df_taps g ) )
            = t + t * * * 4 ( __df_cap win ) kvd ( __df_i g `block_count` 0 )
            // (rows of a chunk: some eight of the residual's width, two of
            // the FFN's; and the pool's rounding)
            ^ + + t * * 4 DF_CHUNK + * 8 ne * 2 ( __df_i g `feed_forward_length` 0 ) 134217728
        }
        F _ → { ^ 0 }
    }
}

// Columns [c0, c0 + cols) of the matrix `name`, up as the kernels read them.
@ __df_cols GpuKit kit Gguf g s name i c0 i cols → LkW {
    : i ti ( gguf_find_tensor g name )
    ? < ti 0 { ^ ( lk_w_none ) } {}
    ?? ( gguf_tensor_at g ti ) {
        T t → {
            : i gt . t gtype
            : i bl ( gguf_type_blck gt )
            : i sz ( gguf_type_size gt )
            ? | | < bl 1 != 0 % cols bl != 0 % . t d0 bl { ^ ( lk_w_none ) } {}
            ? | < c0 0 > + c0 cols . t d0 { ^ ( lk_w_none ) } {}
            : i rb * / . t d0 bl sz
            : i cb * / cols bl sz
            : i nb * cb . t d1
            ? != 0 % nb 4 { ^ ( lk_w_none ) } {}
            : ( Slice u ) src ( gguf_tensor_bytes g t )
            : GkBuf b ( gk_dbuf_new kit / nb 4 GK_F32 )
            : ~ b ok ( gk_buf_ok b )
            ? == cb rb { = ok & ok ( gk_hbuf_upload_bytes kit ( gk_hbuf_of b 0 / nb 2 F ) src ) } {
                : ~ ( Vec u ) part ( vec_with_cap [u] nb )
                : ~ i r 0
                ~ < r . t d1 {
                    ( bytes_extend_slice part ( slice_window [u] src + * r rb * / c0 bl sz cb ) )
                    = r + r 1
                }
                = ok & ok ( gk_hbuf_upload_bytes kit ( gk_hbuf_of b 0 / nb 2 F ) ( slice_from_vec [u] part ) )
            }
            ? & ok ( lk_repacked gt ) {
                : GkBuf d ( gk_dbuf_new kit / nb 4 GK_F32 )
                : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
                = ok & & & ( gk_buf_ok d ) ( lk_repack kit gt ( gk_bbuf_of b 0 nb ) ( gk_bbuf_of d 0 nb ) / cols 32 / nb sz p ) ( lk_run p ) ( gk_sync kit )
                ^ ? ok ( lk_w_at d 0 gt nb ) ( lk_w_none )
            } {}
            ^ ? ok ( lk_w_at b 0 gt nb ) ( lk_w_none )
        }
        F → { ^ ( lk_w_none ) }
    }
}

@ __df_name i L s suffix → String {
    : ~ String n ( string_from `blk.` )
    ( string_push_int n L )
    ( string_push_str n `.` )
    ( string_push_str n suffix )
    ^ n
}

@ __df_mat GpuKit kit Gguf g i L s suffix i cols inout b ok → LkW {
    : LkW w ( __df_cols kit g ( string_data ( __df_name L suffix ) ) 0 cols )
    ? ( lk_w_ok w ) {} { = ok F }
    ^ w
}

@ __df_vec GpuKit kit Gguf g s name inout b ok → GkBuf {
    : i ti ( gguf_find_tensor g name )
    ? >= ti 0 {
        ?? ( gguf_dequant g ti ) {
            T raw → {
                : GkBuf b ( gk_dbuf_new kit / ( vec_len [u] raw ) 4 GK_F32 )
                ? & ( gk_buf_ok b ) ( gk_dbuf_upload_bytes kit b ( slice_from_vec [u] raw ) ) { ^ b } {}
            }
            F _ → {}
        }
    } {}
    = ok F
    ^ ( gk_buf_none GK_F32 )
}

@ df_open GpuKit kit s path → !Dfl String {
    ?? ( gguf_open path ) {
        T g → {
            : i ne ( __df_i g `embedding_length` 0 )
            : i nh ( __df_i g `attention.head_count` 0 )
            : i nkv ( __df_i g `attention.head_count_kv` nh )
            : i hd ( __df_i g `attention.key_length` 0 )
            : i nff ( __df_i g `feed_forward_length` 0 )
            : i block ( __df_i g `block_size` 0 )
            : i win ( __df_i g `attention.sliding_window` 2048 )
            : i rank ( __df_i g `selector_rank` 0 )
            : i ck ( __df_i g `conv_kernel_size` 0 )
            : i cg ( __df_i g `conv_group_size` 0 )
            : i topk ( __df_i g `selector_top_k` 0 )
            : i mask ( gguf_kv_int_or g `tokenizer.ggml.mask_token_id` -1 )
            ? | | | | | | | < ne 1 < nh 1 < nkv 1 < hd 64 < block 2 < rank 1 < topk 1 | | < ck 1 < cg 1 < mask 0 {
                ^ @ !Dfl String { F ( string_from `the draft model is missing its dflash.* hyperparameters` ) }
            } {}
            ? | | != 0 % ne cg != 0 % hd 64 > block DF_BLOCK_MAX { ^ @ !Dfl String { F ( string_from `the draft model has a shape nurllama does not run` ) } } {}
            : i qd * nh hd
            : i kvd * nkv hd
            : i cap ( __df_cap win )
            : i ntap ( vec_len [i] ( df_taps g ) )
            : ~ b ok T
            : ( Vec LkW ) fc ( vec_new [LkW] )
            : ( Vec GkBuf ) in ( vec_new [GkBuf] )
            : ~ i k 0
            ~ & ok < k ntap {
                : LkW w ( __df_cols kit g `fc.weight` * k ne ne )
                ? ( lk_w_ok w ) {} { = ok F }
                ( vec_push [LkW] fc w )
                ( vec_push [GkBuf] in ( gk_dbuf_new kit * win ne GK_F32 ) )
                ? ( gk_buf_ok ( vec_at [GkBuf] in k ) ) {} { = ok F }
                = k + k 1
            }
            : ( Vec DfLayer ) lay ( vec_new [DfLayer] )
            : ~ i L 0
            ~ & ok < L ( __df_i g `block_count` 0 ) {
                : GkBuf kc ( gk_dbuf_new kit / * cap kvd 2 GK_F32 )
                : GkBuf vc ( gk_dbuf_new kit / * cap kvd 2 GK_F32 )
                ? & ( gk_buf_ok kc ) ( gk_buf_ok vc ) {} { = ok F }
                ( vec_push [DfLayer] lay @ DfLayer {
                    ( __df_mat kit g L `attn_q.weight` ne ok ) ( __df_mat kit g L `attn_k.weight` ne ok ) ( __df_mat kit g L `attn_v.weight` ne ok )
                    ( __df_mat kit g L `attn_output.weight` qd ok )
                    ( __df_mat kit g L `ffn_gate.weight` ne ok ) ( __df_mat kit g L `ffn_up.weight` ne ok ) ( __df_mat kit g L `ffn_down.weight` nff ok )
                    ( __df_mat kit g L `attn_conv_proj.weight` ne ok ) ( __df_mat kit g L `ffn_conv_proj.weight` ne ok )
                    ( __df_vec kit g ( string_data ( __df_name L `attn_norm.weight` ) ) ok ) ( __df_vec kit g ( string_data ( __df_name L `ffn_norm.weight` ) ) ok )
                    ( __df_vec kit g ( string_data ( __df_name L `attn_q_norm.weight` ) ) ok ) ( __df_vec kit g ( string_data ( __df_name L `attn_k_norm.weight` ) ) ok )
                    ( __df_vec kit g ( string_data ( __df_name L `attn_conv_base` ) ) ok ) ( __df_vec kit g ( string_data ( __df_name L `ffn_conv_base` ) ) ok )
                    kc vc } )
                = L + L 1
            }
            : GkBuf encn ( __df_vec kit g `enc.output_norm.weight` ok )
            : GkBuf outn ( __df_vec kit g `output_norm.weight` ok )
            : LkW sel ( __df_cols kit g `selector_hidden.weight` 0 ne )
            ? & & ok ( lk_w_ok sel ) >= ( gguf_find_tensor g `selector_successor.weight` ) 0 {} {
                ^ @ !Dfl String { F ( string_from `the draft model's tensors are missing, of a type nurllama does not run, or the device has no room for them` ) }
            }
            : i n DF_CHUNK
            : ~ i pl 1
            : ~ i fb 1
            ~ <= fb block { : i l ( lk_fattn_part_len fb nh nkv hd ) ? > l pl { = pl l } {} = fb + fb 1 }
            : i dynw * * 2 ck / ne cg
            : i nsm ( gk_sm_count kit )
            : Dfl d @ Dfl { ( GpuKit_share kit ) g ne L nh nkv hd nff block mask topk rank ck cg win
                ( __df_f g `attention.layer_norm_rms_epsilon` 0.00001 ) ( __df_f g `rope.freq_base` 10000.0 )
                fc encn outn sel lay in
                ( gk_dbuf_new kit * n ne GK_F32 ) ( gk_dbuf_new kit * n ne GK_F32 ) ( gk_dbuf_new kit * block ne GK_F32 ) ( gk_dbuf_new kit * n ne GK_F32 )
                ( gk_dbuf_new kit * block qd GK_F32 ) ( gk_dbuf_new kit * block qd GK_F32 )
                ( gk_dbuf_new kit * n kvd GK_F32 ) ( gk_dbuf_new kit * n kvd GK_F32 ) ( gk_dbuf_new kit * n kvd GK_F32 )
                ( gk_dbuf_new kit * block qd GK_F32 ) ( gk_dbuf_new kit pl GK_F32 )
                ( gk_dbuf_new kit * block nff GK_F32 ) ( gk_dbuf_new kit * block nff GK_F32 )
                ( gk_dbuf_new kit * block dynw GK_F32 ) ( gk_dbuf_new kit * block rank GK_F32 )
                ( gk_dbuf_new kit ? > nsm 0 * nsm 16384 1 GK_F32 ) nsm
                ( vec_zeroed [i] 3 ) cap }
            ? & & & & & & & & & & ( gk_buf_ok . d x ) ( gk_buf_ok . d xn ) ( gk_buf_ok . d c ) ( gk_buf_ok . d t ) ( gk_buf_ok . d qd ) ( gk_buf_ok . d qr )
            ( gk_buf_ok . d ao ) ( gk_buf_ok . d part ) ( gk_buf_ok . d u ) ( gk_buf_ok . d dyn ) ( gk_buf_ok . d sk ) {} {
                ^ @ !Dfl String { F ( string_from `the device has no room for the draft model` ) }
            }
            ^ @ !Dfl String { T d }
        }
        F e → { ^ @ !Dfl String { F e } }
    }
}

// y ← W · x over n rows.
@ __df_mv Dfl d LkW w GkBuf x i xoff GkBuf y i rows i cols i n inout ( Vec GkLaunch ) p → b {
    ^ ( lk_matvec_sk . d kit T w 0 x xoff y 0 rows cols n . d sk . d nsm p )
}

@ __df_lo Dfl d → i { ^ ( vec_at [i] . d at 0 ) }

// Room in the caches for rows up to position `end` − 1, with at least a
// window's rows before `pos` kept.
@ __df_room Dfl d i pos i end → b {
    ? <= - end ( vec_at [i] . d at 2 ) . d cap { ^ T } {}
    : i w - . d win 1
    : i from ? > ( __df_lo d ) - pos w ( __df_lo d ) - pos w
    : i n - pos from
    : i rw / * . d nkv . d hd 2
    : ~ b ok T
    ? > n 0 {
        : ~ i L 0
        ~ < L . d nl {
            : DfLayer y ( vec_at [DfLayer] . d lay L )
            = ok & ok ( gk_dbuf_copy . d kit ( gk_buf_view . y kc 0 * n rw ) ( gk_buf_view . y kc * - from ( vec_at [i] . d at 2 ) rw * n rw ) )
            = ok & ok ( gk_dbuf_copy . d kit ( gk_buf_view . y vc 0 * n rw ) ( gk_buf_view . y vc * - from ( vec_at [i] . d at 2 ) rw * n rw ) )
            = L + L 1
        }
    } {}
    ( vec_set [i] . d at 2 from )
    ( vec_set [i] . d at 0 from )
    ^ ok
}

@ df_feed Dfl d i rows i pos → b {
    : i ne . d ne
    : i kvd * . d nkv . d hd
    // (a sequence of its own, or one that goes on elsewhere)
    ? | > pos ( vec_at [i] . d at 1 ) <= pos ( __df_lo d ) { ( vec_set [i] . d at 0 pos ) ( vec_set [i] . d at 1 pos ) ( vec_set [i] . d at 2 pos ) } {}
    : ~ b ok T
    : ~ i a 0
    ~ & ok < a rows {
        : i n ? < - rows a DF_CHUNK - rows a DF_CHUNK
        : i at + pos a
        = ok ( __df_room d at + at n )
        : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
        : ~ i k 0
        ~ < k ( vec_len [LkW] . d fc ) {
            = ok & ok ( __df_mv d ( vec_at [LkW] . d fc k ) ( vec_at [GkBuf] . d in k ) * a ne ? == k 0 . d x . d t ne ne n p )
            ? > k 0 { = ok & ok ( lk_addv . d kit . d x . d t * n ne p ) } {}
            = k + k 1
        }
        = ok & ok ( lk_rmsnorm . d kit . d x . d encn . d xn ne . d eps n p )
        : ~ i L 0
        ~ < L . d nl {
            : DfLayer y ( vec_at [DfLayer] . d lay L )
            = ok & ok ( __df_mv d . y k . d xn 0 . d kd kvd ne n p )
            = ok & ok ( __df_mv d . y v . d xn 0 . d vd kvd ne n p )
            = ok & ok ( __df_keys d y at n p )
            = L + L 1
        }
        = ok & ok ( lk_run p )
        = a + a n
    }
    ( vec_set [i] . d at 1 ? ok + pos rows pos )
    ^ ok
}

// n rows of keys (kd) and values (vd) at position `at`, into layer y's
// caches.
@ __df_keys Dfl d DfLayer y i at i n inout ( Vec GkLaunch ) p → b {
    : i kvd * . d nkv . d hd
    : ~ b ok ( lk_rmsnorm . d kit . d kd . y kn . d kr . d hd . d eps * . d nkv n p )
    = ok & ok ( lk_rope_ff . d kit . d kr . d nkv . d hd 0 . d hd at . d base 1 ( gk_buf_none GK_F32 ) n p )
    = ok & ok ( lk_kv_put16 . d kit . y kc . d kr * - at ( vec_at [i] . d at 2 ) kvd kvd * n kvd p )
    ^ & ok ( lk_kv_put16 . d kit . y vc . d vd * - at ( vec_at [i] . d at 2 ) kvd kvd * n kvd p )
}

// out[p] ← Σ_tap (dyn[p] + base) ⊙ h[p − tap]: a position and the ones just
// before it in the block, by coefficients of its own (a `cg` of values each)
// on top of fixed ones. `side` 0 before a part of the layer, 1 behind it.
@ __df_conv Dfl d GkBuf h GkBuf bs i side GkBuf out i n inout ( Vec GkLaunch ) p → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `h` h ) ( gk_call_dev_in c `dyn` . d dyn ) ( gk_call_dev_in c `bs` bs ) ( gk_call_dev c `out` out )
    ( gk_call_i64 c `ne` . d ne ) ( gk_call_i64 c `ck` . d ck ) ( gk_call_i64 c `cg` . d cg ) ( gk_call_i64 c `side` side ) ( gk_call_i64 c `n` n )
    ^ ( _lk_rec . d kit c `nl_df_conv` `if (gid < n * ne) {
    long long r = gid / ne;
    long long e = gid % ne;
    long long ng = ne / cg;
    float s = 0.0f;
    for (long long t = 0; t < ck && t <= r; t++) {
        s += (LD(dyn, r * 2 * ck * ng + (side * ck + t) * ng + e / cg) + LD(bs, (side * ck + t) * ne + e)) * LD(h, (r - t) * ne + e);
    }
    ST(out, gid, s);
}` ( gk_grid * n . d ne 256 ) 256 p )
}

@ df_block Dfl d ( Slice u ) emb i pos → b {
    : i n . d block
    : i ne . d ne
    : i qw * . d nh . d hd
    : i kvd * . d nkv . d hd
    : i nff . d nff
    : i dynw * * 2 . d ck / ne . d cg
    ? & ( __df_room d pos + pos n ) ( gk_dbuf_upload_bytes . d kit ( gk_buf_view . d x 0 * n ne ) emb ) {} { ^ F }
    // (what it attends: a window that ends with the block's first position)
    : i w - . d win 1
    : i from ? > ( __df_lo d ) - pos w ( __df_lo d ) - pos w
    : i rw / kvd 2
    : i nk - + pos n from
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    : ~ b ok T
    : ~ i L 0
    ~ < L . d nl {
        : DfLayer y ( vec_at [DfLayer] . d lay L )
        = ok & ok ( lk_rmsnorm . d kit . d x . y an . d xn ne . d eps n p )
        = ok & ok ( __df_mv d . y aconv . d xn 0 . d dyn dynw ne n p )
        = ok & ok ( __df_conv d . d xn . y abase 0 . d c n p )
        = ok & ok ( __df_mv d . y q . d c 0 . d qd qw ne n p )
        = ok & ok ( __df_mv d . y k . d c 0 . d kd kvd ne n p )
        = ok & ok ( __df_mv d . y v . d c 0 . d vd kvd ne n p )
        = ok & ok ( lk_rmsnorm . d kit . d qd . y qn . d qr . d hd . d eps * . d nh n p )
        = ok & ok ( lk_rope_ff . d kit . d qr . d nh . d hd 0 . d hd pos . d base 1 ( gk_buf_none GK_F32 ) n p )
        = ok & ok ( __df_keys d y pos n p )
        = ok & ok ( lk_fattn . d kit 16 . d qr ( gk_buf_view . y kc * - from ( vec_at [i] . d at 2 ) rw * nk rw ) ( gk_buf_view . y vc * - from ( vec_at [i] . d at 2 ) rw * nk rw ) . d ao . d part . d nh . d nkv . d hd nk n / 1.0 ( sqrt # f . d hd ) 0 0 p )
        = ok & ok ( __df_mv d . y o . d ao 0 . d t ne qw n p )
        = ok & ok ( __df_conv d . d t . y abase 1 . d c n p )
        = ok & ok ( lk_addv . d kit . d x . d c * n ne p )
        = ok & ok ( lk_rmsnorm . d kit . d x . y fn . d xn ne . d eps n p )
        = ok & ok ( __df_mv d . y fconv . d xn 0 . d dyn dynw ne n p )
        = ok & ok ( __df_conv d . d xn . y fbase 0 . d c n p )
        = ok & ok ( __df_mv d . y gate . d c 0 . d g nff ne n p )
        = ok & ok ( __df_mv d . y up . d c 0 . d u nff ne n p )
        = ok & ok ( lk_silumul . d kit . d g . d u * n nff p )
        = ok & ok ( __df_mv d . y down . d g 0 . d t ne nff n p )
        = ok & ok ( __df_conv d . d t . y fbase 1 . d c n p )
        = ok & ok ( lk_addv . d kit . d x . d c * n ne p )
        = L + L 1
    }
    // (its output rows in xn; the selector's gates come to the host)
    = ok & ok ( lk_rmsnorm . d kit . d x . d outn . d xn ne . d eps n p )
    = ok & ok ( __df_mv d . d sel . d xn 0 . d gated . d rank ne n p )
    ^ & ok ( lk_run p )
}

// Row `r` of a selector table, times nothing yet: its floats onto `out`.
@ __df_row Dfl d s name i r inout ( Vec f ) out → v {
    : i ti ( gguf_find_tensor . d gg name )
    ?? ( gguf_dequant_range . d gg ti * r . d rank . d rank ) {
        T raw → {
            : ~ i k 0
            ~ < k . d rank {
                ( vec_push [f] out ?? ( bytes_read_u32_le raw * 4 k ) { T b0 → # f ( bits_to_f32 # i b0 ) F → 0.0 } )
                = k + k 1
            }
        }
        F _ → { : ~ i k 0 ~ < k . d rank { ( vec_push [f] out 0.0 ) = k + k 1 } }
    }
}

// The drafts behind `last`: at each position the candidate with the most of
// the main model's head and of the table's say on the token before it.
// `ids`, `vals`: k candidates for each of the block's rows, the first of
// which is `last`'s own.
@ df_walk Dfl d i last ( Vec i ) ids ( Vec f ) vals i k → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec f ) gate ( vec_zeroed [f] * . d block . d rank )
    ? ( gk_dbuf_download . d kit . d gated gate ) {} { ^ out }
    : i rank . d rank
    : ~ i prev last
    : ~ i r 1
    ~ < r . d block {
        : ~ ( Vec f ) by ( vec_with_cap [f] rank )
        ( __df_row d `selector_predecessor.weight` prev by )
        : ~ i best -1
        : ~ f top 0.0
        : ~ i j 0
        ~ < j k {
            : i id ( vec_at [i] ids + * r k j )
            : ~ ( Vec f ) su ( vec_with_cap [f] rank )
            ( __df_row d `selector_successor.weight` id su )
            : ~ f s ( vec_at [f] vals + * r k j )
            : ~ i e 0
            ~ < e rank { = s + s * * ( vec_at [f] by e ) ( vec_at [f] gate + * r rank e ) ( vec_at [f] su e ) = e + e 1 }
            ? | < best 0 > s top { = best id = top s } {}
            = j + j 1
        }
        ( vec_push [i] out best )
        = prev best
        = r + r 1
    }
    ^ out
}
