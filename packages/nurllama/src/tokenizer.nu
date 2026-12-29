// packages/nurllama/src/tokenizer.nu — the GGUF vocabulary loader.
//
// The tokenizer ENGINE now lives in packages/tokenizer: SentencePiece merging,
// byte-level BPE, inline special tokens, decoding — none of which has anything
// to do with the container the vocabulary arrived in.
//
// What is left here is the part that IS about GGUF: pulling the pieces, scores,
// token types and merge rules out of `tokenizer.ggml.*` metadata and handing
// them to `tok_build`. whisper does the same from vocab.json + merges.txt, with
// the same engine behind it (deps/tokenizer/src/hf.nu).
//
//   ( tok_new gguf ) → !Tok String
//
// Everything else — tok_encode / tok_decode / tok_piece / tok_free / tok_bos /
// tok_eos / tok_unk / tok_n_vocab — comes from the package.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/tokenizer/src/tokenizer.nu`

@ __nlk_err s msg → !Tok String {
    ^ @ !Tok String { F ( string_from msg ) }
}

@ __nlk_geti ( Vec i ) v i k i def → i {
    ?? ( vec_get [i] v k ) { T x → { ^ x } F → { ^ def } }
}

@ __nlk_getf ( Vec f ) v i k → f {
    ?? ( vec_get [f] v k ) { T x → { ^ x } F → { ^ 0.0 } }
}

@ tok_new Gguf g → !Tok String {
    : s model ( gguf_kv_str_or g `tokenizer.ggml.model` `` )
    : ~ i mode -1
    ? ( nurl_str_eq model `llama` ) { = mode TOK_SPM } {}
    ? ( nurl_str_eq model `gpt2` ) { = mode TOK_BPE } {}
    // gemma4: BPE in SentencePiece's clothes (PRE_GEMMA4 below)
    : b g4 != 0 ( nurl_str_eq model `gemma4` )
    ? g4 { = mode TOK_BPE } {}
    ? < mode 0 {
        : String m ( string_from `tokenizer: unsupported tokenizer.ggml.model '` )
        ( string_push_str m model )
        ( string_push_str m `' (supported: llama, gpt2, gemma4)` )
        ^ @ !Tok String { F m }
    } {}

    : i tki ( gguf_find_kv g `tokenizer.ggml.tokens` )
    ? < tki 0 { ^ ( __nlk_err `tokenizer: model has no tokenizer.ggml.tokens vocabulary` ) } {}

    : ( Vec String ) pieces ( vec_new [String] )
    ?? ( gguf_kv_at g tki ) {
        T a → {
            : i n ( vec_len [String] . a astr )
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [String] . a astr k ) {
                    T p → { ( vec_push [String] pieces ( string_clone p ) ) }
                    F → { ( vec_push [String] pieces ( string_new ) ) }
                }
                = k + k 1
            }
        }
        F → {}
    }
    : i nvocab ( vec_len [String] pieces )

    : ( Vec f ) scores ( vec_new [f] )
    : i sci ( gguf_find_kv g `tokenizer.ggml.scores` )
    ? >= sci 0 {
        ?? ( gguf_kv_at g sci ) {
            T a → {
                : ~ i k 0
                ~ < k nvocab {
                    ( vec_push [f] scores ( __nlk_getf . a af k ) )
                    = k + k 1
                }
            }
            F → {}
        }
    } {}
    : ( Vec i ) types ( vec_new [i] )
    : i tyi ( gguf_find_kv g `tokenizer.ggml.token_type` )
    ? >= tyi 0 {
        ?? ( gguf_kv_at g tyi ) {
            T a → {
                : ~ i k 0
                ~ < k nvocab {
                    ( vec_push [i] types ( __nlk_geti . a ai k TT_NORMAL ) )
                    = k + k 1
                }
            }
            F → {}
        }
    } {}
    // A control token decodes to nothing — but Qwen4's reasoning and call
    // tags are control tokens (`special` in its tokenizer.json), and a
    // reply's </think> and <tool_call> must reach the text the reasoning
    // split and the call parser read (llama.cpp's server keeps them as its
    // template's preserved tokens); Mistral's [THINK] and [TOOL_CALLS] are
    // the same. Typed user-defined instead, each still encodes as its one
    // token and decodes as its text.
    : ~ i pk 0
    ~ < pk ( vec_len [i] types ) {
        ? == ( vec_at [i] types pk ) TT_CONTROL {
            : s pt ( string_data ( vec_at [String] pieces pk ) )
            : b xml | | | ( nurl_str_eq pt `<think>` ) ( nurl_str_eq pt `</think>` ) ( nurl_str_eq pt `<tool_call>` ) ( nurl_str_eq pt `</tool_call>` )
            : b mistral | | | ( nurl_str_eq pt `[THINK]` ) ( nurl_str_eq pt `[/THINK]` ) ( nurl_str_eq pt `[TOOL_CALLS]` ) ( nurl_str_eq pt `[ARGS]` )
            ? | xml mistral {
                : b _ok ( vec_set [i] types pk TT_USER )
            } {}
        } {}
        = pk + pk 1
    }

    : ( Vec String ) merges ( vec_new [String] )
    ? == mode TOK_BPE {
        : i mgi ( gguf_find_kv g `tokenizer.ggml.merges` )
        ? >= mgi 0 {
            ?? ( gguf_kv_at g mgi ) {
                T a → {
                    : i nm ( vec_len [String] . a astr )
                    : ~ i r 0
                    ~ < r nm {
                        ?? ( vec_get [String] . a astr r ) {
                            T mstr → { ( vec_push [String] merges ( string_clone mstr ) ) }
                            F → {}
                        }
                        = r + r 1
                    }
                }
                F → {}
            }
        } {}
    } {}

    : s pre ( gguf_kv_str_or g `tokenizer.ggml.pre` `default` )
    // bailingmoe2 (Ling 2.0 / LLaDA2) shares qwen2's pre-split exactly:
    // same case-insensitive contractions, same single-digit `\p{N}`,
    // and its `\s*[\r\n]` is equivalent to qwen2's `\s*[\r\n]+` under
    // greedy backtracking ([\r\n] is inside \s, so both take the
    // longest whitespace run ending in a newline). Its possessive
    // quantifiers (`?+`, `++`) cannot change any match either — proven
    // against HF tokenizers by tests/bailing_tok_test.sh.
    : b pre_q2 | != 0 ( nurl_str_eq pre `qwen2` ) != 0 ( nurl_str_eq pre `bailingmoe2` )
    // qwen35 (Qwen3.5, Qwen3.8) is qwen2's split with combining marks in the
    // word class: `[\p{L}\p{M}]+` where qwen2 reads `\p{L}+`. Qwen4 ships the
    // same vocabulary and the same split (its tokenizer-compat/tokenizer.json
    // states the regex character for character), named `qwen4` — and its
    // BPE has ignore_merges, which Qwen3.5's does not: a pre-token that is
    // a whole piece is that piece (`anjutnya` one id, not three)
    : b pre_q35 != 0 ( nurl_str_eq pre `qwen35` )
    : b pre_q4 != 0 ( nurl_str_eq pre `qwen4` )
    // llama3's split (llama.cpp `llama-bpe`), which GLM-4.x / 5.x share
    // (`glm4`, `glm5`): qwen2's with digits in threes, and whole-piece
    // pre-tokens taken as they are (ignore_merges) — what llama.cpp reads
    // these names as, and what their tokenizer.json files say. (A llama3
    // GGUF was split the gpt2 way before.)
    : b pre_glm | | != 0 ( nurl_str_eq pre `glm4` ) != 0 ( nurl_str_eq pre `glm5` ) != 0 ( nurl_str_eq pre `llama-bpe` )
    // Mistral's: tekken, and tekken-num3 with digits in threes from the right
    : b pre_tk3 != 0 ( nurl_str_eq pre `tekken-num3` )
    : b pre_tk | != 0 ( nurl_str_eq pre `tekken` ) != 0 ( nurl_str_eq pre `pixtral` )
    // GPT-4o's, which Llama 4 and Muse Glimmer share
    : b pre_4o | != 0 ( nurl_str_eq pre `llama4` ) != 0 ( nurl_str_eq pre `gpt-4o` )
    // (gemma4 always opens with <bos>, as llama.cpp has it: the model was
    // trained so. Mistral's split does where the file does not say otherwise)
    : TokSpec spec @ TokSpec {
        mode
        ? g4 PRE_GEMMA4 ? pre_4o PRE_GPT4O ? pre_tk3 PRE_TEKKEN3 ? pre_tk PRE_TEKKEN ? pre_glm PRE_LLAMA3 ? pre_q4 PRE_QWEN4 ? pre_q35 PRE_QWEN35 ? pre_q2 PRE_QWEN2 PRE_DEFAULT
        ( gguf_kv_int_or g `tokenizer.ggml.bos_token_id` -1 )
        ( gguf_kv_int_or g `tokenizer.ggml.eos_token_id` -1 )
        ( gguf_kv_int_or g `tokenizer.ggml.unknown_token_id` -1 )
        ? | g4 != 0 ( gguf_kv_int_or g `tokenizer.ggml.add_bos_token` ? | | pre_tk pre_tk3 == mode TOK_SPM 1 0 ) T F
        ? != 0 ( gguf_kv_int_or g `tokenizer.ggml.add_eos_token` 0 ) T F
        ? != 0 ( gguf_kv_int_or g `tokenizer.ggml.add_space_prefix` ? == mode TOK_SPM 1 0 ) T F
    }
    ^ ( tok_build spec pieces scores types merges )
}
