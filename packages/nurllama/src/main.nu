// nurllama — run language models locally.
//
//   nurllama start [-y]                       interactive setup wizard:
//                                             pick a model, choose the bind
//                                             scope (localhost / network) and
//                                             access (open / bearer token) and
//                                             the port, saved to config.json;
//                                             launches the web chat server. A
//                                             second run reuses the config
//                                             (-y = without asking). The server
//                                             hosts a web chat UI with per-
//                                             browser cookie sessions and a
//                                             conversation history in nurldb.
//   nurllama pull <src> [--name N]            download into ~/.nurllama
//                                             (hf.co/ORG/REPO/FILE.gguf or a
//                                             URL; resumes a broken pull)
//   nurllama list · rm <name> · verify <name> the local model store
//   nurllama serve [model] [--host H] [--port N]  ollama- + OpenAI-compatible HTTP API
//                                             + the web chat UI at /. The
//                                             model is the default: the web
//                                             UI chats with it, /api requests
//                                             may name their own
//   nurllama chat <model|name|hf-ref>         interactive chat (model's
//                                             own template from GGUF)
//   nurllama run <model|name|hf-ref> <prompt> generate (stream to stdout)
//     a model that is neither a local file nor a name in the store is a
//     Hugging Face ref (org/repo/file.gguf) fetched on demand into the
//     shared ~/.nurl/models cache via the hub package — no separate pull
//     -n N (default 64) · --temp F (0 = greedy, default 0.8)
//     --topk N · --topp F · --seed N · --ctx N
//     diffusion models add: --block N · --threshold F ·
//     --edit-threshold F · --post-steps N (temp defaults to 0)
//   nurllama convert <hf-dir|hf-ref> <out.gguf>  HF checkpoint → GGUF (the
//                                             checkpoint may be a local dir or
//                                             an org/repo ref fetched via hub)
//   nurllama finetune <model.gguf> <data.txt>  LoRA finetune on the GPU
//                     [--out a.st] [--merged m.st] [--steps N] [--lr X]
//                     [--rank R] [--alpha A] [--seq T] [--seed S] [--f32]
//                     [--checkpoint c.st] [--save-every N] [--resume]
//                     [--window-stride N]  (0 = spread over the corpus)
//     --type q8_0 (default) | f16 | bf16 | f32
//   nurllama logits <model.gguf> <prompt>     final-position logits, one
//                                             per line (verification tap)
//   nurllama dlogits / dgen                   diffusion verification taps
//                                             (window logits / denoise ids)
//   nurllama mtplogits <model.gguf> <id> …    the MTP block's logits after
//                                             the ids (verification tap)
//   nurllama tokenize <model.gguf> <text>     encode → token ids
//   nurllama detok <model.gguf> <id> [id …]   decode ids → bytes
//   nurllama vocab <model.gguf> [n]           dump the first n pieces
//   nurllama selftest                         synthetic SPM + BPE vocab
//                                             round-trips, bit-exact
//
// Everything is loaded from the model file alone (tokenizer.ggml.* +
// llama.* metadata + tensors via packages/gguf); compute runs on
// packages/gpu — CUDA when present, NURL_GPU=cpu for the host backend.

$ `stdlib/core/io.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/utf8.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/rng.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/write.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/hub/src/store.nu`
$ `deps/hub/src/hf.nu`
$ `deps/hub/src/pull.nu`
$ `deps/hub/src/hub.nu`
$ `tokenizer.nu`
$ `kernels.nu`
$ `model.nu`
$ `split.nu`
$ `sample.nu`
$ `spec.nu`
$ `store.nu`
$ `sidecar.nu`
$ `pull.nu`
$ `chat.nu`
$ `vision.nu`
$ `api.nu`
$ `convert.nu`
$ `finetune.nu`
$ `diffuse.nu`
$ `config.nu`
$ `start.nu`
$ `stdlib/std/term.nu`
$ `stdlib/core/slice.nu`

// Has the vocabulary of the model whose metadata is `gg` Mistral's words for
// an image?
@ __nl_tekken Gguf gg → b {
    : i ki ( gguf_find_kv gg `tokenizer.ggml.tokens` )
    ? < ki 0 { ^ F } {}
    ?? ( gguf_kv_at gg ki ) {
        T a → {
            : ~ b img F
            : ~ i k 0
            ~ < k ( vec_len [String] . a astr ) {
                ? ( string_eq_raw ( vec_at [String] . a astr k ) `<|image_pad|>` ) { ^ F } {}
                ? ( string_eq_raw ( vec_at [String] . a astr k ) `[IMG_BREAK]` ) { = img T } {}
                = k + k 1
            }
            ^ img
        }
        F → { ^ F }
    }
}

// A message's content for `chat-template`: a string, or an array of parts —
// text (a line each, as the API has them), and anything else an image.
@ __nl_content Json mo → String {
    ?? ( json_obj_get mo `content` ) {
        T cv → {
            ? ( json_is_arr cv ) {
                : String out ( string_new )
                : ~ b text F
                : ~ i k 0
                ~ < k ( json_arr_len cv ) {
                    ?? ( json_arr_get cv k ) {
                        T p → {
                            // (rendered, not run: which image is all one)
                            : b t != 0 ( nurl_str_eq ( string_data ( __nl_jstr p `type` `` ) ) `text` )
                            ? & & t text > ( string_len out ) 0 { ( string_push_char out 10 ) } {}
                            ? t { ( string_push_str out ( string_data ( __nl_jstr p `text` `` ) ) ) } { ( string_push_str out ( string_data ( chat_image_mark 0 ) ) ) }
                            = text t
                        }
                        F → {}
                    }
                    = k + k 1
                }
                ^ out
            } {}
        }
        F → {}
    }
    ^ ( __nl_jstr mo `content` `` )
}

// A string field of a JSON object, or `def`.
@ __nl_jstr Json j s key s def → String {
    ?? ( json_obj_get j key ) {
        T v → { ? ( json_is_str v ) { ^ ( string_from ( json_str_data v ) ) } {} }
        F → {}
    }
    ^ ( string_from def )
}

// One think-split event line, ["R"|"C", full[from, upto)], when non-empty.
@ __nl_ts_event s kind String full i from i upto → v {
    ? > upto from {} { ^ }
    : Json e ( json_arr_new )
    : b _1 ( json_arr_push e ( json_str_lit kind ) )
    : b _2 ( json_arr_push e ( json_str_lit ( string_data ( string_substr full from - upto from ) ) ) )
    ( nurl_println ( string_data ( json_stringify e ) ) )
}

@ __nl_err String e → i {
    ( nurl_eprintln ( string_data e ) )
    ^ 1
}

// Resolve a model argument to a local path. An existing file/path or a name
// in the local ~/.nurllama store resolves through nl_resolve (unchanged);
// anything else is treated as a Hugging Face ref and fetched on demand into
// the shared ~/.nurl/models cache via the hub package — so `nurllama run
// org/repo/model.gguf` just works without a separate pull. None on a fetch
// error (already reported).
//
// Only a ref that names a .gguf file is fetched here. A bare org/repo is a
// whole safetensors checkpoint repository — gigabytes that run/chat/serve
// could not open anyway — so it gets guidance instead of a download, and an
// argument with no slash at all (a typo, or a name missing from the store)
// gets the short list of what a model argument can be.
@ __nl_resolve_or_fetch String root s arg → ?String {
    ?? ( nl_resolve root arg ) {
        T p → { ^ @ ?String { T p } }
        F → {}
    }
    ? < ( nurl_str_find arg `/` ) 0 {
        ( nurl_eprintln `nurllama: not a file and not a stored model name (nurllama list)` )
        ( nurl_eprintln `  a model argument is one of:` )
        ( nurl_eprintln `    a stored name          nurllama list` )
        ( nurl_eprintln `    a local .gguf file     ./model.gguf` )
        ( nurl_eprintln `    a Hugging Face ref     org/repo/model.gguf  (fetched on demand)` )
        ^ @ ?String { F }
    } {}
    ? != 0 ( nurl_str_ends arg `.gguf` ) {} {
        ( nurl_eprintln `nurllama: this ref names a whole repository, not a .gguf file — a repository is fetched on purpose, not on the way` )
        ( nurl_eprintln `  a GGUF in the repo       nurllama run org/repo/model.gguf "..."` )
        ( nurl_eprintln `  a safetensors checkpoint hub dir org/repo   (then nurllama run <that directory> "...")` )
        ( nurl_eprintln `  merged finetune weights  nurllama run base.gguf "..." --weights merged.safetensors` )
        ^ @ ?String { F }
    }
    ?? ( hub_get arg ) {
        T p → {
            // (a split model's other files come along: its tensors)
            ?? ( nl_fetch_parts arg \ s r → v {
                : String m ( string_from `nurllama: fetching its other file too: ` )
                ( string_push_str m r )
                ( nurl_eprintln ( string_data m ) )
            } ) {
                T _ → {}
                F e → { ( nurl_eprintln ( string_data e ) ) ^ @ ?String { F } }
            }
            // (a model's own MTP file comes along: its drafts; and the
            // repository's vision projector: the images it is sent)
            ( __nl_fetch_mtp arg p )
            ( __nl_fetch_mmproj arg p )
            ^ @ ?String { T p }
        }
        F e → { ( nurl_eprintln ( string_data e ) ) ^ @ ?String { F } }
    }
}

// `nurllama pull` of hf.co/ORG/REPO/FILE.gguf: the MTP file of a model that has it apart
// fetched too (or found in hub's cache) and recorded in the model's
// manifest — a blob, no model of its own (sidecar.nu: nl_mtp_for finds it).
@ __nl_pull_mtp String root s src String name → v {
    ? != 0 ( nurl_str_starts src `hf.co/` ) {} { ^ }
    ?? ( nl_resolve root ( string_data name ) ) {
        T mp → {
            // (one its manifest holds already — a pull of the same file
            // again — is kept)
            : String have0 ( nl_store_mtp_hex root ( string_data name ) )
            ? & == ( string_len have0 ) 64 ( file_exists ( string_data ( nl_blob_path root ( string_data have0 ) ) ) ) { ^ } {}
            // (one hub's cache holds already: recorded, not fetched again)
            : ~ String have ( string_new )
            ?? ( nl_sidecar src mp `mtp-` have ) {
                T f → {
                    : String hx ( nl_sidecar_hex ( string_data f ) )
                    ? == ( string_len hx ) 64 { ( __nl_record_mtp root name hx ) } {}
                    ^
                }
                F → {}
            }
            : ~ String msha ( string_new )
            : String mref ( nl_mtp_ref_sha src mp msha )
            ? == ( string_len mref ) 0 { ^ } {}
            // (org/repo@rev/path → hf.co/org/repo/path: the main file's
            // branch, as nl_resolve_url reads it)
            : HubRef hr ( hub_ref_parse ( string_data mref ) )
            : String msrc ( string_from `hf.co/` )
            ( string_push_str msrc ( string_data . hr repo ) )
            ( string_push_char msrc 47 )
            ( string_push_str msrc ( string_data . hr subpath ) )
            // (checked against its published digest; staged by its URL,
            // as every download is)
            : String stage ( string_clone name )
            ( string_push_str stage ` (MTP)` )
            : String msg ( string_from `nurllama: pulling its MTP file too: ` )
            ( string_push_str msg ( string_data msrc ) )
            ( nurl_eprintln ( string_data msg ) )
            ?? ( nl_pull_blob root ( string_data msrc ) ( string_data stage ) ( string_data msha ) ) {
                T hx → { ( __nl_record_mtp root name hx ) }
                F e → {
                    : String em ( string_from `nurllama: the MTP file did not download (the model runs without its drafts): ` )
                    ( string_push_str em ( string_data e ) )
                    ( nurl_eprintln ( string_data em ) )
                }
            }
        }
        F → {}
    }
}

// Model `name`'s manifest names `hex` its MTP file (a failure said).
@ __nl_record_mtp String root String name String hex → v {
    ?? ( nl_store_set_mtp root ( string_data name ) ( string_data hex ) ) {
        T _ → {
            : String m ( string_from `the MTP file is recorded with ` )
            ( string_push_str m ( string_data name ) )
            ( string_push_str m ` (sha256:` )
            ( string_push_str m ( string_data ( string_substr hex 0 12 ) ) )
            ( string_push_str m `…)\n` )
            ( nurl_print ( string_data m ) )
        }
        F e → { ( nurl_eprintln ( string_data e ) ) }
    }
}

// Pull the MTP file a main file fetched from `ref` drafts with
// (sidecar.nu: nl_mtp_ref) — a failure said, the model usable without it.
@ __nl_fetch_mtp s ref String path → v {
    : String mref ( nl_mtp_ref ref path )
    ? == ( string_len mref ) 0 { ^ } {}
    : String msg ( string_from `nurllama: fetching its MTP file too: ` )
    ( string_push_str msg ( string_data mref ) )
    ( nurl_eprintln ( string_data msg ) )
    ?? ( hub_get ( string_data mref ) ) {
        T _p → {}
        F e → {
            : String em ( string_from `nurllama: the MTP file did not download (the model runs without its drafts): ` )
            ( string_push_str em ( string_data e ) )
            ( nurl_eprintln ( string_data em ) )
        }
    }
}

// Pull the vision projector the repository of a model fetched from `ref`
// keeps for it (sidecar.nu: nl_mmproj_ref) — a failure said, the model
// usable without it (it reads no images then).
@ __nl_fetch_mmproj s ref String path → v {
    : String vref ( nl_mmproj_ref ref path )
    ? == ( string_len vref ) 0 { ^ } {}
    : String msg ( string_from `nurllama: fetching its vision projector too: ` )
    ( string_push_str msg ( string_data vref ) )
    ( nurl_eprintln ( string_data msg ) )
    ?? ( hub_get ( string_data vref ) ) {
        T _p → {}
        F e → {
            : String em ( string_from `nurllama: the vision projector did not download (the model runs, but sees no images): ` )
            ( string_push_str em ( string_data e ) )
            ( nurl_eprintln ( string_data em ) )
        }
    }
}

// The MTP file the model `name` (at `path`) opens with, for llm_open —
// a model that has its MTP block apart drafts with it (sidecar.nu: nl_mtp_for).
// `asked`: the command is about its drafts.
@ __nl_mtp_set s name s path b asked → v {
    : ~ String disp ( string_new )
    : ~ b named F
    : String f ( nl_mtp_for name ( string_from path ) `` disp named )
    ( llm_set_mtp_file ( string_data f ) | asked named )
}

// --draft, -1 when it is not given (or no number).
@ __nl_draft_n ArgParser p → i { ^ ?? ( string_to_int ( args_value_or p `draft` `-1` ) ) { T k → k F _ → -1 } }

@ __nl_draft_asked ArgParser p → b { ^ ( dec_k_asked ( __nl_draft_n p ) ) }

@ __nl_print_ids ( Vec i ) ids → v {
    : String m ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        ? > k 0 { ( string_push_char m 32 ) } {}
        ( string_push_int m ( _tk_geti ids k -1 ) )
        = k + k 1
    }
    ( nurl_print ( string_data m ) )
    ( nurl_print `\n` )
}

// ── selftest ────────────────────────────────────────────────────────

: NlCnt {
    i pass
    i fail
}

@ __nl_ck inout NlCnt cn b ok s name → v {
    ? ok { = . cn pass + . cn pass 1 } {
        = . cn fail + . cn fail 1
        ( nurl_print `  FAIL ` )
        ( nurl_print name )
        ( nurl_print `\n` )
    }
}

@ __nl_ids_eq ( Vec i ) got [i exp i n → b {
    ? | != ( vec_len [i] got ) n != . exp length n { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ < k n {
        ? == ( _tk_geti got k -1 ) . exp k {} { = ok F }
        = k + k 1
    }
    ^ ok
}

@ __nl_bytes_is ( Vec u ) got s want → b {
    : ( Slice u ) want_v ( slice_of_str want )
    ? != ( vec_len [u] got ) ( nurl_str_len want ) { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ < k ( vec_len [u] got ) {
        : ~ i gb -1
        ?? ( vec_get [u] got k ) { T x → { = gb # i x } F → {} }
        ? == gb ( slice_byte want_v k ) {} { = ok F }
        = k + k 1
    }
    ^ ok
}

// Synthetic SPM vocabulary: full merge chains for ▁hello / ▁world,
// specials, and the four byte tokens of 😀 (F0 9F 98 80).
//  0 <unk>  1 <s>  2 </s>
//  3 ▁ 4 ▁h 5 ▁he 6 ▁hel 7 ▁hell 8 ▁hello
//  9 ▁w 10 ▁wo 11 ▁wor 12 ▁worl 13 ▁world
//  14 h 15 e 16 l 17 o 18 ll
//  19 <0xF0> 20 <0x9F> 21 <0x98> 22 <0x80>
@ __nl_build_spm s path → b {
    : ~ i ok 1
    ?? ( gw_new 32 ) {
        T w → {
            ( gw_kv_str w `tokenizer.ggml.model` `llama` )
            : ( Vec String ) toks ( vec_new [String] )
            ( vec_push [String] toks ( string_from `<unk>` ) )
            ( vec_push [String] toks ( string_from `<s>` ) )
            ( vec_push [String] toks ( string_from `</s>` ) )
            ( vec_push [String] toks ( string_from `▁` ) )
            ( vec_push [String] toks ( string_from `▁h` ) )
            ( vec_push [String] toks ( string_from `▁he` ) )
            ( vec_push [String] toks ( string_from `▁hel` ) )
            ( vec_push [String] toks ( string_from `▁hell` ) )
            ( vec_push [String] toks ( string_from `▁hello` ) )
            ( vec_push [String] toks ( string_from `▁w` ) )
            ( vec_push [String] toks ( string_from `▁wo` ) )
            ( vec_push [String] toks ( string_from `▁wor` ) )
            ( vec_push [String] toks ( string_from `▁worl` ) )
            ( vec_push [String] toks ( string_from `▁world` ) )
            ( vec_push [String] toks ( string_from `h` ) )
            ( vec_push [String] toks ( string_from `e` ) )
            ( vec_push [String] toks ( string_from `l` ) )
            ( vec_push [String] toks ( string_from `o` ) )
            ( vec_push [String] toks ( string_from `ll` ) )
            ( vec_push [String] toks ( string_from `<0xF0>` ) )
            ( vec_push [String] toks ( string_from `<0x9F>` ) )
            ( vec_push [String] toks ( string_from `<0x98>` ) )
            ( vec_push [String] toks ( string_from `<0x80>` ) )
            ( gw_kv_arr_str w `tokenizer.ggml.tokens` toks )
            : ( Vec f ) sc ( vec_new [f] )
            ( vec_push [f] sc 0.0 ) ( vec_push [f] sc 0.0 ) ( vec_push [f] sc 0.0 )
            ( vec_push [f] sc -10.0 ) ( vec_push [f] sc -6.0 ) ( vec_push [f] sc -5.0 )
            ( vec_push [f] sc -4.0 ) ( vec_push [f] sc -3.0 ) ( vec_push [f] sc -1.0 )
            ( vec_push [f] sc -6.5 ) ( vec_push [f] sc -5.5 ) ( vec_push [f] sc -4.5 )
            ( vec_push [f] sc -3.5 ) ( vec_push [f] sc -2.0 ) ( vec_push [f] sc -20.0 )
            ( vec_push [f] sc -20.0 ) ( vec_push [f] sc -20.0 ) ( vec_push [f] sc -20.0 )
            ( vec_push [f] sc -8.0 ) ( vec_push [f] sc 0.0 ) ( vec_push [f] sc 0.0 )
            ( vec_push [f] sc 0.0 ) ( vec_push [f] sc 0.0 )
            ( gw_kv_arr_f32 w `tokenizer.ggml.scores` sc )
            : ( Vec i ) ty ( vec_new [i] )
            ( vec_push [i] ty 2 ) ( vec_push [i] ty 3 ) ( vec_push [i] ty 3 )
            : ~ i k 3
            ~ < k 19 {
                ( vec_push [i] ty 1 )
                = k + k 1
            }
            ( vec_push [i] ty 6 ) ( vec_push [i] ty 6 ) ( vec_push [i] ty 6 ) ( vec_push [i] ty 6 )
            ( gw_kv_arr_i32 w `tokenizer.ggml.token_type` ty )
            ( gw_kv_u32 w `tokenizer.ggml.bos_token_id` 1 )
            ( gw_kv_u32 w `tokenizer.ggml.eos_token_id` 2 )
            ( gw_kv_u32 w `tokenizer.ggml.unknown_token_id` 0 )
            ( gw_kv_bool w `tokenizer.ggml.add_bos_token` T )
            : !v String wr ( gw_write w path )
            ?? wr { T _ → {} F e → { = ok 0 } }
        }
        F e → {
            = ok 0
        }
    }
    ^ != ok 0
}

// Synthetic byte-level BPE vocabulary. Singles are GPT-2-remapped
// bytes (space → Ġ U+0120): 0..4 h e l o Ġ, then the merge products.
//  0 h 1 e 2 l 3 o 4 Ġ 5 he 6 hel 7 hell 8 hello 9 Ġhello 10 <|end|>
@ __nl_build_bpe s path → b {
    : ~ i ok 1
    ?? ( gw_new 32 ) {
        T w → {
            ( gw_kv_str w `tokenizer.ggml.model` `gpt2` )
            : ( Vec String ) toks ( vec_new [String] )
            ( vec_push [String] toks ( string_from `h` ) )
            ( vec_push [String] toks ( string_from `e` ) )
            ( vec_push [String] toks ( string_from `l` ) )
            ( vec_push [String] toks ( string_from `o` ) )
            ( vec_push [String] toks ( utf8_encode_cp 288 ) )
            ( vec_push [String] toks ( string_from `he` ) )
            ( vec_push [String] toks ( string_from `hel` ) )
            ( vec_push [String] toks ( string_from `hell` ) )
            ( vec_push [String] toks ( string_from `hello` ) )
            : String gh ( utf8_encode_cp 288 )
            ( string_push_str gh `hello` )
            ( vec_push [String] toks gh )
            ( vec_push [String] toks ( string_from `<|end|>` ) )
            // a control token that is a reasoning tag (Qwen4's)
            ( vec_push [String] toks ( string_from `</think>` ) )
            ( gw_kv_arr_str w `tokenizer.ggml.tokens` toks )
            : ( Vec i ) ty ( vec_new [i] )
            : ~ i k 0
            ~ < k 10 {
                ( vec_push [i] ty 1 )
                = k + k 1
            }
            ( vec_push [i] ty 3 )
            ( vec_push [i] ty 3 )
            ( gw_kv_arr_i32 w `tokenizer.ggml.token_type` ty )
            : ( Vec String ) mg ( vec_new [String] )
            ( vec_push [String] mg ( string_from `h e` ) )
            ( vec_push [String] mg ( string_from `he l` ) )
            ( vec_push [String] mg ( string_from `hel l` ) )
            ( vec_push [String] mg ( string_from `hell o` ) )
            : String m5 ( utf8_encode_cp 288 )
            ( string_push_str m5 ` hello` )
            ( vec_push [String] mg m5 )
            ( gw_kv_arr_str w `tokenizer.ggml.merges` mg )
            ( gw_kv_u32 w `tokenizer.ggml.eos_token_id` 10 )
            : !v String wr ( gw_write w path )
            ?? wr { T _ → {} F e → { = ok 0 } }
        }
        F e → {
            = ok 0
        }
    }
    ^ != ok 0
}

@ __nl_selftest → i {
    : ~ NlCnt cn @ NlCnt { 0 0 }
    : !String IoErr tf ( fs_tempfile `/tmp` `nurllama-selftest.` )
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

    // ── SPM ──
    ( __nl_ck cn ( __nl_build_spm ( string_data path ) ) `SPM: synthetic vocab written` )
    ?? ( gguf_open ( string_data path ) ) {
        T g → {
            ?? ( tok_new g ) {
                T t → {
                    ( __nl_ck cn == ( tok_n_vocab t ) 23 `SPM: vocab size` )
                    ( __nl_ck cn & == ( tok_bos t ) 1 == ( tok_eos t ) 2 `SPM: special ids` )

                    : ( Vec i ) e1 ( tok_encode t `hello` T )
                    : x1 [i | 1 8]
                    ( __nl_ck cn ( __nl_ids_eq e1 x1 2 ) `SPM: 'hello' → merge chain to ▁hello` )

                    : ( Vec i ) e2 ( tok_encode t `hello world` T )
                    : x2 [i | 1 8 13]
                    ( __nl_ck cn ( __nl_ids_eq e2 x2 3 ) `SPM: two words` )

                    : ( Vec i ) e3 ( tok_encode t `hell` T )
                    : x3 [i | 1 7]
                    ( __nl_ck cn ( __nl_ids_eq e3 x3 2 ) `SPM: prefix piece wins` )

                    // 😀 = F0 9F 98 80 → the four BYTE tokens
                    : ( Vec i ) e4 ( tok_encode t `😀` T )
                    : x4 [i | 1 3 19 20 21 22]
                    ( __nl_ck cn ( __nl_ids_eq e4 x4 6 ) `SPM: byte fallback (emoji)` )

                    // 'z' has no piece and no byte token → UNK
                    : ( Vec i ) e5 ( tok_encode t `z` T )
                    : x5 [i | 1 3 0]
                    ( __nl_ck cn ( __nl_ids_eq e5 x5 3 ) `SPM: unknown char → UNK` )

                    : ( Vec i ) e6 ( tok_encode t `` T )
                    : x6 [i | 1]
                    ( __nl_ck cn ( __nl_ids_eq e6 x6 1 ) `SPM: empty text → just BOS` )

                    // decode: control tokens vanish, ▁ → space, bytes rejoin
                    : ( Vec i ) e7 ( tok_encode t `hello world` T )
                    : ( Vec u ) d7 ( tok_decode t e7 )
                    ( __nl_ck cn ( __nl_bytes_is d7 ` hello world` ) `SPM: decode round-trip` )
                    : ( Vec i ) e8 ( tok_encode t `😀` T )
                    : ( Vec u ) d8 ( tok_decode t e8 )
                    ( __nl_ck cn ( __nl_bytes_is d8 ` 😀` ) `SPM: byte tokens decode to the emoji` )
                }
                F e → {
                    ( __nl_ck cn F `SPM: tok_new` )
                }
            }
        }
        F e → {
            ( __nl_ck cn F `SPM: gguf_open` )
        }
    }

    // ── BPE ──
    ( __nl_ck cn ( __nl_build_bpe ( string_data path ) ) `BPE: synthetic vocab written` )
    ?? ( gguf_open ( string_data path ) ) {
        T g → {
            ?? ( tok_new g ) {
                T t → {
                    ( __nl_ck cn == ( tok_n_vocab t ) 12 `BPE: vocab size` )

                    // "hello hello" → [hello, Ġhello]; gpt2 adds no BOS
                    : ( Vec i ) e1 ( tok_encode t `hello hello` T )
                    : x1 [i | 8 9]
                    ( __nl_ck cn ( __nl_ids_eq e1 x1 2 ) `BPE: merge ranks + space glue` )

                    // partial merges only: "hell" stops at rank-3 product
                    : ( Vec i ) e2 ( tok_encode t `hell` T )
                    : x2 [i | 7]
                    ( __nl_ck cn ( __nl_ids_eq e2 x2 1 ) `BPE: partial merge chain` )

                    // 'ol' has no merge → two singles
                    : ( Vec i ) e3 ( tok_encode t `ol` T )
                    : x3 [i | 3 2]
                    ( __nl_ck cn ( __nl_ids_eq e3 x3 2 ) `BPE: unmergeable pair stays split` )

                    : ( Vec i ) e4 ( tok_encode t `hello hello` T )
                    : ( Vec u ) d4 ( tok_decode t e4 )
                    ( __nl_ck cn ( __nl_bytes_is d4 `hello hello` ) `BPE: decode inverts the byte remap` )

                    // a control token decodes to nothing, but a reasoning or
                    // call tag stays text for the reasoning split and the
                    // call parser
                    : ( Vec i ) e5 ( tok_encode t `hello</think><|end|>` T )
                    : x5 [i | 8 11 10]
                    ( __nl_ck cn ( __nl_ids_eq e5 x5 3 ) `BPE: control tokens encode as one token each` )
                    : ( Vec u ) d5 ( tok_decode t e5 )
                    ( __nl_ck cn ( __nl_bytes_is d5 `hello</think>` ) `BPE: a control </think> decodes as its text, <|end|> as nothing` )
                }
                F e → {
                    ( __nl_ck cn F `BPE: tok_new` )
                }
            }
        }
        F e → {
            ( __nl_ck cn F `BPE: gguf_open` )
        }
    }

    // ── chat-template style detection from real GGUF metadata ──
    // Writes a model file carrying tokenizer.chat_template and reads the
    // style back through the same path a downloaded model takes.
    : ~ i si 0
    ~ < si 10 {
        : ~ s tpl ``
        : ~ i want CHAT_PLAIN
        ? == si 0 {
            = tpl `{% for m in messages %}<|im_start|>{{ m.role }}\n{{ m.content }}<|im_end|>{% endfor %}`
            = want CHAT_CHATML
        } {}
        ? == si 1 {
            = tpl `{% for m in messages %}<|start_header_id|>{{ m.role }}<|end_header_id|>{{ m.content }}<|eot_id|>{% endfor %}`
            = want CHAT_LLAMA3
        } {}
        ? == si 2 {
            = tpl `{% for m in messages %}[INST] {{ m.content }} [/INST]{% endfor %}`
            = want CHAT_LLAMA2
        } {}
        ? == si 3 {
            = tpl `{% for m in messages %}<start_of_turn>{{ m.role }}\n{{ m.content }}<end_of_turn>\n{% endfor %}`
            = want CHAT_GEMMA
        } {}
        ? == si 4 {
            = tpl `{% for m in messages %}<|{{ m.role }}|>\n{{ m.content }}<|end|>\n{% endfor %}<|assistant|>\n`
            = want CHAT_PHI3
        } {}
        ? == si 5 {
            = tpl `{% for m in messages %}<|im_start|>{{ m.role }}\n{{ m.content }}<|im_end|>{% endfor %}{%- if enable_thinking is defined and enable_thinking is true %}<think>{% endif %}`
            = want CHAT_CHATML_NT
        } {}
        // gemma4 spells its turns <|turn>…<turn|> (and may mention
        // <start_of_turn> too): not gemma's dialect
        ? == si 6 {
            = tpl `{{ bos_token }}{% for m in messages %}<|turn>{{ m.role }}\n{{ m.content }}<turn|>\n{% endfor %}{# not <start_of_turn> #}`
            = want CHAT_GEMMA4
        } {}
        // Qwen4: ChatML whose system turn states the reasoning effort
        ? == si 8 {
            = tpl `{{- '<|im_start|>system\n' + 'Reasoning effort is set to ' + effort + '.' -}}{% for m in messages %}<|im_start|>{{ m.role }}\n{{ m.content }}<|im_end|>{% endfor %}`
            = want CHAT_QWEN4
        } {}
        // Mistral's reasoning models: llama2's turn tags, a template of its own
        ? == si 9 {
            = tpl `{{ '[MODEL_SETTINGS]' + (settings | tojson) + '[/MODEL_SETTINGS]' }}{% for m in messages %}[INST]{{ m.content }}[/INST]{% endfor %}`
            = want CHAT_MISTRAL
        } {}
        // si == 7: no template at all → PLAIN
        ?? ( gw_new 32 ) {
            T w → {
                ( gw_kv_str w `general.architecture` `llama` )
                ? > ( nurl_str_len tpl ) 0 { ( gw_kv_str w `tokenizer.chat_template` tpl ) } {}
                : !v String wr ( gw_write w ( string_data path ) )
            }
            F _e → {}
        }
        : ~ i got -1
        ?? ( gguf_open ( string_data path ) ) {
            T gg → {
                = got ( chat_style_of gg )
            }
            F _e → {}
        }
        ( __nl_ck cn == got want `chat style detected from the model's own metadata` )
        = si + si 1
    }

    ( file_delete ( string_data path ) )
    : String m ( string_from `selftest: ` )
    ( string_push_int m . cn pass )
    ( string_push_str m ` passed, ` )
    ( string_push_int m . cn fail )
    ( string_push_str m ` failed` )
    ( nurl_print ( string_data m ) )
    ( nurl_print `\n` )
    ^ ? > . cn fail 0 1 0
}

// ── CLI ─────────────────────────────────────────────────────────────

// Interactive chat: the model's own template (from its GGUF metadata)
// renders the running message list each turn; generated pieces stream
// to stdout as they decode. Ctrl-C / Ctrl-D (or /exit) ends it.
@ __nl_chat s path ArgParser p → i {
    : ~ i style CHAT_PLAIN
    ?? ( model_meta path ) {
        T gg → {
            = style ( chat_style_of gg )
        }
        F _e → {}
    }
    : String __w ( args_value_or p `weights` `` )
    ?? ( llm_open_st path ( string_data __w ) 0 ) {
        F e → { ^ ( __nl_err e ) }
        T m → {
            : Tok t ( Tok_share ( llm_tok m ) )
            : String stmp ( args_value_or p `temp` `0.8` )
            : ~ f temp 0.8
            ?? ( string_to_float stmp ) { T v2 → { = temp v2 } F → {} }
            : String snp ( args_value_or p `n-predict` `256` )
            : ~ i npredict 256
            ?? ( string_to_int snp ) { T v2 → { = npredict v2 } F _ → {} }
            : String stk ( args_value_or p `topk` `40` )
            : ~ i topk 40
            ?? ( string_to_int stk ) { T v2 → { = topk v2 } F _ → {} }
            : String stp ( args_value_or p `topp` `0.95` )
            : ~ f topp 0.95
            ?? ( string_to_float stp ) { T v2 → { = topp v2 } F → {} }
            : String ssd ( args_value_or p `seed` `42` )
            : ~ i seed 42
            ?? ( string_to_int ssd ) { T v2 → { = seed v2 } F _ → {} }
            : Rng rng ( rng_seed seed )
            : i rdraft ?? ( string_to_int ( args_value_or p `draft` `-1` ) ) { T v2 → v2 F _ → -1 }
            : i dk ? < rdraft 0 ( dec_k_for m ) rdraft

            ? == style CHAT_PLAIN {
                ( nurl_eprintln `note: this model ships no chat template — completing text, not chatting` )
            } {}
            ( nurl_print `chat ready — /exit to quit\n` )
            : ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
            : ( Vec String ) hist ( vec_new [String] )
            : ~ b running T
            ~ running {
                ?? ( term_read_line `> ` hist ) {
                    F → { = running F }
                    T line → {
                        : s lraw ( string_data line )
                        ? | ( nurl_str_eq lraw `/exit` ) ( nurl_str_eq lraw `/quit` ) {
                            = running F
                        } {
                            ? == 0 ( nurl_str_len lraw ) {} {
                                ( vec_push [ChatMsg] msgs ( chat_msg `user` lraw ) )
                                ( vec_push [String] hist ( string_from lraw ) )
                                : String prompt ( chat_render style msgs )
                                : ( Vec i ) ids ( tok_encode t ( string_data prompt ) T )
                                : i nprompt ( vec_len [i] ids )
                                ? > nprompt ( llm_n_ctx m ) {
                                    ( nurl_eprintln `nurllama: conversation is longer than the context — /exit and restart` )
                                    = running F
                                } {
                                    // (the MTP block drafts, as run's: the
                                    // prompt's states filled for it)
                                    ( llm_mtp_fill m > dk 0 )
                                    ( llm_prefill m ids )
                                    : String reply ( string_new )
                                    : ~ ChatFlow flow ( chat_flow style prompt )
                                    : ~ Dec dc ( dec_new ( Llm_share m ) nprompt ( Rng_share rng ) temp topk topp dk )
                                    ( dec_set_asked dc ( __nl_draft_n p ) )
                                    : ~ i produced 0
                                    : ~ b stop F
                                    ~ & & < produced npredict < + nprompt produced ( llm_n_ctx m ) ! stop {
                                        : i nt ( dec_next dc )
                                        ? ( llm_is_eog m nt ) { = stop T } {
                                            : ( Vec u ) pb ( tok_piece t nt )
                                            : String piece ( chat_flow_take flow ( bytes_to_str pb ) ( tok_piece_str t nt ) )
                                            ? ( chat_stop_matches style ( string_data piece ) ) { = stop T } {
                                                ( nurl_print ( string_data piece ) )
                                                ( flush )
                                                ( string_push_str reply ( string_data piece ) )
                                                = produced + produced 1
                                            }
                                        }
                                    }
                                    ( nurl_print `\n` )
                                    // (Muse Glimmer's reasoning goes back as such)
                                    ? == style CHAT_MUSE {
                                        : Parts rp ( _api_parts reply T F style )
                                        ( vec_push [ChatMsg] msgs ( chat_msg_r `assistant` ( string_data . rp answer ) ( string_data . rp reasoning ) ) )
                                    } { ( vec_push [ChatMsg] msgs ( chat_msg `assistant` ( string_data reply ) ) ) }
                                }
                            }
                        }
                    }
                }
            }
            ^ 0
        }
    }
}

@ main → i {
    : ArgParser p ( args_new `nurllama` `Run language models locally — phase 2: the GGUF-vocabulary tokenizer.` )
    ( args_flag p `help` 104 `show this help` )
    ( args_flag p `yes` 121 `start: reuse the existing config without asking` )
    ( args_flag p `version` 0 `print the version` )
    ( args_flag p `no-special` 0 `tokenize: do not add BOS/EOS` )
    ( args_opt p `weights` 0 `PATH` `run/serve: a safetensors file or a directory of shards — for a GGUF, the weights used instead of its own tensors (the GGUF still supplies the hyperparameters and the tokenizer); for a checkpoint directory, more of its shards (an expert bank kept in a directory of its own). Under serve, every model the server opens uses these weights — serve one model when using it` )
    ( args_opt p `out` 0 `FILE` `finetune: adapter output (default adapters.safetensors)` )
    ( args_opt p `merged` 0 `FILE` `finetune: also write the merged full-model safetensors here` )
    ( args_opt p `steps` 0 `N` `finetune: Adam steps (default 200)` )
    ( args_opt p `lr` 0 `F` `finetune: learning rate (default 0.002)` )
    ( args_opt p `rank` 0 `N` `finetune: LoRA rank (default 8)` )
    ( args_opt p `alpha` 0 `F` `finetune: LoRA alpha (default 16)` )
    ( args_opt p `seq` 0 `N` `finetune: training window in tokens (default 64)` )
    ( args_opt p `seed` 0 `N` `finetune: adapter init seed (default 42)` )
    ( args_flag p `f32` 0 `finetune: run the device replay in float32 (half VRAM; float32 precision, not bit-exact to f64)` )
    ( args_flag p `mixed` 0 `finetune: mixed precision — f32 storage, f64 accumulation (half VRAM, near-f64 accuracy; preferred over --f32 at scale)` )
    ( args_flag p `stream` 0 `finetune: stream the frozen base weights onto the device one tensor at a time — host RAM holds one weight instead of the whole model (needed above ~1B params; identical loss, see tests/finetune_stream_test.nu)` )
    ( args_opt p `checkpoint` 0 `FILE` `finetune: write resumable training state here (adapters + Adam moments + step) every --save-every steps and at the end` )
    ( args_opt p `save-every` 0 `N` `finetune: checkpoint interval in steps (default 200)` )
    ( args_flag p `resume` 0 `finetune: continue from --checkpoint if it holds a matching run; start fresh when the file is absent` )
    ( args_opt p `window-stride` 0 `N` `finetune: step k trains window (k·N) mod nwin. 1 = sequential (default; a short run reads only the corpus head), 0 = auto — a golden-ratio stride coprime with nwin, so even a short run samples the whole corpus evenly` )
    ( args_flag p `merge-only` 0 `finetune: skip training — read the adapters file (--out) and write the merged model (--merged). Works with any saved adapters; also the low-memory recovery path when the in-training merge OOMs` )
    ( args_opt p `n-predict` 110 `N` `run: max tokens to generate (default 64)` )
    ( args_opt p `temp` 0 `F` `run: temperature; 0 = greedy (default 0.8)` )
    ( args_opt p `topk` 0 `N` `run: top-k filter (default 40; 0 = off)` )
    ( args_opt p `draft` 0 `K` `run/spec/chat: tokens the MTP block drafts a step (default 3, 1 for a MoE block; NURLLAMA_DRAFT; 0 off)` )
    ( args_opt p `mtp` 0 `FILE` `run/serve/spec/bench/chat: the MTP file a qwen4exp or nemochonk model drafts with (its repository's mtp-*.gguf) — default: the one beside the model or pulled with it; off: none` )
    ( args_opt p `topp` 0 `F` `run: top-p nucleus (default 0.95; 1 = off)` )
    ( args_opt p `seed` 0 `N` `run: RNG seed (default 42)` )
    ( args_opt p `ctx` 0 `N` `run/serve/bench: context positions (default 4096; max = as large as the device holds, up to the model's own)` )
    ( args_opt p `gpus` 0 `LIST` `run/serve/bench/chat: the CUDA devices to use — auto (default: the best one, and the others too when the model does not fit on it alone), one number, or a list (0,1) to split the model's layers across` )
    ( args_opt p `split` 0 `W,W` `run/serve/bench/chat: how the layers divide across --gpus, one share a device (3,1); default: as many as each device's free memory holds, in order` )
    ( args_opt p `name` 0 `NAME` `pull: store under this name` )
    ( args_opt p `type` 0 `T` `convert: output tensor type — q8_0 (default), f16, bf16, f32` )
    ( args_opt p `block` 0 `N` `diffusion run: block length (default 32)` )
    ( args_opt p `threshold` 0 `F` `diffusion run: mask-commit confidence (default 0.7)` )
    ( args_opt p `edit-threshold` 0 `F` `diffusion run: editing confidence (default 0.5)` )
    ( args_opt p `post-steps` 0 `N` `diffusion run: refinement passes after all masks resolve (default 16)` )
    ( args_opt p `host` 0 `ADDR` `serve: bind address (default 127.0.0.1)` )
    ( args_opt p `port` 0 `N` `serve: port (default 11434, ollama's)` )
    ( args_opt p `model` 0 `MODEL` `serve: the default model (same as the positional: serve MODEL) — the web UI chats with it, and an /api request that names no model falls back to it` )
    ? ( args_parse_argv p ) {} {
        ( nurl_eprintln ( args_error p ) )
        ^ 2
    }
    ? ( args_present p `help` ) {
        : String u ( args_usage p )
        ( nurl_print ( string_data u ) )
        ( nurl_print `\ncommands:\n  start [-y]                                interactive setup wizard + web chat server\n  pull <hf.co/ORG/REPO/FILE.gguf | url> [--name N] · list · rm <name> · verify <name>\n  serve [model] [--host H] [--port N] [--weights FILE] · chat <model|name>\n  run <model|name> <prompt> [-n N] [--temp F] [--topk N] [--topp F] [--seed N]\n  logits <model> <prompt> · tokenize <model> <text>\n  detok <model> <id> [id …] · vocab <model> [n] · selftest\n  convert <hf-dir> <out.gguf> [--type q8_0|f16|bf16|f32]\n` )
        ^ 0
    } {}
    ? ( args_present p `version` ) {
        ( nurl_print `nurllama ` ) ( nurl_print ( pkg_version ) ) ( nurl_print `\n` )
        ^ 0
    } {}
    ? ( args_present p `gpus` ) { ( llm_set_gpus ( string_data ( args_value_or p `gpus` `` ) ) ) } {}
    ? ( args_present p `split` ) { ( llm_set_split ( string_data ( args_value_or p `split` `` ) ) ) } {}
    ? ( args_present p `mtp` ) { ( nl_set_mtp ( string_data ( args_value_or p `mtp` `` ) ) ) } {}
    ? < ( args_positional_count p ) 1 {
        ( nurl_eprintln `usage: nurllama <tokenize|detok|vocab|selftest> … (nurllama --help)` )
        ^ 2
    } {}
    : ( Vec String ) pos ( args_positionals p )
    : ~ s cmd ``
    ?? ( vec_get [String] pos 0 ) {
        T c → { = cmd ( string_data c ) }
        F → {}
    }

    ? ( nurl_str_eq cmd `selftest` ) {
        : i rc ( __nl_selftest )
        ^ rc
    } {}

    ? ( nurl_str_eq cmd `list` ) {
        : String root ( nl_store_root )
        ( nl_store_list root )
        ^ 0
    } {}

    // Debug tap: render the three-message fixture through one dialect —
    // gives the template renderers a unit test with no model needed.
    // `think-split OPEN STOP PIECE…` (hidden, for the tests): feed the
    // pieces, as tokens' text, through the APIs' reply parser — OPEN 1 when
    // the prompt left the reply inside <think>, STOP one stop sequence (``
    // for none); OPEN `gemma4:1` / `gemma4:0` reads gemma4's thought
    // channel instead of <think> — and print, one JSON line each, what a stream sends
    // (["R", reasoning piece] / ["C", answer piece]) and then what one
    // non-streamed reply gives (["END", has reasoning, reasoning, answer,
    // stopped]).
    // `tool-parse TOOLS.json TEXT [mistral|muse [NAME]]`: a reply's text through the OpenAI
    // tools parser (chat_parse_tools) — printed as {content, calls:[[name,
    // arguments]…]}; TOOLS.json the request's tools array (for the
    // parameters' schema types), NAME the function its caller chose (+: any it offered).
    ? ( nurl_str_eq cmd `tool-parse` ) {
        : ~ Json tools ( json_arr_new )
        ?? ( vec_get [String] pos 1 ) {
            T tf → {
                // (a named file that is not a tools array is an error: a
                // schema-free parse would read "42" as a number; `[]` is none)
                ?? ( read_file ( string_data tf ) ) {
                    T t → {
                        ?? ( json_parse ( string_data t ) ) {
                            T j → { ? ( json_is_arr j ) { = tools j } { ^ ( __nl_err ( string_from `nurllama: the tools file is not a JSON array` ) ) } }
                            F _ → { ^ ( __nl_err ( string_from `nurllama: the tools file is not JSON` ) ) }
                        }
                    }
                    F _ → { ^ ( __nl_err ( string_from `nurllama: cannot read the tools file` ) ) }
                }
            }
            F → {}
        }
        : String text ?? ( vec_get [String] pos 2 ) { T c → ( string_clone c ) F → ( string_new ) }
        : String pdial ?? ( vec_get [String] pos 3 ) { T c → ( string_clone c ) F → ( string_new ) }
        : i pstyle ? != 0 ( nurl_str_eq ( string_data pdial ) `mistral` ) CHAT_MISTRAL ? != 0 ( nurl_str_eq ( string_data pdial ) `muse` ) CHAT_MUSE CHAT_CHATML
        : ~ ToolParse tp ( chat_parse_tools pstyle text tools )
        : ~ String only ?? ( vec_get [String] pos 4 ) { T c → ( string_clone c ) F → ( string_new ) }
        ? ( string_eq_raw only `+` ) { = tp ( chat_calls_offered tp tools ) = only ( string_new ) } {}
        : ( Vec ToolCall ) asked ( chat_calls_asked . tp calls ( string_data only ) T )
        : Json o ( json_obj_new )
        : b _1 ( json_obj_set o `content` ( json_str_lit ( string_data . tp content ) ) )
        : Json arr ( json_arr_new )
        : ~ i k 0
        ~ < k ( vec_len [ToolCall] asked ) {
            : ToolCall tc ( vec_at [ToolCall] asked k )
            : Json one ( json_arr_new )
            : b _2 ( json_arr_push one ( json_str_lit ( string_data . tc name ) ) )
            : b _3 ( json_arr_push one ( json_str_lit ( string_data . tc args ) ) )
            : b _4 ( json_arr_push arr one )
            = k + k 1
        }
        : b _5 ( json_obj_set o `calls` arr )
        ( nurl_println ( string_data ( json_stringify o ) ) )
        ^ 0
    } {}

    // `chat-flow PIECE …`: a muse reply's tokens, one an argument (<|…|> a
    // control token, whose bytes are none), as the APIs read them.
    ? ( nurl_str_eq cmd `chat-flow` ) {
        : ~ ChatFlow fl ( chat_flow CHAT_MUSE ( string_from `<|start|>assistant` ) )
        : ~ i k 1
        ~ < k ( vec_len [String] pos ) {
            : String w ( string_clone ( vec_at [String] pos k ) )
            : b ctl & ( string_starts_with w `<|` ) ( string_ends_with w `|>` )
            ( nurl_print ( string_data ( chat_flow_take fl ? ctl ( string_new ) ( string_clone w ) ( string_data w ) ) ) )
            = k + k 1
        }
        ( nurl_print `\n` )
        ^ 0
    } {}

    ? ( nurl_str_eq cmd `think-split` ) {
        : String oarg ?? ( vec_get [String] pos 1 ) { T c → ( string_clone c ) F → ( string_new ) }
        : b g4 ( string_starts_with oarg `gemma4:` )
        : i tstyle ? g4 CHAT_GEMMA4 CHAT_CHATML
        : String obit ? g4 ( string_substr oarg 7 - ( string_len oarg ) 7 ) oarg
        : b open != 0 ( nurl_str_eq ( string_data obit ) `1` )
        : ( Vec String ) stops ( vec_new [String] )
        ?? ( vec_get [String] pos 2 ) { T c → { ? > ( string_len c ) 0 { ( vec_push [String] stops ( string_clone c ) ) } {} } F → {} }
        : ~ String full ( string_new )
        : ~ i rsent -1
        : ~ i csent -1
        : ~ CutScan scan ( _cut_scan_new )
        : ~ b ended F
        : ~ i k 3
        ~ & ! ended < k ( vec_len [String] pos ) {
            = ended ( _api_take full ( string_data ( vec_at [String] pos k ) ) T open tstyle stops scan )
            : Ready r ( _api_ready full T open tstyle stops ended rsent csent scan )
            ( __nl_ts_event `R` full . r rfrom . r rupto )
            ( __nl_ts_event `C` full . r cfrom . r cupto )
            = k + k 1
        }
        : Ready r2 ( _api_ready full T open tstyle stops T rsent csent scan )
        ( __nl_ts_event `R` full . r2 rfrom . r2 rupto )
        ( __nl_ts_event `C` full . r2 cfrom . r2 cupto )
        : Parts pt ( _api_parts full T open tstyle )
        : Json e ( json_arr_new )
        : b _1 ( json_arr_push e ( json_str_lit `END` ) )
        : b _2 ( json_arr_push e ( json_bool . pt has ) )
        : b _3 ( json_arr_push e ( json_str_lit ( string_data . pt reasoning ) ) )
        : b _4 ( json_arr_push e ( json_str_lit ( string_data . pt answer ) ) )
        : b _5 ( json_arr_push e ( json_bool ended ) )
        ( nurl_println ( string_data ( json_stringify e ) ) )
        ^ 0
    } {}

    // `vision-embed MMPROJ IMAGE OUT`: an image through a vision tower alone
    // — its token rows (f32) into OUT, the token grid on stdout (the tower
    // checked against a reference: tests/vision_test.sh)
    ? ( nurl_str_eq cmd `vision-embed` ) {
        ? < ( vec_len [String] pos ) 4 { ( nurl_eprintln `usage: nurllama vision-embed <mmproj.gguf> <image> <out.f32>` ) ^ 2 } {}
        : GpuKit kit ( gk_open_best )
        : b warp ( nurl_str_eq ( gk_backend kit ) `cuda` )
        // (as under a model: the host goes on while kernels run)
        ( gk_async kit T )
        ?? ( vis_open kit warp ( string_data ( vec_at [String] pos 1 ) ) ) {
            T v → {
                ?? ( image_load ( string_data ( vec_at [String] pos 2 ) ) ) {
                    T im → {
                        : i t0 ( monotonic_ns )
                        ?? ( vis_encode v im ( vec_new [GkBuf] ) ) {
                            T o → {
                                : i ms / - ( monotonic_ns ) t0 1000000
                                : !v IoErr wr ( write_file_bytes ( string_data ( vec_at [String] pos 3 ) ) . o rows )
                                ?? wr { T _x → {} F _e → { ( nurl_eprintln `cannot write the output file` ) ^ 1 } }
                                : String m ( string_from `` )
                                ( string_push_int m . o nx ) ( string_push_str m ` ` ) ( string_push_int m . o ny )
                                ( string_push_str m ` ` ) ( string_push_int m ms ) ( string_push_str m ` ms, ` )
                                ( string_push_int m / . v dev_bytes 1048576 ) ( string_push_str m ` MiB of weights` )
                                ( nurl_println ( string_data m ) )
                                ^ 0
                            }
                            F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
                        }
                    }
                    F → { ( nurl_eprint `cannot read the image: ` ) ( nurl_eprintln ( image_error ) ) ^ 1 }
                }
            }
            F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        }
    } {}

    ? ( nurl_str_eq cmd `chat-template` ) {
        : ~ s which `plain`
        ?? ( vec_get [String] pos 1 ) {
            T c → { = which ( string_data c ) }
            F → {}
        }
        : ~ i style CHAT_PLAIN
        : ~ i tfmt TOOLS_JSON
        : ~ b tekken F  // an image is Mistral's [IMG] (a model's: by its vocabulary, as the API has it)
        ? ( nurl_str_eq which `chatml` ) { = style CHAT_CHATML } {}
        // ChatML with Qwen3.5/3.8's XML function calls
        ? ( nurl_str_eq which `chatml-xml` ) { = style CHAT_CHATML = tfmt TOOLS_XML } {}
        ? ( nurl_str_eq which `llama3` ) { = style CHAT_LLAMA3 } {}
        ? ( nurl_str_eq which `llama2` ) { = style CHAT_LLAMA2 } {}
        ? ( nurl_str_eq which `gemma` ) { = style CHAT_GEMMA } {}
        ? ( nurl_str_eq which `gemma4` ) { = style CHAT_GEMMA4 } {}
        ? ( nurl_str_eq which `phi3` ) { = style CHAT_PHI3 } {}
        ? ( nurl_str_eq which `glm5` ) { = style CHAT_GLM5 } {}
        ? ( nurl_str_eq which `glm53` ) { = style CHAT_GLM53 } {}
        ? ( nurl_str_eq which `qwen4` ) { = style CHAT_QWEN4 = tfmt TOOLS_XML } {}
        ? ( nurl_str_eq which `mistral` ) { = style CHAT_MISTRAL = tfmt TOOLS_MISTRAL } {}
        ? ( nurl_str_eq which `muse` ) { = style CHAT_MUSE = tfmt TOOLS_ATEM } {}
        ? ( nurl_str_eq which `nemotron` ) { = style CHAT_NEMO = tfmt TOOLS_XML } {}
        // a model (a GGUF file or a checkpoint directory): the style its
        // own template selects
        ? | != 0 ( nurl_str_ends which `.gguf` ) ( hf_is_checkpoint which ) {
            ?? ( model_meta which ) {
                T gg → { = style ( chat_style_of gg ) = tfmt ( chat_tool_fmt_of gg ) = tekken ( __nl_tekken gg ) }
                F e → { ^ ( __nl_err e ) }
            }
        } { = tekken == style CHAT_MISTRAL }
        : ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
        // `chat-template STYLE|MODEL [MESSAGES.json]`: the messages of an
        // OpenAI-style [{"role":…,"content":…}] file — or of a request body
        // {"messages": […], "reasoning_effort": …, "chat_template_kwargs": …},
        // whose template switches apply too, and its tools / tool_choice and
        // the messages' tool_calls — or a fixed pair. The prompt is printed
        // as it is (with a forced call's prefill), with no newline added.
        ?? ( vec_get [String] pos 2 ) {
            T mf → {
                : ~ ChatOpts opts ( chat_opts_none )
                = . opts tfmt tfmt
                : ~ String txt ( string_new )
                ?? ( read_file ( string_data mf ) ) {
                    T t → { = txt t }
                    F _ → { ^ ( __nl_err ( string_from `nurllama: cannot read the messages file` ) ) }
                }
                ?? ( json_parse ( string_data txt ) ) {
                    T body → {
                        : ~ Json arr ( json_arr_new )
                        ? ( json_is_arr body ) { = arr ( json_clone body ) } {
                            ( _api_chat_opts body opts )
                            : ~ Json tools ( json_arr_new )
                            : ~ String force ( string_new )
                            : String terr ( _oai_tools body tools force )
                            ? > ( string_len terr ) 0 { ^ ( __nl_err terr ) } {}
                            = . opts tools tools
                            = . opts force force
                            ?? ( json_obj_get body `messages` ) { T ms → { = arr ( json_clone ms ) } F → {} }
                        }
                        : ~ i k 0
                        ~ < k ( json_arr_len arr ) {
                            ?? ( json_arr_get arr k ) {
                                T mo → {
                                    : ~ String role ( __nl_jstr mo `role` `user` )
                                    // (the server's own spellings: developer is system, a
                                    // legacy function result a tool turn)
                                    = role ( _api_role_name role )
                                    : String content ( __nl_content mo )
                                    : ~ ChatMsg cm ( _api_chat_msg ( string_data role ) content mo `reasoning_content` )
                                    : String ce ( _oai_msg_calls mo cm )
                                    ? > ( string_len ce ) 0 { ^ ( __nl_err ce ) } {}
                                    ( vec_push [ChatMsg] msgs cm )
                                }
                                F → {}
                            }
                            = k + k 1
                        }
                    }
                    F _ → { ^ ( __nl_err ( string_from `nurllama: the messages file is not JSON` ) ) }
                }
                : ChatSpelled sp ( chat_spell_images tekken ( chat_render_marked style msgs opts ) )
                : ~ String out2 ( string_clone . sp text )
                : String pf ( chat_tool_prefill opts out2 )
                ( string_push_str out2 ( string_data pf ) )
                ( nurl_print ( string_data out2 ) )
                ^ 0
            }
            F → {}
        }
        ( vec_push [ChatMsg] msgs ( chat_msg `system` `be brief` ) )
        ( vec_push [ChatMsg] msgs ( chat_msg `user` `hi` ) )
        : String out ( chat_render style msgs )
        ( nurl_print ( string_data out ) )
        ( nurl_print `\n` )
        ^ 0
    } {}

    ? ( nurl_str_eq cmd `start` ) {
        : i rc ( nurllama_start p )
        ^ rc
    } {}

    ? ( nurl_str_eq cmd `serve` ) {
        : String root ( nl_store_root )
        : String host ( args_value_or p `host` `127.0.0.1` )
        : String sport ( args_value_or p `port` `11434` )
        : ~ i port 11434
        ?? ( string_to_int sport ) { T v2 → { = port v2 } F _ → {} }
        // The default model: `serve MODEL` or `serve --model MODEL`. The
        // web UI chats with it, and an /api request that names no model of
        // its own falls back to it. Resolved NOW so a bad name fails at
        // startup instead of as a 500 on the first chat.
        : ~ String marg ( args_value_or p `model` `` )
        ? >= ( args_positional_count p ) 2 {
            ?? ( vec_get [String] pos 1 ) {
                T c → {
                    = marg ( string_from ( string_data c ) )
                }
                F → {}
            }
        } {}
        : ~ String mdef ( string_new )
        ? > ( string_len marg ) 0 {
            ?? ( __nl_resolve_or_fetch root ( string_data marg ) ) {
                T pth → {
                    // keep the user's own name when the store can resolve it
                    // (so the UI and /api echo `qwen3-4b`, not a blob path);
                    // a hub ref too once hub has it — its repository and
                    // revision find the model's vision projector in hub's
                    // cache; anything else needs the fetched path
                    ?? ( nl_resolve root ( string_data marg ) ) {
                        T sp → {
                            = mdef ( string_from ( string_data marg ) )
                        }
                        F → {
                            : ~ b keep F
                            ?? ( hub_path ( string_data marg ) ) {
                                T hp → { = keep != 0 ( nurl_str_eq ( string_data hp ) ( string_data pth ) ) }
                                F → {}
                            }
                            = mdef ? keep ( string_from ( string_data marg ) ) pth
                        }
                    }
                }
                F → {
                    ^ 1
                }
            }
        } {}
        : String sw ( args_value_or p `weights` `` )
        ? & > ( string_len sw ) 0 == ( string_len mdef ) 0 {
            ^ ( __nl_err ( string_from `nurllama: --weights replaces the tensors of a model, it does not select one — name the GGUF too: nurllama serve base.gguf --weights merged.safetensors` ) )
        } {}
        ( api_set_weights ( string_data sw ) )
        : String svctx ( args_value_or p `ctx` `0` )
        : ~ i sctx_n 0
        ?? ( string_to_int svctx ) { T v → { = sctx_n v } F _ → {} }
        ? ( nurl_str_eq ( string_data svctx ) `max` ) { = sctx_n -1 } {}
        : i rc ( api_serve root ( string_data host ) port ( string_data mdef ) sctx_n )
        ^ rc
    } {}

    ? ( nurl_str_eq cmd `convert` ) {
        ? < ( args_positional_count p ) 3 {
            ^ ( __nl_err ( string_from `nurllama: convert needs <hf-dir> <out.gguf> [--type q8_0|f16|bf16|f32]` ) )
        } {}
        : ~ s hfdir ``
        : ~ s outp ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = hfdir ( string_data c ) }
            F → {}
        }
        ?? ( vec_get [String] pos 2 ) {
            T c → { = outp ( string_data c ) }
            F → {}
        }
        : String ot ( args_value_or p `type` `q8_0` )
        // the HF checkpoint directory may be a local path or a Hugging Face
        // ref (`nurllama convert Qwen/Qwen2.5-0.5B out.gguf`) fetched via hub
        : ~ i rc 0
        ?? ( hub_get hfdir ) {
            T hd → {
                = rc ( nurllama_convert ( string_data hd ) outp ( string_data ot ) )
            }
            F e → { = rc ( __nl_err e ) }
        }
        ^ rc
    } {}

    ? ( nurl_str_eq cmd `finetune` ) {
        ? < ( args_positional_count p ) 3 {
            ^ ( __nl_err ( string_from `nurllama: finetune needs <model.gguf> <data.txt> (nurllama --help)` ) )
        } {}
        : ~ s modp ``
        : ~ s datap ``
        ?? ( vec_get [String] pos 1 ) { T c → { = modp ( string_data c ) } F → {} }
        ?? ( vec_get [String] pos 2 ) { T c → { = datap ( string_data c ) } F → {} }
        : String souts ( args_value_or p `out` `adapters.safetensors` )
        : String smerged ( args_value_or p `merged` `` )
        : String ssteps ( args_value_or p `steps` `200` )
        : String slr ( args_value_or p `lr` `0.002` )
        : String srank ( args_value_or p `rank` `8` )
        : String salpha ( args_value_or p `alpha` `16` )
        : String sseq ( args_value_or p `seq` `64` )
        : String sseed ( args_value_or p `seed` `42` )
        : ~ i steps 200
        ?? ( string_to_int ssteps ) { T v → { = steps v } F _ → {} }
        : ~ i rank 8
        ?? ( string_to_int srank ) { T v → { = rank v } F _ → {} }
        : ~ i seq 64
        ?? ( string_to_int sseq ) { T v → { = seq v } F _ → {} }
        : ~ i seed 42
        ?? ( string_to_int sseed ) { T v → { = seed v } F _ → {} }
        : ~ f lr 0.002
        ?? ( string_to_float slr ) { T v → { = lr v } F _ → {} }
        : ~ f alpha 16.0
        ?? ( string_to_float salpha ) { T v → { = alpha v } F _ → {} }
        : b f32 ? == ( args_present p `f32` ) 1 T F
        : b mixed ? == ( args_present p `mixed` ) 1 T F
        ( ft_set_stream ? == ( args_present p `stream` ) 1 T F )
        : String sckpt ( args_value_or p `checkpoint` `` )
        : String severy ( args_value_or p `save-every` `200` )
        : ~ i ckevery 200
        ?? ( string_to_int severy ) { T v → { = ckevery v } F _ → {} }
        : b resume ? == ( args_present p `resume` ) 1 T F
        : String swstr ( args_value_or p `window-stride` `1` )
        : ~ i wstride 1
        ?? ( string_to_int swstr ) { T v → { = wstride v } F _ → {} }
        : b mergeonly ? == ( args_present p `merge-only` ) 1 T F
        : i rc ( nurllama_finetune modp datap ( string_data souts ) ( string_data smerged ) steps lr rank alpha seq seed f32 mixed ( string_data sckpt ) ckevery resume wstride mergeonly )
        ^ rc
    } {}

    ? | | ( nurl_str_eq cmd `pull` ) ( nurl_str_eq cmd `rm` ) ( nurl_str_eq cmd `verify` ) {
        ? < ( args_positional_count p ) 2 {
            ^ ( __nl_err ( string_from `nurllama: this command needs an argument (nurllama --help)` ) )
        } {}
        : ~ s a1 ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = a1 ( string_data c ) }
            F → {}
        }
        : String root ( nl_store_root )
        : ~ i rc 0
        ? ( nurl_str_eq cmd `pull` ) {
            : String nn ( args_value_or p `name` `` )
            : !v String r ( nl_pull root a1 ( string_data nn ) )
            ?? r {
                T _ → { ( __nl_pull_mtp root a1 ? > ( string_len nn ) 0 ( string_clone nn ) ( nl_default_name a1 ) ) }
                F e → { = rc ( __nl_err e ) }
            }
        } {
            ? ( nurl_str_eq cmd `rm` ) {
                : !v String r ( nl_store_rm root a1 )
                ?? r {
                    T _ → { ( nurl_print `removed\n` ) }
                    F e → { = rc ( __nl_err e ) }
                }
            } {
                : !v String r ( nl_store_verify root a1 )
                ?? r {
                    T _ → { ( nurl_print `OK — blob hashes to its manifest digest\n` ) }
                    F e → { = rc ( __nl_err e ) }
                }
            }
        }
        ^ rc
    } {}

    ? < ( args_positional_count p ) 2 {
        ^ ( __nl_err ( string_from `nurllama: this command needs a model file (nurllama --help)` ) )
    } {}

    ? ( nurl_str_eq cmd `chat` ) {
        ? < ( args_positional_count p ) 2 {
            ^ ( __nl_err ( string_from `nurllama: chat needs a model (nurllama --help)` ) )
        } {}
        : ~ s carg ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = carg ( string_data c ) }
            F → {}
        }
        : String croot ( nl_store_root )
        : ~ String cres ( string_new )
        ?? ( __nl_resolve_or_fetch croot carg ) {
            T pth → {
                = cres pth
            }
            F → {}
        }
        ? > ( string_len cres ) 0 {} {
            // __nl_resolve_or_fetch already reported why
            ^ 1
        }
        ( __nl_mtp_set carg ( string_data cres ) ( __nl_draft_asked p ) )
        : i rc ( __nl_chat ( string_data cres ) p )
        ^ rc
    } {}

    // Hidden diffusion tap: evaluate the given ids as ONE bidirectional
    // window (positions 0.., kvlen = n) and print every position's full
    // logit row — the seam the numpy oracle test compares against.
    ? ( nurl_str_eq cmd `dlogits` ) {
        : ~ s mparg ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = mparg ( string_data c ) }
            F → {}
        }
        ?? ( llm_open mparg 0 ) {
            T mm → {
                : ( Vec i ) dids ( vec_new [i] )
                : ~ i ai 2
                ~ < ai ( args_positional_count p ) {
                    ?? ( vec_get [String] pos ai ) {
                        T c → { ( vec_push [i] dids ( nurl_str_to_int ( string_data c ) ) ) }
                        F → {}
                    }
                    = ai + ai 1
                }
                : i nd ( vec_len [i] dids )
                ? | < nd 1 > nd ( llm_chunk ) {
                    ^ ( __nl_err ( string_from `nurllama: dlogits needs 1..64 token ids` ) )
                } {}
                ( llm_eval_win mm dids 0 nd 0 nd T )
                : ~ i r 0
                ~ < r nd {
                    : String line ( string_new )
                    : ~ i v2 0
                    ~ < v2 ( llm_n_vocab mm ) {
                        ? > v2 0 { ( string_push_char line 32 ) } {}
                        ( string_push_float line ( llm_logit_at mm r v2 ) )
                        = v2 + v2 1
                    }
                    ( string_push_char line 10 )
                    ( nurl_print ( string_data line ) )
                    = r + r 1
                }
            }
            F e → {
                ^ ( __nl_err e )
            }
        }
        ^ 0
    } {}

    // Hidden MTP tap: `mtplogits MODEL ID0 … IDn` prefills ID0…ID(n−1)
    // with the MTP block filling its cache (each row paired with the next
    // id, as a drafting decoder runs it), then drafts once from the last
    // row paired with IDn and prints the block's logits, one a line —
    // compared against a reference forward (tests/qwen35moe_test.sh).
    ? ( nurl_str_eq cmd `mtplogits` ) {
        : ~ s mparg ``
        ?? ( vec_get [String] pos 1 ) { T c → { = mparg ( string_data c ) } F → {} }
        : ( Vec i ) mids ( vec_new [i] )
        : ~ i ai 2
        ~ < ai ( args_positional_count p ) {
            ?? ( vec_get [String] pos ai ) { T c → { ( vec_push [i] mids ( nurl_str_to_int ( string_data c ) ) ) } F → {} }
            = ai + ai 1
        }
        : i nm ( vec_len [i] mids )
        ? < nm 2 { ^ ( __nl_err ( string_from `nurllama: mtplogits needs at least 2 token ids` ) ) } {}
        ( __nl_mtp_set mparg mparg T )
        ?? ( llm_open mparg ? > nm 2000 + nm 48 2048 ) {
            T mm → {
                ? ( llm_mtp_on mm ) {} { ^ ( __nl_err ( string_from `nurllama: mtplogits: the model has no MTP block loaded` ) ) }
                // (positions 0 … nm − 2, the trunk's and the block's: the
                // context the device gave must hold them — it can be less
                // than asked)
                ? > - nm 1 ( llm_n_ctx mm ) {
                    : String ce ( string_from `nurllama: mtplogits: ` )
                    ( string_push_int ce - nm 1 ) ( string_push_str ce ` positions, but the context holds ` ) ( string_push_int ce ( llm_n_ctx mm ) )
                    ^ ( __nl_err ce )
                } {}
                : ( Vec i ) pre ( vec_new [i] )
                : ~ i k 0
                ~ < k - nm 1 { ( vec_push [i] pre ( vec_at [i] mids k ) ) = k + k 1 }
                ( llm_mtp_fill mm T )
                ( llm_prefill mm pre )
                : i _d ( llm_mtp_draft mm mids - nm 1 1 - nm 2 - ( llm_last_count mm ) 1 )
                : ( Vec f ) lg ( llm_mtp_logits mm )
                : ~ i j 0
                ~ < j ( vec_len [f] lg ) {
                    : String ln ( string_new )
                    ( string_push_float ln ( vec_at [f] lg j ) )
                    ( string_push_char ln 10 )
                    ( nurl_print ( string_data ln ) )
                    = j + j 1
                }
            }
            F e → { ^ ( __nl_err e ) }
        }
        ^ 0
    } {}

    // Hidden diffusion tap #2: run the full block-denoise loop over
    // prompt IDS and print the generated ids — compared against the
    // reference-faithful python loop (tests/llada_dz_ref.py).
    ? ( nurl_str_eq cmd `dgen` ) {
        : ~ s mparg ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = mparg ( string_data c ) }
            F → {}
        }
        ?? ( llm_open mparg 0 ) {
            T mm → {
                : ( Vec i ) dids ( vec_new [i] )
                : ~ i ai 2
                ~ < ai ( args_positional_count p ) {
                    ?? ( vec_get [String] pos ai ) {
                        T c → { ( vec_push [i] dids ( nurl_str_to_int ( string_data c ) ) ) }
                        F → {}
                    }
                    = ai + ai 1
                }
                : String snp ( args_value_or p `n-predict` `16` )
                : ~ i npredict 16
                ?? ( string_to_int snp ) { T v2 → { = npredict v2 } F _ → {} }
                : String sbl ( args_value_or p `block` `8` )
                : ~ i dbl 8
                ?? ( string_to_int sbl ) { T v2 → { = dbl v2 } F _ → {} }
                : String sth ( args_value_or p `threshold` `0.7` )
                : ~ f dthr 0.7
                ?? ( string_to_float sth ) { T v2 → { = dthr v2 } F → {} }
                : String set2 ( args_value_or p `edit-threshold` `0.5` )
                : ~ f dethr 0.5
                ?? ( string_to_float set2 ) { T v2 → { = dethr v2 } F → {} }
                : String sps ( args_value_or p `post-steps` `16` )
                : ~ i dpost 16
                ?? ( string_to_int sps ) { T v2 → { = dpost v2 } F _ → {} }
                : Rng rng ( rng_seed 42 )
                : ( Vec i ) gen ( dz_generate mm dids npredict dbl dthr dethr dpost 0.0 rng )
                : String line ( string_new )
                : ~ i gi 0
                ~ < gi ( vec_len [i] gen ) {
                    ? > gi 0 { ( string_push_char line 32 ) } {}
                    ( string_push_int line ( _dz_geti gen gi ) )
                    = gi + gi 1
                }
                ( string_push_char line 10 )
                ( nurl_print ( string_data line ) )
            }
            F e → {
                ^ ( __nl_err e )
            }
        }
        ^ 0
    } {}

    // drafts MODEL PROMPT (--mtp FILE): what its DFlash model drafts behind the
    // prompt's last token, the ones before it read by the main model — ids, for
    // a check against a reference (tests/muse_test.sh).
    ? ( nurl_str_eq cmd `drafts` ) {
        : String dm ?? ( vec_get [String] pos 1 ) { T c → ( string_clone c ) F → ( string_new ) }
        : String dp ?? ( vec_get [String] pos 2 ) { T c → ( string_clone c ) F → ( string_new ) }
        : String dres ?? ( __nl_resolve_or_fetch ( nl_store_root ) ( string_data dm ) ) { T pth → pth F → ( string_new ) }
        ? > ( string_len dres ) 0 {} { ^ 1 }
        ( __nl_mtp_set ( string_data dm ) ( string_data dres ) T )
        ?? ( llm_open ( string_data dres ) 0 ) {
            T m → {
                : ( Vec i ) ids ( tok_encode ( Tok_share ( llm_tok m ) ) ( string_data dp ) T )
                : i last - ( vec_len [i] ids ) 1
                ? & > ( llm_df_block m ) 0 > last 0 {} { ( nurl_eprintln `drafts: no draft model, or a prompt of one token` ) ^ 1 }
                ? >= ( vec_len [i] ids ) ( llm_n_ctx m ) { ( nurl_eprintln `drafts: the prompt is longer than the context` ) ^ 1 } {}
                ( llm_prefill_range m ids 0 last 0 )
                : ( Vec i ) dr ( llm_df_draft m ( vec_at [i] ids last ) last )
                ? == ( vec_len [i] dr ) 0 { ( nurl_eprintln `drafts: the draft model failed` ) ^ 1 } {}
                : ~ i k 0
                ~ < k ( vec_len [i] dr ) { ? > k 0 { ( nurl_print ` ` ) } {} ( nurl_print_int ( vec_at [i] dr k ) ) = k + k 1 }
                ( nurl_print `\n` )
                ^ 0
            }
            F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        }
    } {}
    // spec MODEL PROMPT [-n N] [--draft K]: greedy decoding with the model's
    // MTP block drafting K tokens a step and the main model verifying them
    // in one batch; prints the text, the acceptance and the speed.
    ? ( nurl_str_eq cmd `spec` ) {
        : ~ s smarg ``
        ?? ( vec_get [String] pos 1 ) { T c → { = smarg ( string_data c ) } F → {} }
        : ~ s sprompt ``
        ?? ( vec_get [String] pos 2 ) { T c → { = sprompt ( string_data c ) } F → {} }
        : ~ i sn 128
        ?? ( string_to_int ( args_value_or p `n-predict` `128` ) ) { T v → { = sn v } F _ → {} }
        // (the default as run's: dec_k_for, NURLLAMA_DRAFT included)
        : ~ i dk -1
        ?? ( string_to_int ( args_value_or p `draft` `-1` ) ) { T v → { ? >= v 0 { = dk v } {} } F _ → {} }
        : String sroot ( nl_store_root )
        : ~ String sres ( string_new )
        ?? ( __nl_resolve_or_fetch sroot smarg ) { T pth → { = sres pth } F → {} }
        ? > ( string_len sres ) 0 {} { ^ 1 }
        ( __nl_mtp_set smarg ( string_data sres ) T )
        ?? ( llm_open ( string_data sres ) 0 ) {
            T m → {
                ? | ( llm_mtp_on m ) > ( llm_df_block m ) 0 {} { ( nurl_eprintln `spec: the model has no MTP block and no draft model` ) ^ 1 }
                ? < dk 0 { = dk ( dec_k_for m ) } {}
                : Tok t ( Tok_share ( llm_tok m ) )
                : ( Vec i ) ids ( tok_encode t sprompt T )
                : i np ( vec_len [i] ids )
                ? >= np ( llm_n_ctx m ) { ( nurl_eprintln `spec: the prompt is longer than the context` ) ^ 1 } {}
                // (generation stops at the context's end, as run's does)
                ? > sn - ( llm_n_ctx m ) np { = sn - ( llm_n_ctx m ) np } {}
                : i t0 ( monotonic_ns )
                ( llm_mtp_fill m T )
                ( llm_prefill m ids )
                : i t1 ( monotonic_ns )
                : ~ Dec dc ( dec_new ( Llm_share m ) np ( rng_seed 42 ) 0.0 0 1.0 dk )
                ( dec_set_asked dc ( __nl_draft_n p ) )
                : ~ ( Vec i ) out ( vec_new [i] )
                : ~ b done F
                ~ & ! done < ( vec_len [i] out ) sn {
                    : i tk ( dec_next dc )
                    ( vec_push [i] out tk )
                    ? ( llm_is_eog m tk ) { = done T } {}
                }
                : i steps . dc steps
                : i accepted . dc accepted
                : i gen_ms ( elapsed_ms_since t1 )
                : ~ i oi 0
                ~ < oi ( vec_len [i] out ) {
                    : ( Vec u ) pb ( tok_piece t ( vec_at [i] out oi ) )
                    : i _w ( fd_write_all 1 pb )
                    = oi + oi 1
                }
                ( nurl_print `\n` )
                : String st ( string_from `[spec] ` )
                ( string_push_int st ( vec_len [i] out ) ) ( string_push_str st ` tokens in ` ) ( string_push_int st steps )
                ( string_push_str st ` steps (` ) ( string_push_float st / # f accepted # f ? > steps 0 steps 1 )
                ( string_push_str st ` drafts accepted a step): ` )
                ( string_push_float st / * # f ( vec_len [i] out ) 1000.0 # f ? > gen_ms 0 gen_ms 1 ) ( string_push_str st ` tok/s, prompt ` )
                ( string_push_int st np ) ( string_push_str st ` tokens in ` ) ( string_push_int st / - t1 t0 1000000 ) ( string_push_str st ` ms` )
                ( nurl_eprintln ( string_data st ) )
                ^ 0
            }
            F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        }
    } {}
    // bench MODEL [pp] [tg]: llama-bench's two numbers — a pp-token prompt
    // through prefill, then tg decode steps — each as tokens a second.
    ? ( nurl_str_eq cmd `bench` ) {
        : ~ s bmarg ``
        ?? ( vec_get [String] pos 1 ) { T c → { = bmarg ( string_data c ) } F → {} }
        : ~ i npp 512
        : ~ i ntg 128
        ?? ( vec_get [String] pos 2 ) { T c → { ?? ( string_to_int c ) { T v → { = npp v } F _ → {} } } F → {} }
        ?? ( vec_get [String] pos 3 ) { T c → { ?? ( string_to_int c ) { T v → { = ntg v } F _ → {} } } F → {} }
        // NURLLAMA_BENCH_B=b: also sixteen b-token steps (a speculative
        // decoder's verification) after the decode — read first, so the
        // context holds them
        : ~ i bb 0
        ?? ( env_get `NURLLAMA_BENCH_B` ) { T bv → { ?? ( string_to_int bv ) { T n → { ? > n 0 { = bb n } {} } F _ → {} } } F → {} }
        // (one evaluation takes at most a chunk of positions)
        ? > bb ( llm_chunk ) {
            : String be ( string_from `bench: NURLLAMA_BENCH_B is at most ` )
            ( string_push_int be ( llm_chunk ) )
            ( nurl_eprintln ( string_data be ) )
            ^ 1
        } {}
        : i bneed + + + npp ntg * 16 bb 8
        : String bctx ( args_value_or p `ctx` `0` )
        : ~ i bwant 0
        ?? ( string_to_int bctx ) { T v → { = bwant v } F _ → {} }
        ? ( nurl_str_eq ( string_data bctx ) `max` ) { = bwant -1 } {
            ? < bwant bneed { = bwant bneed } {}
        }
        : String broot ( nl_store_root )
        : ~ String bres ( string_new )
        ?? ( __nl_resolve_or_fetch broot bmarg ) { T pth → { = bres pth } F → {} }
        ? > ( string_len bres ) 0 {} { ^ 1 }
        ( __nl_mtp_set bmarg ( string_data bres ) ( dec_k_asked -1 ) )
        ?? ( llm_open ( string_data bres ) bwant ) {
            T m → {
                // (the context the device gave must hold the prompt and the
                // decode: --ctx max can come back smaller)
                ? < ( llm_n_ctx m ) + npp ntg {
                    : String ce ( string_from `bench: the context holds ` )
                    ( string_push_int ce ( llm_n_ctx m ) ) ( string_push_str ce ` positions; pp + tg needs ` ) ( string_push_int ce + npp ntg )
                    ( nurl_eprintln ( string_data ce ) )
                    ^ 1
                } {}
                : ( Vec i ) bids ( vec_new [i] )
                : ~ i k 0
                ~ < k npp { ( vec_push [i] bids + 1000 % * k 7919 20000 ) = k + k 1 }
                // warm-up: the kernels compile on first use
                ( llm_prefill m bids )
                ( llm_eval m 1000 npp )
                : i t0 ( monotonic_ns )
                ( llm_prefill m bids )
                : i pp_ms ( elapsed_ms_since t0 )
                : i t1 ( monotonic_ns )
                = k 0
                ~ < k ntg { ( llm_eval m + 1000 k + npp k ) = k + k 1 }
                : i tg_ms ( elapsed_ms_since t1 )
                // the b-token steps, from the decode's end on (only when the
                // loaded context holds them all)
                ? & > bb 0 <= bneed ( llm_n_ctx m ) {
                    : ( Vec i ) bt ( vec_new [i] )
                    : ~ i q 0
                    ~ < q bb { ( vec_push [i] bt + 2000 q ) = q + q 1 }
                    : i t2 ( monotonic_ns )
                    : ~ i r 0
                    ~ < r 16 { ( llm_eval_n m bt 0 bb + + npp ntg * r bb ) = r + r 1 }
                    : i b_ms ( elapsed_ms_since t2 )
                    : String bo ( string_from `batch ` )
                    ( string_push_int bo bb ) ( string_push_str bo ` step: ` )
                    ( string_push_float bo / # f b_ms 16.0 ) ( string_push_str bo ` ms` )
                    ( nurl_println ( string_data bo ) )
                } {
                    ? > bb 0 { ( nurl_eprintln `bench: the context cannot hold the batch steps; skipped` ) } {}
                }
                : String out ( string_from `pp` )
                ( string_push_int out npp ) ( string_push_str out `: ` )
                ( string_push_float out / * # f npp 1000.0 # f ? > pp_ms 0 pp_ms 1 )
                ( string_push_str out ` tok/s   tg` ) ( string_push_int out ntg ) ( string_push_str out `: ` )
                ( string_push_float out / * # f ntg 1000.0 # f ? > tg_ms 0 tg_ms 1 )
                ( string_push_str out ` tok/s   (ctx ` ) ( string_push_int out ( llm_n_ctx m ) ) ( string_push_str out `)` )
                ( nurl_println ( string_data out ) )
                ?? ( env_get `NURLLAMA_VERBOSE` ) { T _v → {
                        : String pm ( string_from `[nurllama] device pool: ` )
                        ( string_push_int pm / ( gk_pool_idle_bytes ) 1048576 ) ( string_push_str pm ` MiB idle; ` ) ( string_push_int pm ( gk_pool_count ) ) ( string_push_str pm ` blocks in all` )
                        ( nurl_eprintln ( string_data pm ) ) } F → {} }
                ^ 0
            }
            F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        }
    } {}
    ? | ( nurl_str_eq cmd `run` ) ( nurl_str_eq cmd `logits` ) {
        : ~ s mparg ``
        ?? ( vec_get [String] pos 1 ) {
            T c → { = mparg ( string_data c ) }
            F → {}
        }
        // an existing path wins; otherwise the store resolves the name
        : String mroot ( nl_store_root )
        : ~ String mres ( string_new )
        ?? ( __nl_resolve_or_fetch mroot mparg ) {
            T pth → {
                = mres pth
            }
            F → {}
        }
        ? > ( string_len mres ) 0 {} {
            // __nl_resolve_or_fetch already reported why
            ^ 1
        }
        : s mp ( string_data mres )
        : ~ s prompt ``
        ?? ( vec_get [String] pos 2 ) {
            T c → { = prompt ( string_data c ) }
            F → {}
        }
        : String sctx ( args_value_or p `ctx` `0` )
        : ~ i want_ctx 0
        ?? ( string_to_int sctx ) { T v2 → { = want_ctx v2 } F _ → {} }
        ? ( nurl_str_eq ( string_data sctx ) `max` ) { = want_ctx -1 } {}
        : ~ i rc2 0
        : String wpath ( args_value_or p `weights` `` )
        ( __nl_mtp_set mparg mp ( __nl_draft_asked p ) )
        ?? ( llm_open_st mp ( string_data wpath ) want_ctx ) {
            T m → {
                : Tok t ( Tok_share ( llm_tok m ) )
                : ( Vec i ) ids ( tok_encode t prompt T )
                : i nprompt ( vec_len [i] ids )
                ? > nprompt ( llm_n_ctx m ) {
                    = rc2 ( __nl_err ( string_from `nurllama: prompt longer than the context` ) )
                } {
                    ? & ( llm_is_diffusion m ) ! != 0 ( nurl_str_eq cmd `logits` ) {
                        // block-diffusion decode: denoise whole blocks, no
                        // autoregressive loop (see src/diffuse.nu)
                        : String snp ( args_value_or p `n-predict` `256` )
                        : ~ i npredict 256
                        ?? ( string_to_int snp ) { T v2 → { = npredict v2 } F _ → {} }
                        : String stmp ( args_value_or p `temp` `0` )
                        : ~ f temp 0.0
                        ?? ( string_to_float stmp ) { T v2 → { = temp v2 } F → {} }
                        : String sbl ( args_value_or p `block` `32` )
                        : ~ i dbl 32
                        ?? ( string_to_int sbl ) { T v2 → { = dbl v2 } F _ → {} }
                        : String sth ( args_value_or p `threshold` `0.7` )
                        : ~ f dthr 0.7
                        ?? ( string_to_float sth ) { T v2 → { = dthr v2 } F → {} }
                        : String set2 ( args_value_or p `edit-threshold` `0.5` )
                        : ~ f dethr 0.5
                        ?? ( string_to_float set2 ) { T v2 → { = dethr v2 } F → {} }
                        : String sps ( args_value_or p `post-steps` `16` )
                        : ~ i dpost 16
                        ?? ( string_to_int sps ) { T v2 → { = dpost v2 } F _ → {} }
                        : String ssd ( args_value_or p `seed` `42` )
                        : ~ i seed 42
                        ?? ( string_to_int ssd ) { T v2 → { = seed v2 } F _ → {} }
                        : Rng rng ( rng_seed seed )
                        : ( Vec i ) gen ( dz_generate m ids npredict dbl dthr dethr dpost temp rng )
                        : ~ i gi 0
                        ~ < gi ( vec_len [i] gen ) {
                            : ( Vec u ) pb ( tok_piece t ( _dz_geti gen gi ) )
                            : i pn ( vec_len [u] pb )
                            ? > pn 0 { : i _w ( fd_write_all 1 pb ) } {}
                            = gi + gi 1
                        }
                        ( flush )
                        ( nurl_print `\n` )
                    } {
                        // prefill: the whole prompt in batched chunks

                        : i rdraft ?? ( string_to_int ( args_value_or p `draft` `-1` ) ) { T v2 → v2 F _ → -1 }
                        : i rk ? < rdraft 0 ( dec_k_for m ) rdraft
                        ( llm_mtp_fill m & > rk 0 == 0 ( nurl_str_eq cmd `logits` ) )
                        ( llm_prefill m ids )
                        ? ( nurl_str_eq cmd `logits` ) {
                            : ( Vec f ) lg ( llm_logits m )
                            : ~ i j 0
                            ~ < j ( llm_n_vocab m ) {
                                : String ln ( string_new )
                                ( string_push_float ln ( vec_at [f] lg j ) )
                                ( nurl_print ( string_data ln ) )
                                ( nurl_print `\n` )
                                = j + j 1
                            }
                        } {
                            : String stmp ( args_value_or p `temp` `0.8` )
                            : ~ f temp 0.8
                            ?? ( string_to_float stmp ) { T v2 → { = temp v2 } F → {} }
                            : String snp ( args_value_or p `n-predict` `64` )
                            : ~ i npredict 64
                            ?? ( string_to_int snp ) { T v2 → { = npredict v2 } F _ → {} }
                            : String stk ( args_value_or p `topk` `40` )
                            : ~ i topk 40
                            ?? ( string_to_int stk ) { T v2 → { = topk v2 } F _ → {} }
                            : String stp ( args_value_or p `topp` `0.95` )
                            : ~ f topp 0.95
                            ?? ( string_to_float stp ) { T v2 → { = topp v2 } F → {} }
                            : String ssd ( args_value_or p `seed` `42` )
                            : ~ i seed 42
                            ?? ( string_to_int ssd ) { T v2 → { = seed v2 } F _ → {} }
                            : Rng rng ( rng_seed seed )

                            : i tg0 ( monotonic_ns )
                            : ~ Dec dc ( dec_new ( Llm_share m ) nprompt rng temp topk topp rk )
                            ( dec_set_asked dc ( __nl_draft_n p ) )
                            : ~ i produced 0
                            : ~ b stop F
                            ~ & & < produced npredict < + nprompt produced ( llm_n_ctx m ) ! stop {
                                : i nt2 ( dec_next dc )
                                ? ( llm_is_eog m nt2 ) { = stop T } {
                                    : ( Vec u ) pb ( tok_piece t nt2 )
                                    : i pn ( vec_len [u] pb )
                                    ? > pn 0 { : i _w ( fd_write_all 1 pb ) } {}
                                    ( flush )
                                    = produced + produced 1
                                }
                            }
                            ( nurl_print `\n` )
                            // the speed, to stderr (llama.cpp prints its timings there too)
                            : i gms ( elapsed_ms_since tg0 )
                            : String rs ( string_from `[run] ` )
                            ( string_push_int rs produced ) ( string_push_str rs ` tokens, ` )
                            ( string_push_float rs / * # f produced 1000.0 # f ? > gms 0 gms 1 ) ( string_push_str rs ` tok/s` )
                            ? > . dc accepted 0 {
                                ( string_push_str rs `, ` )
                                ( string_push_float rs / # f . dc accepted # f ? > . dc steps 0 . dc steps 1 )
                                ( string_push_str rs ` MTP drafts kept a step` )
                            } {}
                            ( nurl_eprintln ( string_data rs ) )
                        }
                    }
                }
            }
            F e → { = rc2 ( __nl_err e ) }
        }
        ^ rc2
    } {}
    : ~ s mparg2 ``
    ?? ( vec_get [String] pos 1 ) {
        T c → { = mparg2 ( string_data c ) }
        F → {}
    }
    : String mroot2 ( nl_store_root )
    : ~ String mres2 ( string_new )
    ?? ( __nl_resolve_or_fetch mroot2 mparg2 ) {
        T pth → {
            = mres2 pth
        }
        F → {}
    }
    ? > ( string_len mres2 ) 0 {} {
        // __nl_resolve_or_fetch already reported why
        ^ 1
    }
    : s mpath ( string_data mres2 )
    : ~ i rc 0
    ?? ( model_meta mpath ) {
        T g → {
            ?? ( tok_new g ) {
                T t → {
                    ? ( nurl_str_eq cmd `tokenize` ) {
                        : ~ s text ``
                        ?? ( vec_get [String] pos 2 ) {
                            T c → { = text ( string_data c ) }
                            F → {}
                        }
                        : ( Vec i ) ids ( tok_encode t text ! ( args_present p `no-special` ) )
                        ( __nl_print_ids ids )
                    } {
                        ? ( nurl_str_eq cmd `detok` ) {
                            : ( Vec i ) ids ( vec_new [i] )
                            : ~ i k 2
                            ~ < k ( args_positional_count p ) {
                                ?? ( vec_get [String] pos k ) {
                                    T c → {
                                        ?? ( string_to_int c ) {
                                            T v2 → { ( vec_push [i] ids v2 ) }
                                            F _ → {}
                                        }
                                    }
                                    F → {}
                                }
                                = k + k 1
                            }
                            : ( Vec u ) out ( tok_decode t ids )
                            : i n ( vec_len [u] out )
                            ? > n 0 { : i _w ( fd_write_all 1 out ) } {}
                            ( nurl_print `\n` )
                        } {
                            ? ( nurl_str_eq cmd `vocab` ) {
                                : ~ i n ( tok_n_vocab t )
                                ? >= ( args_positional_count p ) 3 {
                                    ?? ( vec_get [String] pos 2 ) {
                                        T c → {
                                            ?? ( string_to_int c ) {
                                                T v2 → { ? < v2 n { = n v2 } {} }
                                                F _ → {}
                                            }
                                        }
                                        F → {}
                                    }
                                } {}
                                : ~ i k 0
                                ~ < k n {
                                    : String m ( string_new )
                                    ( string_push_int m k )
                                    ( string_push_str m `: ` )
                                    ( string_push_str m ( tok_piece_str t k ) )
                                    ( nurl_print ( string_data m ) )
                                    ( nurl_print `\n` )
                                    = k + k 1
                                }
                            } {
                                ( nurl_eprintln `nurllama: unknown command (nurllama --help)` )
                                = rc 2
                            }
                        }
                    }
                }
                F e → { = rc ( __nl_err e ) }
            }
        }
        F e → { = rc ( __nl_err e ) }
    }
    ^ rc
}
