// packages/nurllama/src/api.nu — an ollama-compatible and an
// OpenAI-compatible HTTP API, on one server.
//
// Speaks enough of ollama's and of OpenAI's wire protocols that existing
// clients of either work unchanged. ollama's:
//
//   POST /api/generate   { model, prompt, stream?, options? }
//   POST /api/chat       { model, messages[{role,content}], stream?, options? }
//        → NDJSON: one JSON object per token while generating, then a
//          final object with done:true (+ token counts). stream:false
//          returns a single aggregated object.
//   GET  /api/tags       the local store, as ollama's model list
//   POST /api/show       { model } → the model's metadata
//   GET  /                "nurllama is running"
//
// OpenAI's:
//
//   POST /v1/chat/completions  { model, messages, stream?, max_tokens?,
//        temperature?, top_p?, seed?, stop?, stream_options? }
//        → one chat.completion, or server-sent chat.completion.chunk
//          events ending in `data: [DONE]`
//   POST /v1/completions       { model, prompt, … } → text_completion
//   GET  /v1/models            the local store (+ the default model)
//   GET  /v1/models/:id
//
// Both protocols run the same generation loop (__api_generate). A server
// started with a token answers every data route — /api/*, /v1/*, /web/* —
// only with `Authorization: Bearer <token>`.
//
// Streaming rides the http package's stream hook (http_app_stream):
// the handler owns the TcpConn and writes chunked NDJSON itself, so a
// token reaches the client the moment it is decoded.
//
// One model is resident at a time (LRU of one): a request naming a
// different model swaps it in. Generation is serialised — the decode
// loop owns the device — which is honest for a single-GPU host; the
// server is single-worker so that serialisation is structural rather
// than a lock.

$ `stdlib/core/string.nu`
$ `stdlib/core/option.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/ext/json.nu`
$ `deps/http/src/http.nu`
$ `deps/gguf/src/gguf.nu`
$ `tokenizer.nu`
$ `model.nu`
$ `vision.nu`
$ `diffuse.nu`
$ `sample.nu`
$ `spec.nu`
$ `chat.nu`
$ `store.nu`
$ `sidecar.nu`
$ `config.nu`
$ `history.nu`
$ `apisess.nu`
$ `remote.nu`
$ `assets.nu`
$ `webui.nu`
$ `stdlib/ext/uuid.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/utf8.nu`
$ `stdlib/std/time.nu`
$ `weblog.nu`
$ `mcp.nu`
$ `deps/hub/src/store.nu`
$ `deps/hub/src/hf.nu`
$ `deps/hub/src/pull.nu`
$ `deps/hub/src/hub.nu`

// The resident model + the store root, reachable from the handlers. A
// mutable `s` global owns the string it is given (docs/MEMORY.md §1): an
// assignment releases the one it replaces, and the last is released when
// the program ends — so each setter is the assignment of an owned copy.
@ __api_llm_blank → ( Locked ? Llm ) { ^ ( locked_new [? Llm] @ ?Llm { F } ) }

: ( Locked ? Llm ) g_api_llm ( __api_llm_blank )  // the resident model (F = none)

// The resident model's vision tower (src/vision.nu): F when the model reads
// no images or no projector was found for it.
@ __api_vis_blank → ( Locked ? Vis ) { ^ ( locked_new [? Vis] @ ?Vis { F } ) }

: ( Locked ? Vis ) g_api_vis ( __api_vis_blank )

// The last images the vision tower read (their hashes, their rows): a
// conversation sends its earlier images again with every turn.
: VisMemo {
    i h1
    i h2
    VisOut o
}

@ __api_vismemo0 → ( Locked ( Vec VisMemo ) ) { ^ ( locked_new [( Vec VisMemo )] ( vec_new [VisMemo] ) ) }

: ( Locked ( Vec VisMemo ) ) g_api_vismemo ( __api_vismemo0 )

: i API_VIS_MEMO 16

@ __api_vision_on → b {
    : ?Vis cur ( locked_take [? Vis] g_api_vis )
    : b r ( opt_is_some [Vis] cur )
    ( locked_restore [? Vis] g_api_vis cur )
    ^ r
}

: ~ i g_api_style 0
: ~ i g_api_tfmt 1  // how the resident model writes a function call (TOOLS_*)
: ~ b g_api_tools F  // its template takes tools (chat_takes_tools): the web chat offers it MCP tools

// Config for the wizard-started server (`nurllama start`): the default
// model the web UI chats with and the bearer token (empty = open access).
// The conversation history is history.nu's, opened once at startup.
: ~ i g_api_auth 0
: ~ b g_api_loopback T  // the server listens on this machine only (127.x, localhost, ::1)

// The server's text settings: the resident model's name (it changes as
// requests load and unload models), the model store's root, and the
// wizard's default model, bearer token and --weights file.
// Handlers run on many threads, so they live in a Locked struct and are
// read as copies; as plain string globals, a model switch freed the name
// another request was comparing against.
: ApiCfg {
    String name
    String root
    String token
    String model
    String weights  // serve --weights (empty = none)
    b tools  // the loaded model (`name`) takes tools: set with its name
    b sees  // … and has its vision tower: a PNG or JPEG is an image to it
}

@ __api_cfg0 → ( Locked ApiCfg ) {
    ^ ( locked_new [ApiCfg] @ ApiCfg { ( string_new ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) F F } )
}

: ( Locked ApiCfg ) g_api_cfg ( __api_cfg0 )

// Generation and model loads are one at a time — the device is one, and a
// model is one decode state — while the server runs several workers so the
// web UI's log, model list and download progress answer during a long
// generation. Every path that loads or runs the model holds this.
: Mutex g_api_gen ( mutex_new )

// Set (under g_api_gen) once a generation's stream has begun: a failure
// after that has no response of its own to answer on.
: ~ b g_api_opened F

// The API session (apisess.nu) the generation under g_api_gen keeps live
// (-1: none): one that fails is closed before the lock goes, so the next
// request of the session cannot begin first and have it closed under it.
: ~ i g_api_sess -1

// Run `gen` — a generation, or a model load — under g_api_gen. An
// evaluation the device failed is raised as a panic once the model's own
// locks are back (model.nu __lm_with), and any other panic in a load or a
// call into a model gives them back before it goes on (model.nu
// LmGpuHold, __lm_with); it stops here, at the generation's boundary: the
// API session it kept live is closed with no reply, g_api_gen is given
// back on every exit, a streaming route (no handler `recover` covers one)
// does not take the server down, and the cached prompt prefix goes, so
// the next request evaluates from position 0.
// `why`: the panic's message (F: `gen` returned); `opened`: whether its
// stream had begun.
: ApiGenEnd {
    ? String why
    b opened
}

@ __api_gen_locked ( @ v ) gen → ApiGenEnd {
    ( mutex_lock g_api_gen )
    = g_api_opened F
    = g_api_sess -1
    : !v PanicInfo pr ( recover gen )
    : b opened g_api_opened
    : ~ ? String why @ ?String { F }
    ?? pr {
        T _ → {}
        F pi → {
            ? >= g_api_sess 0 { ( apis_end g_api_sess `` 0 0 ) } {}
            = g_api_sess -1
            ( __api_prefix_clear )
            : String wm ( string_from `generation failed: ` )
            ( string_push_str wm ( string_data . pi msg ) )
            ( weblog ( string_data wm ) )
            = why @ ?String { T ( string_clone . pi msg ) }
        }
    }
    // (whatever path the generation took — a failure recovered too: the
    // engine idle again, no remote request on it, nothing to stop)
    ( llm_stage_set LM_IDLE 0 `` )
    ( __api_rem_end )
    ( mutex_unlock g_api_gen )
    ^ @ ApiGenEnd { why opened }
}

// A conversation's delete (and its files') and a branch of it one at a
// time: the history's snapshot isolation would let a branch copy the rows
// of a conversation a delete is removing, and keep files it unlinks.
: Mutex g_web_conv ( mutex_new )

// The wizard's config, kept so a model chosen in the web UI is saved as
// the new default (`nurllama start` sets g_api_persist; a plain `serve`
// does not write the config).
@ __api_nlcfg0 → ( Locked NlConfig ) {
    ^ ( locked_new [NlConfig] @ NlConfig { ( string_new ) ( string_new ) 0 ( string_new ) ( string_new ) ( string_new ) 0 ( string_from `f16` ) ( string_new ) ( string_new ) ( string_new ) F } )
}

: ( Locked NlConfig ) g_api_nlcfg ( __api_nlcfg0 )
: ~ b g_api_persist F

@ api_persist_config b on → v { = g_api_persist on }

// Setting `k` (0 name, 1 root, 2 token, 3 model, 5 weights).
@ __api_cfg_set i k s v → v {
    : ~ ApiCfg c ( locked_take [ApiCfg] g_api_cfg )
    ? == k 0 { = . c name ( string_from v ) } {}
    ? == k 1 { = . c root ( string_from v ) } {}
    ? == k 2 { = . c token ( string_from v ) } {}
    ? == k 3 { = . c model ( string_from v ) } {}
    ? == k 5 { = . c weights ( string_from v ) } {}
    ( locked_restore [ApiCfg] g_api_cfg c )
}

// A copy of setting `k`.
@ __api_cfg_get i k → String {
    : ~ ApiCfg c ( locked_take [ApiCfg] g_api_cfg )
    : ~ String r ( string_new )
    ? == k 0 { = r ( string_from ( string_data . c name ) ) } {}
    ? == k 1 { = r ( string_from ( string_data . c root ) ) } {}
    ? == k 2 { = r ( string_from ( string_data . c token ) ) } {}
    ? == k 3 { = r ( string_from ( string_data . c model ) ) } {}
    ? == k 5 { = r ( string_from ( string_data . c weights ) ) } {}
    ( locked_restore [ApiCfg] g_api_cfg c )
    ^ r
}

@ __api_cfg_name → String { ^ ( __api_cfg_get 0 ) }

@ __api_cfg_root → String { ^ ( __api_cfg_get 1 ) }

@ __api_cfg_token → String { ^ ( __api_cfg_get 2 ) }

@ __api_cfg_model → String { ^ ( __api_cfg_get 3 ) }

@ __api_cfg_weights → String { ^ ( __api_cfg_get 5 ) }

@ __api_set_token s tok → v { ( __api_cfg_set 2 tok ) }

@ __api_set_model s m → v { ( __api_cfg_set 3 m ) }

// The model loaded now (`name`, "" none), whether its template takes tools
// and whether it has its vision tower, set together.
@ __api_set_loaded s name b takes b sees → v {
    : ~ ApiCfg c ( locked_take [ApiCfg] g_api_cfg )
    = . c name ( string_from name )
    = . c tools takes
    = . c sees sees
    ( locked_restore [ApiCfg] g_api_cfg c )
}

// … its name and whether it sees, as they were at one moment.
: ApiLoaded { String name b sees }

@ __api_loaded → ApiLoaded {
    ^ ( locked_apply [ApiCfg ApiLoaded] g_api_cfg \ inout ApiCfg c → ApiLoaded { ^ @ ApiLoaded { ( string_clone . c name ) . c sees } } )
}

// Whether a chat with `model` may be offered tools, asked before the
// generation lock (__web_chat_stream: the MCP servers are started only
// for one that may): the loaded model's own answer when it is that one,
// else its metadata's (chat_takes_tools, as a load decides it); no
// model, F; one whose metadata cannot be read, T — its load will say.
@ __api_model_takes_tools s model → b {
    ? == 0 ( nurl_str_len model ) { ^ F } {}
    : ~ ApiCfg c ( locked_take [ApiCfg] g_api_cfg )
    : b loaded != 0 ( nurl_str_eq ( string_data . c name ) model )
    : b tools . c tools
    ( locked_restore [ApiCfg] g_api_cfg c )
    ? loaded { ^ tools } {}
    : ~ ? String rp ( nl_resolve ( __api_cfg_root ) model )
    ? ( opt_is_some [String] rp ) {} { = rp ( __api_hub_cached model ) }
    ?? rp {
        T path → {
            ?? ( model_meta ( string_data path ) ) {
                T gg → { ^ & != ( chat_style_of gg ) CHAT_PLAIN ( chat_takes_tools gg ) }
                F _e → {}
            }
        }
        F → {}
    }
    ^ T
}

@ api_set_root String root → v { ( __api_cfg_set 1 ( string_data root ) ) }

@ __api_unload → v {
    ( __api_heat_save )
    ( __api_prefix_clear )
    ( locked_set [? Vis] g_api_vis @ ?Vis { F } )
    // (an image's rows are the projector's: another model's differ)
    ( locked_set [( Vec VisMemo )] g_api_vismemo ( vec_new [VisMemo] ) )
    ( locked_set [? Llm] g_api_llm @ ?Llm { F } )
    ( __api_set_loaded `` F F )
}

// ── before the first request ────────────────────────────────────────
//
// `nurllama start` loads its model as the server starts, and a model that
// streams its experts has its cache filled while no request runs (model.nu:
// llm_warm), so the first prompt finds what a later one would. (The config's
// `preload` false: nothing before somebody asks.)

// What a model's prompts used of its experts, kept from one run to the next:
// a file a model under the store — the end of its name, as far as a file's may
// say it and be long, and a part of that name's hash: two names never share one.
@ __api_heat_path s name → String {
    : String file ( string_new )
    : String nm ( string_from name )
    : ~ i k ? > ( string_len nm ) 120 - ( string_len nm ) 120 0
    ~ < k ( string_len nm ) {
        : i c ( string_get nm k )
        ( string_push_char file ? | | & >= c 48 <= c 57 & >= c 65 <= c 90 | & >= c 97 <= c 122 | == c 45 == c 46 c 95 )
        = k + k 1
    }
    ( string_push_char file 45 )
    ( string_push_str file ( string_data ( string_substr ( sha256_hex name ) 0 16 ) ) )
    ( string_push_str file `.heat` )
    : String dir ( path_join ( string_data ( __api_cfg_root ) ) `heat` )
    ^ ( path_join ( string_data dir ) ( string_data file ) )
}

@ __api_heat_save → v {
    ?? ( __api_llm_opt ) {
        T m → {
            ? > ( llm_expert_slots m ) 0 {
                : String dir ( path_join ( string_data ( __api_cfg_root ) ) `heat` )
                : !v IoErr _d ( dir_create_all ( string_data dir ) )
                : b _s ( llm_heat_save m ( string_data ( __api_heat_path ( string_data ( __api_cfg_name ) ) ) ) )
            } {}
        }
        F → {}
    }
}

// The thread that does it: the model, then its cache a step at a time, each
// under g_api_gen — a request waits for one step, a tenth of a second at the
// most — until the cache is full, a prompt has said better what it is to hold
// (experts.nu: xc_plan_over), or somebody chose another model.
@ __api_warm_due String model → b {
    ? ( nurl_str_eq ( string_data ( __api_cfg_model ) ) ( string_data model ) ) {} { ^ F }
    ^ | ! ( __api_resident ) != 0 ( nurl_str_eq ( string_data ( __api_cfg_name ) ) ( string_data model ) )
}

@ __api_warmer String model → v {
    : i t0 ( monotonic_ns )
    : ~ i st LM_WARM_MORE
    : ~ i steps 0
    ~ & != st LM_WARM_DONE != st LM_WARM_OFF {
        : ( Locked i ) box ( locked_new [i] LM_WARM_OFF )
        : ( Locked i ) out ( Locked_share [i] box )
        : ApiGenEnd _e ( __api_gen_locked \ → v {
            ? ( __api_warm_due model ) {} { ^ }
            ? | > steps 0 == ( string_len ( __api_ensure ( string_data model ) ) ) 0 {
                ?? ( __api_llm_opt ) {
                    T m → {
                        : b _b ( llm_bind_thread m )
                        ( locked_set [i] out ( llm_warm m ) )
                    }
                    F → {}
                }
            } {}
        } )
        = st ( locked_get [i] box )
        ? == st LM_WARM_MORE { = steps + steps 1 } {}
        ( sleep_ms ? == st LM_WARM_WAIT 50 2 )
    }
    ? & > steps 0 == st LM_WARM_DONE {
        : String m ( string_from `the expert cache is filled: ` )
        ( __api_push_secs m ( elapsed_ms_since t0 ) )
        ( string_push_str m ` s` )
        ( weblog ( string_data m ) )
    } {}
}

@ __api_warm_start String model → v {
    : ( @ v ) body \ → v { ( __api_warmer model ) }
    ?? ( thread_spawn_owned body ) { T t → { ( thread_detach t ) } F _ → {} }
}

// serve --weights: when set, every model this server opens takes its
// tensors from this safetensors file instead of the GGUF's own (the GGUF
// still supplies the hyperparameters and the tokenizer) — the API twin of
// `run --weights`, for serving a finetuned/merged checkpoint. Empty = none.
@ api_set_weights s w → v { ( __api_cfg_set 5 w ) }

// One more owner of the resident model (a handler runs after __api_ensure
// loaded it).
@ __api_llm → Llm {
    : ?Llm cur ( locked_take [? Llm] g_api_llm )
    : ~ ? Llm out @ ?Llm { F }
    ?? cur { T m → { = out @ ?Llm { T ( Llm_share m ) } } F → {} }
    ( locked_restore [? Llm] g_api_llm cur )
    ?? out {
        T m → { ^ m }
        F → { ( nurl_panic `nurllama: no model is resident` ) }
    }
}

// One more owner of the resident model, F when none is — taken in one
// step, so a model switch in between cannot leave a reader without one.
@ __api_llm_opt → ?Llm {
    : ?Llm cur ( locked_take [? Llm] g_api_llm )
    : ~ ? Llm out @ ?Llm { F }
    ?? cur { T m → { = out @ ?Llm { T ( Llm_share m ) } } F → {} }
    ( locked_restore [? Llm] g_api_llm cur )
    ^ out
}

// The resident model's context (0: none is resident).
@ __api_n_ctx → i {
    ?? ( __api_llm_opt ) {
        T m → { ^ ( llm_n_ctx m ) }
        F → { ^ 0 }
    }
}

@ __api_resident → b {
    : ?Llm cur ( locked_take [? Llm] g_api_llm )
    : b r ( opt_is_some [Llm] cur )
    ( locked_restore [? Llm] g_api_llm cur )
    ^ r
}

// Load `name` unless it is already resident. Empty error = success.
@ __api_ensure s name → String {
    ? & ( __api_resident ) != 0 ( nurl_str_eq ( string_data ( __api_cfg_name ) ) name ) {
        : b _b ( llm_bind_thread ( __api_llm ) )
        ^ ( string_new )
    } {}
    ? ( __api_resident ) {
        : String was ( __api_cfg_name )
        : String um ( string_from `unloading ` )
        ( string_push_str um ( string_data ( __api_disp ( string_data was ) ) ) )
        ( weblog ( string_data um ) )
    } {}
    ( __api_unload )
    : String rootS ( __api_cfg_root )
    // a local file or a `nurllama pull` name, else a model in hub's cache
    // (the web UI names those by their hub ref: org/repo@rev/file.gguf)
    : ~ ? String rp ( nl_resolve rootS name )
    ? ( opt_is_some [String] rp ) {} { = rp ( __api_hub_cached name ) }
    ?? rp {
        T path → {
            : String lm ( string_from `loading ` )
            ( string_push_str lm ( string_data ( __api_disp name ) ) )
            ( string_push_str lm ` …` )
            ( weblog ( string_data lm ) )
            : i t0 ( monotonic_ns )
            // the chat style comes from the model's own metadata
            : ~ i style CHAT_PLAIN
            : ~ i tfmt TOOLS_JSON
            : ~ b takes F
            : ~ b media F
            ?? ( model_meta ( string_data path ) ) {
                T gg → {
                    = style ( chat_style_of gg )
                    = tfmt ( chat_tool_fmt_of gg )
                    = takes & != style CHAT_PLAIN ( chat_takes_tools gg )
                    = media ( llm_meta_media_ok gg )
                }
                F _e → {}
            }
            // the config's context: 0 the default, -1 as large as the device holds
            : NlConfig ncf ( locked_get [NlConfig] g_api_nlcfg )
            : i wctx . ncf ctx
            : s kvs ( string_data . ncf kv )
            ( llm_set_kv_type ? ( nurl_str_eq kvs `q4` ) 4 ? ( nurl_str_eq kvs `q8` ) 8 16 )
            // the config's devices, unless --gpus / --split were given
            ( llm_gpus_default ( string_data . ncf gpus ) ( string_data . ncf split ) )
            // a vision projector for it: on a device the model does not use
            // when one has room (loaded first, so a model that spreads out
            // sees what is left), else on the model's — its memory then
            // comes off the context. One that wants memory only while it
            // reads an image (`lent`) works beside the model, whose expert
            // cache lends it
            // (none looked for when the model reads no images: an unrelated
            // mmproj beside it takes nothing off its context)
            : ~ String mmdisp ( string_new )
            : ?String mmp ? media ( __api_mmproj name path mmdisp ) @ ?String { F }
            : ~ b vis_done F
            ?? mmp {
                T mp → {
                    : VisNeed need ( vis_need ( string_data mp ) )
                    ? . need lent {} {
                        : GpuKit sk ( llm_spare_kit + . need bytes 268435456 )
                        // (a spare device that cannot take it after all: the
                        // model's device, its memory off the context)
                        ? ( gk_ok sk ) { = vis_done ( __api_vis_open sk T mp mmdisp ) } {}
                    }
                    ? vis_done {} { ( llm_set_reserve . need bytes . need lent ) }
                }
                F → {}
            }
            // the MTP block of a model that has it apart: --mtp's, the
            // config's, else the one beside it or pulled with it
            : ~ String mtpdisp ( string_new )
            : ~ b mtpasked F
            : String mtpf ( nl_mtp_for name path ( string_data . ncf mtp ) mtpdisp mtpasked )
            ( llm_set_mtp_file ( string_data mtpf ) | mtpasked ( dec_k_asked -1 ) )
            ( llm_stage_set LM_LOADING 0 ( string_data ( __api_disp name ) ) )
            : !Llm String lr ? > ( nurl_str_len ( string_data ( __api_cfg_weights ) ) ) 0
            ( llm_open_st ( string_data path ) ( string_data ( __api_cfg_weights ) ) wctx )
            ( llm_open ( string_data path ) wctx )
            ( llm_stage_set LM_IDLE 0 `` )
            ( llm_set_reserve 0 F )
            ?? lr {
                T m → {
                    : String dm ( string_from `loaded ` )
                    ( string_push_str dm ( string_data ( __api_disp name ) ) )
                    ( string_push_str dm ` in ` )
                    ( __api_push_secs dm ( elapsed_ms_since t0 ) )
                    ( string_push_str dm ` s, ` )
                    ( string_push_int dm / ( llm_dev_bytes m ) 1048576 )
                    ( string_push_str dm ` MiB on the device, context ` )
                    ( string_push_int dm ( llm_n_ctx m ) )
                    // (a MoE streaming its routed experts: how many stay up)
                    ? > ( llm_expert_slots m ) 0 {
                        ( string_push_str dm `, experts ` ) ( string_push_int dm ( llm_expert_slots m ) )
                        ( string_push_str dm `/` ) ( string_push_int dm ( llm_expert_count m ) ) ( string_push_str dm ` on the device` )
                    } {}
                    ( weblog ( string_data dm ) )
                    ? & ( llm_mtp_on m ) > ( string_len mtpf ) 0 {
                        : String mm ( string_from `drafts with the MTP file ` )
                        ( string_push_str mm ( string_data mtpdisp ) )
                        ( weblog ( string_data mm ) )
                    } {}
                    // the MTP block's KV through every prefill, for the decoder's drafts
                    ( llm_mtp_fill m > ( dec_k_for m ) 0 )
                    ? vis_done { ( __api_vis_check m ) } { ?? mmp { T mp → { ( __api_vis_load m mp mmdisp ) } F → {} } }
                    : b _rb ( llm_bind_thread m )
                    ( locked_set [? Llm] g_api_llm @ ?Llm { T ( Llm_share m ) } )
                    = g_api_style style
                    = g_api_tfmt tfmt
                    = g_api_tools takes
                    ( __api_set_loaded name takes ( __api_vision_on ) )
                    : b _ht ( llm_heat_load m ( string_data ( __api_heat_path name ) ) )
                    ^ ( string_new )
                }
                F e → {
                    : String fm ( string_from `load failed: ` )
                    ( string_push_str fm ( string_data e ) )
                    ( weblog ( string_data fm ) )
                    ^ e
                }
            }
        }
        F → {
            : String msg ( string_from `model '` )
            ( string_push_str msg name )
            ( string_push_str msg `' not found — not a local file and not a stored name (nurllama list; nurllama pull hf.co/ORG/REPO/FILE.gguf)` )
            ^ msg
        }
    }
}

// The vision projector (mmproj) for model `name` at `path`, if there is
// one: NURLLAMA_MMPROJ (a file, or `off`); an mmproj*.gguf beside the model
// file; or, for a model in hub's cache, one of the same repository and
// revision cached there (sidecar.nu) — fetched from it first when the
// repository keeps one and none is cached. Of several, the widest: BF16,
// F16, F32, the rest.
@ __api_mmproj s name String path inout String disp → ?String {
    ?? ( env_get `NURLLAMA_MMPROJ` ) {
        T v → {
            ? | == 0 ( string_len v ) != 0 ( nurl_str_eq ( string_data v ) `off` ) { ^ @ ?String { F } } {}
            ? ( file_exists ( string_data v ) ) {
                = disp ( path_basename ( string_data v ) )
                ^ @ ?String { T ( string_clone v ) }
            } {}
            : String wm ( string_from `NURLLAMA_MMPROJ names no file: ` ) ( string_push_str wm ( string_data v ) )
            ( weblog ( string_data wm ) )
            ^ @ ?String { F }
        }
        F → {}
    }
    ?? ( nl_sidecar name path `mmproj` disp ) { T f → { ^ @ ?String { T f } } F → {} }
    // (none at hand, and the model is a repository's: the projector it
    // keeps for it — at its root, for a repository of several
    // quantisations — fetched now, once; the model runs without it if not)
    : String vref ( nl_mmproj_ref name path )
    ? == ( string_len vref ) 0 { ^ @ ?String { F } } {}
    : String vm ( string_from `fetching its vision projector: ` )
    ( string_push_str vm ( string_data vref ) )
    ( weblog ( string_data vm ) )
    ?? ( hub_get ( string_data vref ) ) {
        T _p → {}
        F e → {
            : String ve ( string_from `the vision projector did not download (the model runs, but sees no images): ` )
            ( string_push_str ve ( string_data e ) )
            ( weblog ( string_data ve ) )
            ^ @ ?String { F }
        }
    }
    ^ ( nl_sidecar name path `mmproj` disp )
}

// The projector at `mp` as model m's vision tower, on the model's own
// device (logged either way).
@ __api_vis_load Llm m String mp String disp → v {
    ? ( llm_media_ok m ) {} {
        : String nm ( string_from `vision projector ` ) ( string_push_str nm ( string_data disp ) ) ( string_push_str nm ` not used: this model reads no images` )
        ( weblog ( string_data nm ) )
        ^
    }
    : b _ok ( __api_vis_open ( llm_kit m ) ( llm_warp m ) mp disp )
    ( __api_vis_check m )
}

// The projector at `mp` onto `kit` as the vision tower (logged); T when
// it loaded.
@ __api_vis_open GpuKit kit b warp String mp String disp → b {
    ?? ( vis_open kit warp ( string_data mp ) ) {
        T v → {
            : String lm ( string_from `vision: ` )
            ( string_push_str lm ( string_data disp ) ) ( string_push_str lm ` on ` )
            ( string_push_str lm ( gk_device_name kit ) ) ( string_push_str lm `, ` )
            ( string_push_int lm / . v dev_bytes 1048576 ) ( string_push_str lm ` MiB, up to ` )
            ( string_push_int lm . v max_tok ) ( string_push_str lm ` tokens an image` )
            ( weblog ( string_data lm ) )
            ( locked_set [? Vis] g_api_vis @ ?Vis { T v } )
            ^ T
        }
        F e → {
            : String fm ( string_from `vision projector not loaded: ` ) ( string_push_str fm ( string_data e ) )
            ( weblog ( string_data fm ) )
            ^ F
        }
    }
}

// The vision tower loaded, kept only when model m takes its rows.
@ __api_vis_check Llm m → v {
    : ?Vis cur ( locked_take [? Vis] g_api_vis )
    : ~ b keep F
    : ~ s why ``
    ?? cur {
        T v → {
            ? ( llm_media_ok m ) {
                ? == . v proj ( llm_n_embd m ) { = keep T } { = why `its rows are not the model's width` }
            } { = why `this model reads no images` }
        }
        F → { = keep T }
    }
    ? keep { ( locked_restore [? Vis] g_api_vis cur ) } {
        ( locked_restore [? Vis] g_api_vis @ ?Vis { F } )
        : String nm ( string_from `vision projector not used: ` ) ( string_push_str nm why )
        ( weblog ( string_data nm ) )
    }
}

// `ms` as seconds with one decimal ("12.3").
@ __api_push_secs String out i ms → v {
    : i t / ms 100
    ( string_push_int out / t 10 )
    ( string_push_char out 46 )
    ( string_push_int out % t 10 )
}

// How the live log names a model: a file by its file name (the models
// directory's paths are long), anything else as given.
@ __api_disp s name → String {
    ? != 0 ( nurl_str_starts name `/` ) { ^ ( path_basename name ) } {}
    ^ ( string_from name )
}

// The cached file a hub ref names — never fetched here.
@ __api_hub_cached s name → ?String {
    ? == 0 ( nurl_str_len name ) { ^ @ ?String { F } } {}
    ?? ( hub_path name ) {
        T bp → { ? ( file_exists ( string_data bp ) ) { ^ @ ?String { T bp } } {} }
        F → {}
    }
    ^ @ ?String { F }
}

// ── request-body helpers ────────────────────────────────────────────

@ __api_body_json HttpRequest req → !Json JsonError {
    : String txt ( bytes_to_str . req body )
    : !Json JsonError r ( json_parse ( string_data txt ) )
    ^ r
}

@ __api_str Json j s key s def → String {
    ?? ( json_obj_get j key ) {
        T v → { ^ ( string_from ( json_str_data v ) ) }
        F → { ^ ( string_from def ) }
    }
}

@ __api_bool Json j s key b def → b {
    ?? ( json_obj_get j key ) {
        T v → { ^ ? ( json_is_bool v ) ( json_bool_val v ) def }
        F → { ^ def }
    }
}

// The loops a request asks a looped model for: `num_loops`, in ollama's
// `options`, or as the model's own page has it for vLLM, in `vllm_xargs`. 0
// not said.
@ __api_loops Json j → i {
    : i a ( __api_opt_i j `num_loops` ( __api_num_i j `num_loops` 0 ) )
    ?? ( json_obj_get j `vllm_xargs` ) { T x → { ^ ( __api_num_i x `num_loops` a ) } F → { ^ a } }
}

// options.<key>, ollama's nesting
@ __api_opt_i Json j s key i def → i {
    ?? ( json_obj_get j `options` ) {
        T o → {
            ?? ( json_obj_get o key ) {
                T v → {
                    ?? ( json_num_as_i v ) {
                        T n → { ^ n }
                        F → { ^ def }
                    }
                }
                F → { ^ def }
            }
        }
        F → { ^ def }
    }
}

@ __api_opt_f Json j s key f def → f {
    ?? ( json_obj_get j `options` ) {
        T o → {
            ?? ( json_obj_get o key ) {
                T v → {
                    ?? ( json_num_as_f v ) {
                        T x → { ^ x }
                        F → { ^ def }
                    }
                }
                F → { ^ def }
            }
        }
        F → { ^ def }
    }
}

// ── NDJSON frames ───────────────────────────────────────────────────

// A chat frame's piece is the answer's, or with `thinking` the reasoning's
// (ollama's message.thinking).
@ __api_frame_token s model s field s piece b thinking → String {
    : Json j ( json_obj_new )
    : b _1 ( json_obj_set j `model` ( json_str_lit model ) )
    ? ( nurl_str_eq field `response` ) {
        : b _2 ( json_obj_set j `response` ( json_str_lit piece ) )
    } {
        : Json msg ( json_obj_new )
        : b _3 ( json_obj_set msg `role` ( json_str_lit `assistant` ) )
        : b _4 ( json_obj_set msg `content` ( json_str_lit ? thinking `` piece ) )
        ? thinking { : b _t ( json_obj_set msg `thinking` ( json_str_lit piece ) ) } {}
        : b _5 ( json_obj_set j `message` msg )
    }
    : b _6 ( json_obj_set j `done` ( json_bool F ) )
    : String out ( json_stringify j )
    ( string_push_char out 10 )
    ^ out
}

// `thinking`: the whole reasoning, on a non-streamed chat reply that had one.
// (ollama's timings, in nanoseconds, as its clients read the speed from
// them: `pns` the prompt's evaluation, `gns` the generation, `lns` the
// model load the request waited for, `tns` the whole request)
@ __api_frame_done s model s field i nprompt i neval b with_text s finish s full b has_think s thinking i pns i gns i lns i tns → String {
    : Json j ( json_obj_new )
    : b _1 ( json_obj_set j `model` ( json_str_lit model ) )
    ? ( nurl_str_eq field `response` ) {
        : b _2 ( json_obj_set j `response` ( json_str_lit ? with_text full `` ) )
    } {
        : Json msg ( json_obj_new )
        : b _3 ( json_obj_set msg `role` ( json_str_lit `assistant` ) )
        : b _4 ( json_obj_set msg `content` ( json_str_lit ? with_text full `` ) )
        ? & with_text has_think { : b _t ( json_obj_set msg `thinking` ( json_str_lit thinking ) ) } {}
        : b _5 ( json_obj_set j `message` msg )
    }
    : b _6 ( json_obj_set j `done` ( json_bool T ) )
    : b _7 ( json_obj_set j `done_reason` ( json_str_lit finish ) )
    : b _8 ( json_obj_set j `prompt_eval_count` ( json_int nprompt ) )
    : b _9 ( json_obj_set j `eval_count` ( json_int neval ) )
    // (never 0: a client divides by them)
    : b _10 ( json_obj_set j `prompt_eval_duration` ( json_int ? > pns 0 pns 1 ) )
    : b _11 ( json_obj_set j `eval_duration` ( json_int ? > gns 0 gns 1 ) )
    : b _12 ( json_obj_set j `load_duration` ( json_int lns ) )
    : b _13 ( json_obj_set j `total_duration` ( json_int ? > tns 0 tns 1 ) )
    : String out ( json_stringify j )
    ( string_push_char out 10 )
    ^ out
}

@ __api_write_str TcpConn c String s → b {
    : ( Vec u ) b2 ( bytes_from_str ( string_data s ) )
    : !v NetErr r ( response_write_chunk c b2 )
    : ~ b ok T
    ?? r { T _ → {} F _ → { = ok F } }
    ^ ok
}

@ __api_begin_ndjson TcpConn c → b {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `Content-Type` `application/x-ndjson` ) )
    : !v NetErr r ( response_begin_chunked c 200 hs )
    : ~ b ok T
    ?? r { T _ → {} F _ → { = ok F } }
    ^ ok
}

// ── the wire protocols ──────────────────────────────────────────────
//
// ONE generation loop (__api_generate) serves every endpoint; what differs
// is only how its text goes out:
//   API_OLLAMA_GEN   POST /api/generate          NDJSON frames, `response`
//   API_OLLAMA_CHAT  POST /api/chat              NDJSON frames, `message`
//   API_OAI_CHAT     POST /v1/chat/completions   SSE chat.completion.chunk
//                                                events, or one chat.completion
//   API_OAI_TEXT     POST /v1/completions        SSE / one text_completion
// so a stop sequence, a chat dialect's terminator, a token that ends inside
// a UTF-8 character or the context running out behave the same whichever
// protocol asked.
: i API_OLLAMA_GEN 0
: i API_OLLAMA_CHAT 1
: i API_OAI_CHAT 2
: i API_OAI_TEXT 3
// the web UI's own stream (POST /web/chat/stream): NDJSON frames
//   {"t":"start","conversation_id":N,"model":…,"prompt_tokens":N}
//   {"t":"think","d":piece}   reasoning, as it is generated
//   {"t":"text","d":piece}    the answer
//   {"t":"done","finish":…,"tokens":N,"prompt_ms":N,"gen_ms":N}
: i API_WEB 4

@ __api_is_oai i proto → b { ^ | == proto API_OAI_CHAT == proto API_OAI_TEXT }

// One web-stream frame.
@ __web_frame Json j → String {
    : String out ( json_stringify j )
    ( string_push_char out 10 )
    ^ out
}

@ __web_piece s t s d → String {
    : Json j ( json_obj_new )
    : b _1 ( json_obj_set j `t` ( json_str_lit t ) )
    : b _2 ( json_obj_set j `d` ( json_str_lit d ) )
    ^ ( __web_frame j )
}

// One generation request, whatever protocol it came in.
: GenReq {
    i proto
    String model
    String prompt
    b stream
    i npredict  // tokens at most; ≤ 0 = until the turn or the context ends
    i least  // tokens at least: the turn does not end before
    f temp
    i topk  // ≤ 0: no top-k filter
    f topp
    i seed
    ( Vec String ) stops  // generation ends at the first; it is not emitted
    b usage  // OpenAI stream_options.include_usage
    String id  // OpenAI: chatcmpl-… / cmpl-…
    i created  // OpenAI: unix seconds
    // A chat reply's reasoning goes apart from its answer (__api_think_split);
    // `think_open`: the prompt leaves the reply inside a <think> block;
    // `style` the chat dialect, whose tags the reasoning is written in
    b split
    b think_open
    i style
    i conv  // the web UI's conversation (API_WEB)
    i nprompt  // set by __api_generate
    i prompt_ms
    // OpenAI tools: the function calls the reply writes are its tool_calls
    // (chat_parse_tools), held back from the streamed content; `prefill`
    // the text the prompt already began the reply with (chat_tool_prefill);
    // `parallel` F: only the first call is returned; `only` the function the
    // caller chose (empty: any)
    b tools_on
    Json tools
    String prefill
    b parallel
    String only
    // the logits adjustments (src/lproc.nu) and what the reply carries
    f presence
    f frequency
    ( Vec i ) bias_id
    ( Vec f ) bias_v
    b json  // response_format: the answer is JSON
    b obj_only  // … a JSON object
    i ntop  // logprobs: -1 none, else the alternatives each
    i n  // choices
    i choice  // the one being generated
    i sess  // the API session watching it (src/apisess.nu; -1: none)
    i umsg  // the web UI's stored user turn (API_WEB)
    i ctx_prompt  // set by __api_generate: the whole prompt's tokens
    i ctx_out  // … and the tokens generated
    // ollama's timings (ns): the request's start, the model load it waited
    // for, the prompt's evaluation (set by __api_generate)
    i t_req
    i load_ns
    i prompt_ns
    // the images the prompt's placeholders (ImgToks) stand for, in
    // order (their files' bytes: PNG or JPEG)
    ( Vec ( Vec u ) ) images
    // the web chat's MCP tools (__web_stream_gen): `more` a reply's calls
    // are run and the reply goes on — the stream stays open and `called`
    // says so; `round` the rounds before (> 0: the stream is open);
    // `note` the start frame's word on the tools; `steps` the rounds'
    // messages (each reply that called, each result), kept with the reply
    b more
    b called
    i round
    String note
    Json steps
    i loops  // how often a looped model runs its middle layers (0: as it was started)
}

// An error in the asking protocol's shape — ollama's {"error": msg}, or
// OpenAI's {"error": {message, type, param, code}} (`code` may be empty).
@ __api_error_body i proto i status s msg s code → String {
    : Json j ( json_obj_new )
    ? ( __api_is_oai proto ) {
        : Json e ( json_obj_new )
        : b _1 ( json_obj_set e `message` ( json_str_lit msg ) )
        : s ty ? == status 401 `authentication_error` ? >= status 500 `server_error` `invalid_request_error`
        : b _2 ( json_obj_set e `type` ( json_str_lit ty ) )
        : b _3 ( json_obj_set e `param` ( json_null ) )
        : b _4 ( json_obj_set e `code` ? > ( nurl_str_len code ) 0 ( json_str_lit code ) ( json_null ) )
        : b _5 ( json_obj_set j `error` e )
    } {
        : b _6 ( json_obj_set j `error` ( json_str_lit msg ) )
    }
    : String txt ( json_stringify j )
    ( string_push_char txt 10 )
    ^ txt
}

@ __api_error_chunked TcpConn c i proto i status s msg s code → b {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `Content-Type` `application/json` ) )
    : !v NetErr r ( response_begin_chunked c status hs )
    ?? r { T _ → {} F _ → { ^ T } }
    : b _w ( __api_write_str c ( __api_error_body proto status msg code ) )
    : !v NetErr _e ( response_end_chunked c )
    ^ T
}

// A request refused before it generates: its error response — or, when
// its stream is open already (a web chat's later round), an error frame
// that ends it.
@ __api_fail TcpConn c GenReq rq i status s msg s code → b {
    ? > . rq round 0 {
        : Json j ( json_obj_new )
        : b _1 ( json_obj_set j `error` ( json_str_lit msg ) )
        : b _2 ( __api_write_str c ( __web_frame j ) )
        : !v NetErr _e ( response_end_chunked c )
        ^ T
    } {}
    ^ ( __api_error_chunked c . rq proto status msg code )
}

// The same error as a plain response (the non-streaming routes).
@ __api_error_resp i proto i status s msg s code → HttpResponse {
    : HttpResponse resp ( response_new status )
    ( response_set_header resp `Content-Type` `application/json` )
    ( response_set_body_str resp ( string_data ( __api_error_body proto status msg code ) ) )
    ^ resp
}

// ── OpenAI frames ───────────────────────────────────────────────────

// The fields every OpenAI completion object starts with.
@ __oai_head GenReq rq s object → Json {
    : Json j ( json_obj_new )
    : b _1 ( json_obj_set j `id` ( json_str_lit ( string_data . rq id ) ) )
    : b _2 ( json_obj_set j `object` ( json_str_lit object ) )
    : b _3 ( json_obj_set j `created` ( json_int . rq created ) )
    : b _4 ( json_obj_set j `model` ( json_str_lit ( string_data . rq model ) ) )
    ^ j
}

// OpenAI's usage: `nprompt` the whole prompt's tokens, `cached` those of
// them the server did not evaluate again (prompt_tokens_details).
@ __oai_usage i nprompt i neval i cached → Json {
    : Json u ( json_obj_new )
    : b _1 ( json_obj_set u `prompt_tokens` ( json_int nprompt ) )
    : b _2 ( json_obj_set u `completion_tokens` ( json_int neval ) )
    : b _3 ( json_obj_set u `total_tokens` ( json_int + nprompt neval ) )
    : Json d ( json_obj_new )
    : b _4 ( json_obj_set d `cached_tokens` ( json_int ? > cached 0 cached 0 ) )
    : b _5 ( json_obj_set u `prompt_tokens_details` d )
    ^ u
}

// A reply's calls as OpenAI's tool_calls array (a streamed delta's
// entries carry their index).
@ __oai_tool_calls ( Vec ToolCall ) calls b indexed → Json {
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] calls ) {
        : ToolCall tc ( vec_at [ToolCall] calls k )
        : Json o ( json_obj_new )
        ? indexed { : b _0 ( json_obj_set o `index` ( json_int k ) ) } {}
        : b _1 ( json_obj_set o `id` ( json_str_lit ( string_data . tc id ) ) )
        : b _2 ( json_obj_set o `type` ( json_str_lit `function` ) )
        : Json f ( json_obj_new )
        : b _3 ( json_obj_set f `name` ( json_str_lit ( string_data . tc name ) ) )
        : b _4 ( json_obj_set f `arguments` ( json_str_lit ( string_data . tc args ) ) )
        : b _5 ( json_obj_set o `function` f )
        : b _6 ( json_arr_push arr o )
        = k + k 1
    }
    ^ arr
}

// The finished reply's calls (none when the request offered no tools):
// each given an id, and only those it asked for (chat_calls_asked).
@ __api_reply_tools GenReq rq String answer → ToolParse {
    ? . rq tools_on {} { ^ @ ToolParse { ( string_clone answer ) ( vec_new [ToolCall] ) } }
    // (the answer already starts with a forced call's prefill: `full` does)
    : ~ ToolParse tp ( chat_parse_tools . rq style answer . rq tools )
    // (OpenAI's clients look a call's name up among the functions they sent;
    // the web chat answers a call to another itself)
    ? ( __api_is_oai . rq proto ) { = tp ( chat_calls_offered tp . rq tools ) } {}
    : ( Vec ToolCall ) asked ( chat_calls_asked . tp calls ( string_data . rq only ) . rq parallel )
    : ~ ( Vec ToolCall ) out ( vec_new [ToolCall] )
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] asked ) {
        : ToolCall tc ( vec_at [ToolCall] asked k )
        : ~ String id ( string_from `call_` )
        : String u ( uuid_v4 )
        : ~ i p 0
        ~ < p ( string_len u ) {
            : i ch ( string_get u p )
            ? != ch 45 { ( string_push_char id ch ) } {}
            = p + p 1
        }
        ( vec_push [ToolCall] out @ ToolCall { id ( string_clone . tc name ) ( string_clone . tc args ) } )
        = k + k 1
    }
    ^ @ ToolParse { ( string_clone . tp content ) out }
}

// `data: <obj>\n\n` — one server-sent event.
@ __oai_event Json j → String {
    : String out ( string_from `data: ` )
    : String txt ( json_stringify j )
    ( string_push_str out ( string_data txt ) )
    ( string_push_str out `\n\n` )
    ^ out
}

// One streamed chunk: `text` as the delta (chat) or the text (completions);
// `role` puts the assistant role on a chat delta (the first chunk); a
// non-empty `finish` closes the choice (its delta is then empty);
// `reasoning`: the text is the reasoning's (delta.reasoning_content, the
// field DeepSeek's API, vLLM and llama.cpp's server use).
@ __oai_chunk GenReq rq s text b role s finish b reasoning → String {
    : b chat == . rq proto API_OAI_CHAT
    : Json j ( __oai_head rq ? chat `chat.completion.chunk` `text_completion` )
    : Json ch ( json_obj_new )
    : b _1 ( json_obj_set ch `index` ( json_int . rq choice ) )
    : b fin > ( nurl_str_len finish ) 0
    ? chat {
        : Json d ( json_obj_new )
        ? role { : b _2 ( json_obj_set d `role` ( json_str_lit `assistant` ) ) } {}
        ? fin {} { : b _3 ( json_obj_set d ? reasoning `reasoning_content` `content` ( json_str_lit text ) ) }
        : b _4 ( json_obj_set ch `delta` d )
    } {
        : b _5 ( json_obj_set ch `text` ( json_str_lit text ) )
    }
    : b _6 ( json_obj_set ch `logprobs` ( json_null ) )
    : b _7 ( json_obj_set ch `finish_reason` ? fin ( json_str_lit finish ) ( json_null ) )
    : Json arr ( json_arr_new )
    : b _8 ( json_arr_push arr ch )
    : b _9 ( json_obj_set j `choices` arr )
    // with include_usage every chunk carries `usage: null`; the counts
    // come in a chunk of their own at the end
    ? . rq usage { : b _a ( json_obj_set j `usage` ( json_null ) ) } {}
    ^ ( __oai_event j )
}

// ── the generation loop ─────────────────────────────────────────────

// How far a reply's text has been read for what cuts it: where its reasoning
// opens and closes, where a stop sequence or a call begins. A token of the
// stream is looked at then, not the reply before it. For one text that only
// grows: a text cut short is read anew (_cut_scan_new).
: CutScan {
    i phase  // CUT_START … CUT_ANSWER
    i at  // read to here in this phase; CUT_ANSWER: the answer's first visible byte
    b has  // there is reasoning: full[rs, re) once it is closed
    i rs
    i re
    i stops  // no stop sequence begins before here
    i calls  // no call begins before here
    i blank  // full[blank, blank_end) is white space, and nothing else was
    i blank_end  // behind it when it was read
}
: i CUT_START 0  // white space, or the start of a <think>
: i CUT_THINK 1  // inside the block
: i CUT_CLOSED 2  // white space behind it
: i CUT_ANSWER 3

@ _cut_scan_new → CutScan { ^ @ CutScan { CUT_START 0 F 0 0 0 0 0 0 } }

@ __api_find String full i from s what → i { ^ ( slice_find_bytes ( string_bytes full ) from ( slice_of_str what ) ) }

// Where a search for something of `len` bytes goes on in a text of `n` that
// it was not found in at or after `from`: it may have begun in the last bytes.
@ __api_go_on i from i n i len → i { ^ ? > + from len + n 1 from - + n 1 len }

// Where the first stop sequence starts in `full` at or after `from`, or -1.
@ __api_stop_at String full i from ( Vec String ) stops inout CutScan sc → i {
    : i lo ? > . sc stops from . sc stops from
    : ~ i best -1
    : ~ i longest 1
    : ~ i k 0
    ~ < k ( vec_len [String] stops ) {
        : s sp ( string_data ( vec_at [String] stops k ) )
        : i sl ( nurl_str_len sp )
        ? > sl 0 {
            ? > sl longest { = longest sl } {}
            : i at ( __api_find full lo sp )
            ? & >= at 0 | < best 0 < at best { = best at } {}
        } {}
        = k + k 1
    }
    = . sc stops ? < best 0 ( __api_go_on lo ( string_len full ) longest ) best
    ^ best
}

// Where a chat reply's reasoning and answer lie in its text so far: the
// reasoning is full[rs, re), the answer full[cs …) — cs = -1 while the
// reasoning is still open. `has`: there is reasoning at all; `undecided`:
// the text so far (whitespace, or the start of `<think>`) may still open a
// block, and nothing of it can be sent yet. A reply is inside a block from
// its first byte when the prompt left it there (`open` — GLM's templates
// end the prompt with <think>), or when it opens one itself, first thing;
// the block closes at the first `</think>`. The tags are the chat
// dialect's (`style`: chat_think_open / chat_think_close — gemma4's thought
// channel). Without `split` — a raw completion — all of it is answer. The
// text alone decides, read in one go or as it grew (`sc`): the stream and
// the whole reply cut it the same way.
: ThinkSplit {
    i rs
    i re
    i cs
    b has
    b undecided
}

@ __api_think_split String full b split b open i style inout CutScan sc → ThinkSplit {
    ? split {} { ^ @ ThinkSplit { 0 0 0 F F } }
    : i n ( string_len full )
    ? == . sc phase CUT_START {
        ~ & < . sc at n != ( is_space ( string_get full . sc at ) ) 0 { = . sc at + . sc at 1 }
        // the opening tag, or as much of it as has come
        : s otag ( chat_think_open style )
        : i ol ? open 0 ( nurl_str_len otag )
        : i lead ? open 0 . sc at
        : ~ i k 0
        ~ & & < k ol < + lead k n == ( string_get full + lead k ) ( nurl_str_get otag k ) { = k + k 1 }
        ? == k ol {
            = . sc has T
            = . sc rs + lead ol
            = . sc at + lead ol
            = . sc phase CUT_THINK
        } {
            ? == + lead k n { ^ @ ThinkSplit { 0 0 -1 F T } } {}
            // (the answer from its first visible byte)
            = . sc phase CUT_ANSWER
        }
    } {}
    ? == . sc phase CUT_THINK {
        : s ctag ( chat_think_close style )
        : i cl ( nurl_str_len ctag )
        : i e ( __api_find full . sc at ctag )
        ? < e 0 {
            = . sc at ( __api_go_on . sc at n cl )
            ^ @ ThinkSplit { . sc rs n -1 T F }
        } {}
        = . sc re e
        = . sc at + e cl
        = . sc phase CUT_CLOSED
    } {}
    // The answer starts at its first visible byte past the block (templates
    // write `</think>\n\n` before it); while only white space has come, it
    // has not started: cs -1 with the block closed (re < n).
    ? == . sc phase CUT_CLOSED {
        ~ & < . sc at n != ( is_space ( string_get full . sc at ) ) 0 { = . sc at + . sc at 1 }
        ? < . sc at n { = . sc phase CUT_ANSWER } { ^ @ ThinkSplit { . sc rs . sc re -1 T F } }
    } {}
    ^ @ ThinkSplit { . sc rs . sc re . sc at . sc has F }
}

// Where the first call of the answer full[from …) opens, or -1.
@ __api_call_at String full i from i style inout CutScan sc → i {
    : s open ( chat_call_open style )
    : i lo ? > . sc calls from . sc calls from
    : i at ( __api_find full lo open )
    = . sc calls ? < at 0 ( __api_go_on lo ( string_len full ) ( nurl_str_len open ) ) at
    ^ at
}

// Where the white space at the end of `full` begins, not before `from`.
@ __api_blank_at String full i from inout CutScan sc → i {
    : i n ( string_len full )
    : ~ i at n
    ~ & > at from != 0 ( is_space ( string_get full - at 1 ) ) {
        // (what was white space when this was asked last)
        = at ? & == at . sc blank_end < . sc blank at . sc blank - at 1
    }
    = . sc blank at
    = . sc blank_end n
    ^ ? < at from from at
}

// How many bytes at the end of `full` (past `from`, which is already out)
// must wait for the next token before they can be sent: a UTF-8 character
// the last token ended inside (byte-level BPE splits CJK and emoji across
// tokens, and half a character is not text a client can show), or the
// start of a stop sequence the next token may complete.
@ __api_hold String full i from ( Vec String ) stops → i {
    : i n ( string_len full )
    : ~ i hold 0
    // an unfinished UTF-8 sequence: its lead byte, and how long it says it is
    : ~ i p - n 1
    : ~ i back 0
    ~ & & >= p from < back 4 == & ( string_get full p ) 192 128 {
        = p - p 1
        = back + back 1
    }
    ? >= p from {
        : i lead ( string_get full p )
        : i need ? < lead 128 1 ? < lead 224 2 ? < lead 240 3 4
        ? < - n p need { = hold - n p } {}
    } {}
    // a proper prefix of a stop sequence
    : ~ i k 0
    ~ < k ( vec_len [String] stops ) {
        : ( Slice u ) sp ( slice_of_str ( string_data ( vec_at [String] stops k ) ) )
        : ~ i len - ( slice_len [u] sp ) 1
        ? > len - n from { = len - n from } {}
        ~ > len hold {
            ? ( slice_bytes_eq ( slice_window [u] ( string_bytes full ) - n len len ) ( slice_prefix [u] sp len ) ) {
                = hold len
                = len 0
            } { = len - len 1 }
        }
        = k + k 1
    }
    ^ hold
}

// Generated bytes as text. A model's tokens are bytes, and nothing makes
// a sequence of them UTF-8 — a byte-level vocabulary can end a character
// and start a wrong one — but both APIs hand out text, inside JSON, which
// must be UTF-8 (RFC 8259 §8.1): every malformed byte becomes U+FFFD (the
// validating decoder's own recovery), well-formed text passes unchanged.
// A streamed piece never ends inside a character (__api_hold), so the
// pieces come out exactly as the whole text does.
@ __api_utf8 String raw → String {
    : ( Slice u ) v ( string_bytes raw )
    : i n ( slice_len [u] v )
    : String out ( string_with_cap n )
    : ~ i p 0
    ~ < p n {
        : Utf8Dec d ( utf8_decode_at v p )
        ( utf8_push_cp out . d cp )
        = p + p ? > . d width 0 . d width 1
    }
    ^ out
}

// Stream full[from, upto) as one piece in the request's protocol — of the
// reasoning, or of the answer.
@ __api_send TcpConn c GenReq rq String full i from i upto b reasoning → b {
    : String piece ( __api_utf8 ( string_substr full from - upto from ) )
    ? == . rq proto API_WEB { ^ ( __api_write_str c ( __web_piece ? reasoning `think` `text` ( string_data piece ) ) ) } {}
    ? ( __api_is_oai . rq proto ) {
        ^ ( __api_write_str c ( __oai_chunk rq ( string_data piece ) F `` reasoning ) )
    } {}
    : s field ? == . rq proto API_OLLAMA_GEN `response` `message`
    ^ ( __api_write_str c ( __api_frame_token ( string_data . rq model ) field ( string_data piece ) reasoning ) )
}

// Append one token's text to the reply `full`; T when a stop sequence in
// the answer (never in the reasoning) has ended it — cut off at the stop.
@ _api_take inout String full s piece b split b open i style ( Vec String ) stops inout CutScan sc → b {
    ( string_push_str full piece )
    // stops are matched from the answer's raw start — right past `</think>`,
    // white space included — never in the reasoning
    : ThinkSplit ts ( __api_think_split full split open style sc )
    ? . ts undecided { ^ F } {}
    : ~ i ans 0
    ? . ts has {
        ? == . ts re ( string_len full ) { ^ F } {}
        = ans + . ts re ( nurl_str_len ( chat_think_close style ) )
    } {}
    : i cut ( __api_stop_at full ans stops sc )
    ? < cut 0 { ^ F } {}
    = full ( string_substr full 0 cut )
    = sc ( _cut_scan_new )
    ^ T
}

// What of `full` can go out now and can no longer change: reasoning
// full[rfrom, rupto) and answer full[cfrom, cupto), each from where the last
// send of it stopped (rsent, csent; -1 = nothing yet — both are moved on).
// While a reasoning block is open, a possible start of `</think>` is held
// back; in the answer, a possible start of a stop sequence; in both, a half
// UTF-8 character. `last`: the reply is over, nothing is held.
: Ready {
    i rfrom
    i rupto
    i cfrom
    i cupto
}

@ _api_ready String full b split b open i style ( Vec String ) stops b last inout i rsent inout i csent inout CutScan sc → Ready {
    : ~ Ready r @ Ready { 0 0 0 0 }
    : ThinkSplit ts ( __api_think_split full split open style sc )
    ? & . ts undecided ! last { ^ r } {}
    : i n ( string_len full )
    ? . ts has {
        ? < rsent 0 { = rsent . ts rs } {}
        : ~ i rup . ts re
        ? & & < . ts cs 0 ! last == . ts re n {
            : ( Vec String ) close ( vec_new [String] )
            ( vec_push [String] close ( string_from ( chat_think_close style ) ) )
            = rup - n ( __api_hold full rsent close )
        } {}
        ? > rup rsent {
            = . r rfrom rsent
            = . r rupto rup
            = rsent rup
        } {}
    } {}
    // (a reply that ends while it might still have opened a block: answer)
    : i cs ? . ts undecided 0 . ts cs
    ? >= cs 0 {
        ? < csent 0 { = csent cs } {}
        // (a stop may begin in the white space before the visible answer:
        // its prefixes are looked for from the answer's raw start)
        : i raw ? . ts has + . ts re ( nurl_str_len ( chat_think_close style ) ) 0
        : i cup ? last n - n ( __api_hold full ? < raw csent raw csent stops )
        ? > cup csent {
            = . r cfrom csent
            = . r cupto cup
            = csent cup
        } {}
    } {}
    ^ r
}

// _api_ready for a reply that may call functions (`cap`): the answer ends
// where a call begins (chat_call_open) — it goes out as tool_calls, not as
// text (and a possible start of one waits, as a stop sequence's does).
@ _api_ready_cap String full b split b open i style ( Vec String ) stops b last b cap inout i rsent inout i csent inout CutScan sc → Ready {
    ? cap {} { ^ ( _api_ready full split open style stops last rsent csent sc ) }
    : ( Vec String ) holds ( vec_clone [String] stops )
    ( vec_push [String] holds ( string_from ( chat_call_open style ) ) )
    : ~ Ready r ( _api_ready full split open style holds last rsent csent sc )
    : ThinkSplit ts ( __api_think_split full split open style sc )
    ? < . ts cs 0 { ^ r } {}
    // the content ends before a call and the white space before it (the
    // parse trims it); while the reply runs, trailing white space waits — a
    // call may follow it
    : i tc ( __api_call_at full . ts cs style sc )
    : ~ i lim ? < tc 0 ? last ( string_len full ) ( __api_blank_at full . ts cs sc ) tc
    ~ & >= tc 0 & > lim . ts cs != 0 ( is_space ( string_get full - lim 1 ) ) { = lim - lim 1 }
    ? > . r cupto lim {
        = . r cupto ? > . r cfrom lim . r cfrom lim
        ? > csent lim { = csent lim } {}
    } {}
    ^ r
}

// Send what _api_ready_cap says can go: the reasoning's piece, then the answer's.
@ __api_flush TcpConn c GenReq rq String full b last b cap inout i rsent inout i csent inout CutScan sc → b {
    : Ready r ( _api_ready_cap full . rq split . rq think_open . rq style . rq stops last cap rsent csent sc )
    ? > . r rupto . r rfrom { ? ( __api_send c rq full . r rfrom . r rupto T ) {} { ^ F } } {}
    ? > . r cupto . r cfrom { ? ( __api_send c rq full . r cfrom . r cupto F ) {} { ^ F } } {}
    ^ T
}

// The finished reply's reasoning and answer, as one non-streamed reply
// gives them (has = it reasoned at all).
: Parts {
    b has
    String reasoning
    String answer
}

@ _api_parts String full b split b open i style → Parts {
    : ~ CutScan sc ( _cut_scan_new )
    : ThinkSplit ts ( __api_think_split full split open style sc )
    : i n ( string_len full )
    : i cs ? . ts undecided 0 . ts cs
    ^ @ Parts {
        . ts has
        ? . ts has ( string_substr full . ts rs - . ts re . ts rs ) ( string_new )
        ? >= cs 0 ( string_substr full cs - n cs ) ( string_new )
    }
}

// Open the response a streaming request is answered on. An OpenAI chat
// stream's first event carries the assistant role and no text.
@ __api_begin_stream TcpConn c GenReq rq → b {
    ? ( __api_is_oai . rq proto ) {
        : ( Vec Header ) hs ( vec_new [Header] )
        ( vec_push [Header] hs ( header_new `Content-Type` `text/event-stream` ) )
        ( vec_push [Header] hs ( header_new `Cache-Control` `no-cache` ) )
        : !v NetErr r ( response_begin_chunked c 200 hs )
        ?? r { T _ → {} F _ → { ^ F } }
        ? == . rq proto API_OAI_CHAT { ^ ( __api_write_str c ( __oai_chunk rq `` T `` F ) ) } {}
        ^ T
    } {}
    ? ( __api_begin_ndjson c ) {} { ^ F }
    ? == . rq proto API_WEB {
        : Json j ( json_obj_new )
        : b _1 ( json_obj_set j `t` ( json_str_lit `start` ) )
        : b _2 ( json_obj_set j `conversation_id` ( json_int . rq conv ) )
        : b _3 ( json_obj_set j `model` ( json_str_lit ( string_data . rq model ) ) )
        : b _4 ( json_obj_set j `prompt_tokens` ( json_int . rq nprompt ) )
        : b _5 ( json_obj_set j `think_open` ( json_bool . rq think_open ) )
        : b _6 ( json_obj_set j `user_message_id` ( json_int . rq umsg ) )
        ? > ( string_len . rq note ) 0 { : b _7 ( json_obj_set j `note` ( json_str_lit ( string_data . rq note ) ) ) } {}
        ^ ( __api_write_str c ( __web_frame j ) )
    } {}
    ^ T
}

// One choice of a reply: its text, how it ended, and — when logprobs were
// asked for — each of its tokens' record and where in `full` it ends.
: Choice {
    String full
    String finish
    i produced
    ( Vec LpTok ) lps
    ( Vec i ) tends
}

// A token's logprob entry as OpenAI's chat gives it: its text, its bytes,
// its log-probability, and (with `alts`) the likeliest alternatives'.
@ __oai_lp_one Tok t i id f lp → Json { ^ ( __oai_lp_span t id lp 0 -1 ) }

// The same with the token's text cut to its bytes [lo, hi) (hi -1: all):
// a token that crosses the content's start or end shows the part that is
// content, so the tokens' text joins to exactly the content.
@ __oai_lp_span Tok t i id f lp i lo i hi → Json {
    : ( Vec u ) all ( tok_piece t id )
    : i n ( vec_len [u] all )
    : i h ? | < hi 0 > hi n n hi
    : ~ ( Vec u ) bs ( vec_new [u] )
    : ~ i q ? < lo 0 0 lo
    ~ < q h { ( vec_push [u] bs ( vec_at [u] all q ) ) = q + q 1 }
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `token` ( json_str_lit ( string_data ( __api_utf8 ( bytes_to_str ( vec_clone [u] bs ) ) ) ) ) )
    : b _2 ( json_obj_set o `logprob` ( json_float lp ) )
    : Json ba ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [u] bs ) { : b _3 ( json_arr_push ba ( json_int # i ( vec_at [u] bs k ) ) ) = k + k 1 }
    : b _4 ( json_obj_set o `bytes` ba )
    ^ o
}

@ __oai_lp_entry Tok t LpTok x i lo i hi → Json {
    : Json o ( __oai_lp_span t . x id . x lp lo hi )
    : Json tops ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [i] . x top_id ) {
        : b _1 ( json_arr_push tops ( __oai_lp_one t ( vec_at [i] . x top_id k ) ( vec_at [f] . x top_lp k ) ) )
        = k + k 1
    }
    : b _2 ( json_obj_set o `top_logprobs` tops )
    ^ o
}

// The logprobs of records [k0, k1) that overlap (from, upto], each cut to
// the overlap (a stream passes only records the sent content has wholly
// covered: one that straddles the cursor goes out once, complete) — chat's
// {content: […]} or the completions API's {tokens, token_logprobs,
// top_logprobs, text_offset}.
@ __oai_lp Tok t b chat ( Vec LpTok ) lps ( Vec i ) tends i base i k0 i k1 i from i upto → Json {
    : Json o ( json_obj_new )
    : Json content ( json_arr_new )
    : Json toks ( json_arr_new )
    : Json tlps ( json_arr_new )
    : Json tops ( json_arr_new )
    : Json offs ( json_arr_new )
    : ~ i k k0
    ~ & < k k1 < k ( vec_len [LpTok] lps ) {
        // the token's span in `full` (it ends with the token's text; between
        // two records there may be text that is no token's: a dialect's),
        // kept where it overlaps (from, upto] and cut to the overlap
        : i e ( vec_at [i] tends k )
        : i back - e ( vec_len [u] ( tok_piece t . ( vec_at [LpTok] lps k ) id ) )
        : i st ? < back base base back
        ? & > e from < st upto {
            : LpTok x ( vec_at [LpTok] lps k )
            : i lo - ? > from st from st st
            : i hi - ? < upto e upto e st
            ? chat { : b _1 ( json_arr_push content ( __oai_lp_entry t x lo hi ) ) } {
                : ( Vec u ) bs ( tok_piece t . x id )
                : b _2 ( json_arr_push toks ( json_str_lit ( string_data ( __api_utf8 ( bytes_to_str ( vec_clone [u] bs ) ) ) ) ) )
                : b _3 ( json_arr_push tlps ( json_float . x lp ) )
                : Json tm ( json_obj_new )
                : ~ i q 0
                ~ < q ( vec_len [i] . x top_id ) {
                    : ( Vec u ) qb ( tok_piece t ( vec_at [i] . x top_id q ) )
                    : b _4 ( json_obj_set tm ( string_data ( __api_utf8 ( bytes_to_str ( vec_clone [u] qb ) ) ) ) ( json_float ( vec_at [f] . x top_lp q ) ) )
                    = q + q 1
                }
                : b _5 ( json_arr_push tops tm )
                : b _6 ( json_arr_push offs ( json_int ? > k 0 st 0 ) )
            }
        } {}
        = k + k 1
    }
    ? chat {
        : b _7 ( json_obj_set o `content` content )
        : b _8 ( json_obj_set o `refusal` ( json_null ) )
    } {
        : b _9 ( json_obj_set o `tokens` toks )
        : b _a ( json_obj_set o `token_logprobs` tlps )
        : b _b ( json_obj_set o `top_logprobs` tops )
        : b _c ( json_obj_set o `text_offset` offs )
    }
    ^ o
}

// Where a choice's content ends in `full`: at its first call when
// the reply called (the call is not content), else at the end.
@ __api_content_end GenReq rq String full i a b called → i {
    : i n ( string_len full )
    ? | ! called < a 0 { ^ n } {}
    : i tc ( nurl_str_find_from ( string_data full ) a ( chat_call_open . rq style ) )
    ? < tc 0 { ^ n } {}
    // (the white space before the call is not content either: the parse trims it)
    : ~ i e tc
    ~ & > e a != 0 ( is_space ( string_get full - e 1 ) ) { = e - e 1 }
    ^ e
}

// A streamed chunk of logprobs alone (an empty delta / text).
@ __oai_lp_chunk GenReq rq Json lp → String {
    : b chat == . rq proto API_OAI_CHAT
    : Json j ( __oai_head rq ? chat `chat.completion.chunk` `text_completion` )
    : Json ch ( json_obj_new )
    : b _1 ( json_obj_set ch `index` ( json_int . rq choice ) )
    ? chat { : b _2 ( json_obj_set ch `delta` ( json_obj_new ) ) } { : b _3 ( json_obj_set ch `text` ( json_str_lit `` ) ) }
    : b _4 ( json_obj_set ch `logprobs` lp )
    : b _5 ( json_obj_set ch `finish_reason` ( json_null ) )
    : Json arr ( json_arr_new )
    : b _6 ( json_arr_push arr ch )
    : b _7 ( json_obj_set j `choices` arr )
    ? . rq usage { : b _8 ( json_obj_set j `usage` ( json_null ) ) } {}
    ^ ( __oai_event j )
}

// Has a reply calls, and none the request asked for? Its text is what the
// parse made of them then, not the markup.
@ __api_calls_turned GenReq rq String answer → b {
    ? . rq tools_on {} { ^ F }
    ? > ( vec_len [ToolCall] . ( __api_reply_tools rq answer ) calls ) 0 { ^ F } {}
    ^ > ( vec_len [ToolCall] . ( chat_parse_tools . rq style answer . rq tools ) calls ) 0
}

// The content a reply that called keeps past its calls — the parse's
// content beyond the text before the first call, which a stream has
// already sent.
@ __api_after_calls GenReq rq String full → String {
    : String ans . ( _api_parts full . rq split . rq think_open . rq style ) answer
    : ToolParse tp ( __api_reply_tools rq ans )
    : i first ( nurl_str_find ( string_data ans ) ( chat_call_open . rq style ) )
    ? < first 0 { ^ ( string_new ) } {}
    : i sent ( string_len ( string_trim_end ( string_substr ans 0 first ) ) )
    : i n ( string_len . tp content )
    ? <= n sent { ^ ( string_new ) } {}
    ^ ( string_substr . tp content sent - n sent )
}

// Where a reply's answer starts in `full` (the reasoning before it is not
// the answer's; -1: not yet).
@ __api_answer_at GenReq rq String full inout CutScan sc → i {
    : ThinkSplit ts ( __api_think_split full . rq split . rq think_open . rq style sc )
    ^ ? . ts undecided -1 . ts cs
}

// A streamed choice is over: OpenAI's tool_calls chunk when it called, then
// its closing chunk (the other protocols have one choice and close with
// the stream).
@ __api_end_choice TcpConn c GenReq rq s finish ( Vec ToolCall ) calls → v {
    ? ( __api_is_oai . rq proto ) {} { ^ }
    ? > ( vec_len [ToolCall] calls ) 0 {
        : Json tj ( __oai_head rq `chat.completion.chunk` )
        : Json tch ( json_obj_new )
        : b _t1 ( json_obj_set tch `index` ( json_int . rq choice ) )
        : Json td ( json_obj_new )
        : b _t2 ( json_obj_set td `tool_calls` ( __oai_tool_calls calls T ) )
        : b _t3 ( json_obj_set tch `delta` td )
        : b _t4 ( json_obj_set tch `logprobs` ( json_null ) )
        : b _t5 ( json_obj_set tch `finish_reason` ( json_null ) )
        : Json tarr ( json_arr_new )
        : b _t6 ( json_arr_push tarr tch )
        : b _t7 ( json_obj_set tj `choices` tarr )
        ? . rq usage { : b _t9 ( json_obj_set tj `usage` ( json_null ) ) } {}
        : b _t8 ( __api_write_str c ( __oai_event tj ) )
    } {}
    : b _1 ( __api_write_str c ( __oai_chunk rq `` F finish F ) )
}

// The whole prompt's tokens of a request whose `nprompt` were evaluated
// (the rest came from the cache).
@ __api_whole_prompt GenReq rq i nprompt → i { ^ ? > . rq ctx_prompt nprompt . rq ctx_prompt nprompt }

// Close a stream: ollama's done frame, the web UI's; OpenAI's usage chunk
// when asked for, and `data: [DONE]`.
@ __api_close_stream TcpConn c GenReq rq s finish i nprompt i neval i gen_ms i gen_ns i nctx i amsg → v {
    ? == . rq proto API_WEB {
        : Json j ( json_obj_new )
        : b _1 ( json_obj_set j `t` ( json_str_lit `done` ) )
        : b _2 ( json_obj_set j `finish` ( json_str_lit finish ) )
        : b _3 ( json_obj_set j `prompt_tokens` ( json_int nprompt ) )
        : b _4 ( json_obj_set j `tokens` ( json_int neval ) )
        : b _5 ( json_obj_set j `prompt_ms` ( json_int . rq prompt_ms ) )
        : b _6 ( json_obj_set j `gen_ms` ( json_int gen_ms ) )
        // the conversation as the model now holds it — the whole prompt and
        // the reply — against the context; and the reply's stored id
        : b _8 ( json_obj_set j `context_tokens` ( json_int + . rq ctx_prompt . rq ctx_out ) )
        : b _9 ( json_obj_set j `n_ctx` ( json_int nctx ) )
        : b _10 ( json_obj_set j `message_id` ( json_int amsg ) )
        : b _7 ( __api_write_str c ( __web_frame j ) )
        : !v NetErr _w ( response_end_chunked c )
        ^
    } {}
    ? ( __api_is_oai . rq proto ) {
        ? . rq usage {
            : Json j ( __oai_head rq ? == . rq proto API_OAI_CHAT `chat.completion.chunk` `text_completion` )
            : b _2 ( json_obj_set j `choices` ( json_arr_new ) )
            : b _3 ( json_obj_set j `usage` ( __oai_usage ( __api_whole_prompt rq nprompt ) neval - ( __api_whole_prompt rq nprompt ) nprompt ) )
            : b _4 ( __api_write_str c ( __oai_event j ) )
        } {}
        : b _5 ( __api_write_str c ( string_from `data: [DONE]\n\n` ) )
    } {
        : s field ? == . rq proto API_OLLAMA_GEN `response` `message`
        : b _6 ( __api_write_str c ( __api_frame_done ( string_data . rq model ) field nprompt neval F finish `` F `` . rq prompt_ns gen_ns . rq load_ns - ( monotonic_ns ) . rq t_req ) )
    }
    : !v NetErr _e ( response_end_chunked c )
}

// Answer a non-streaming request with the whole text at once: each
// choice's answer, its reasoning apart when it had one, its calls, and its
// logprobs when asked for.
@ __api_reply_once TcpConn c GenReq rq Tok t ( Vec Choice ) outs i nprompt i neval i gen_ns → v {
    ? ( __api_is_oai . rq proto ) {
        : b chat == . rq proto API_OAI_CHAT
        : Json j ( __oai_head rq ? chat `chat.completion` `text_completion` )
        : Json arr ( json_arr_new )
        : ~ i k 0
        ~ < k ( vec_len [Choice] outs ) {
            : Choice one ( vec_at [Choice] outs k )
            : Parts ts ( _api_parts . one full . rq split . rq think_open . rq style )
            : ToolParse tp ( __api_reply_tools rq . ts answer )
            : b called > ( vec_len [ToolCall] . tp calls ) 0
            : b cut | called ( __api_calls_turned rq . ts answer )
            : String full ( __api_utf8 ? cut . tp content . ts answer )
            : String thinking ( __api_utf8 . ts reasoning )
            : Json ch ( json_obj_new )
            : b _1 ( json_obj_set ch `index` ( json_int k ) )
            ? chat {
                : Json msg ( json_obj_new )
                : b _2 ( json_obj_set msg `role` ( json_str_lit `assistant` ) )
                // (a reply that only calls has no content: null, as OpenAI's)
                : b _3 ( json_obj_set msg `content` ? & called == 0 ( string_len full ) ( json_null ) ( json_str_lit ( string_data full ) ) )
                ? . ts has { : b _r ( json_obj_set msg `reasoning_content` ( json_str_lit ( string_data thinking ) ) ) } {}
                ? called { : b _tc ( json_obj_set msg `tool_calls` ( __oai_tool_calls . tp calls F ) ) } {}
                : b _rf ( json_obj_set msg `refusal` ( json_null ) )
                : b _4 ( json_obj_set ch `message` msg )
            } {
                : b _5 ( json_obj_set ch `text` ( json_str_lit ( string_data full ) ) )
            }
            ? >= . rq ntop 0 {
                : ~ CutScan sc ( _cut_scan_new )
                : i a ( __api_answer_at rq . one full sc )
                : i ce ( __api_content_end rq . one full a cut )
                : b _6 ( json_obj_set ch `logprobs` ( __oai_lp t chat . one lps . one tends ( string_len . rq prefill ) 0 ( vec_len [LpTok] . one lps ) ? < a 0 ce a ce ) )
            } { : b _6b ( json_obj_set ch `logprobs` ( json_null ) ) }
            : b _7 ( json_obj_set ch `finish_reason` ( json_str_lit ? called `tool_calls` ( string_data . one finish ) ) )
            : b _8 ( json_arr_push arr ch )
            = k + k 1
        }
        : b _9 ( json_obj_set j `choices` arr )
        : b _a ( json_obj_set j `usage` ( __oai_usage ( __api_whole_prompt rq nprompt ) neval - ( __api_whole_prompt rq nprompt ) nprompt ) )
        ? chat { : b _sf ( json_obj_set j `system_fingerprint` ( json_str_lit `nurllama` ) ) } {}
        : ( Vec Header ) hs ( vec_new [Header] )
        ( vec_push [Header] hs ( header_new `Content-Type` `application/json` ) )
        : !v NetErr r ( response_begin_chunked c 200 hs )
        ?? r { T _ → {} F _ → { ^ } }
        : String txt ( json_stringify j )
        ( string_push_char txt 10 )
        : b _w ( __api_write_str c txt )
        : !v NetErr _e ( response_end_chunked c )
        ^
    } {}
    : Choice one ( vec_at [Choice] outs 0 )
    : Parts ts ( _api_parts . one full . rq split . rq think_open . rq style )
    : String full ( __api_utf8 . ts answer )
    : String thinking ( __api_utf8 . ts reasoning )
    ? ( __api_begin_ndjson c ) {} { ^ }
    : s field ? == . rq proto API_OLLAMA_GEN `response` `message`
    : b _w2 ( __api_write_str c ( __api_frame_done ( string_data . rq model ) field nprompt neval T ( string_data . one finish ) ( string_data full ) . ts has ( string_data thinking ) . rq prompt_ns gen_ns . rq load_ns - ( monotonic_ns ) . rq t_req ) )
    : !v NetErr _e2 ( response_end_chunked c )
}

// ── the prompt prefix cache ─────────────────────────────────────────
//
// A conversation's next prompt repeats the last one's history token for
// token, so the server keeps the model's state at the end of the history it
// last prefilled — the KV rows below that position stay put, and a
// recurrent model's (qwen35's) DeltaNet states are snapshotted there — and
// the next prompt that starts with those tokens only prefills the rest.
// Whatever else evaluates the model drops it (__api_prefix_clear).
: ApiPrefix {
    String model
    ( Vec i ) ids
}

@ __api_prefix0 → ( Locked ApiPrefix ) { ^ ( locked_new [ApiPrefix] @ ApiPrefix { ( string_new ) ( vec_new [i] ) } ) }

: ( Locked ApiPrefix ) g_api_prefix ( __api_prefix0 )

@ __api_prefix_clear → v { ( locked_set [ApiPrefix] g_api_prefix @ ApiPrefix { ( string_new ) ( vec_new [i] ) } ) }

// Prefill `ids` (its first `hist` tokens the conversation's history),
// reusing the cached prefix where it matches — compared by `keys`, ids
// with each image's tokens standing for that image (two images of a size
// are the same tokens) — then the history becomes the cached prefix.
// → the tokens reused.
@ __api_prefill Llm m ( Vec i ) ids ( Vec i ) keys i hist → i {
    : i n ( vec_len [i] ids )
    : String name ( __api_cfg_name )
    : ApiPrefix pc ( locked_get [ApiPrefix] g_api_prefix )
    : i c ( vec_len [i] . pc ids )
    : ~ i start 0
    ? & & & > c 0 < c n <= c hist != 0 ( nurl_str_eq ( string_data . pc model ) ( string_data name ) ) {
        : ~ b same T
        : ~ i k 0
        ~ & same < k c { ? != ( vec_at [i] keys k ) ( vec_at [i] . pc ids k ) { = same F } {} = k + k 1 }
        ? same {
            ? ( llm_is_recurrent m ) {
                ? == ( llm_snap_restore m ) c { = start c } {}
            } { = start c }
        } {}
    } {}
    ( llm_stage_set LM_READING - n start `` )
    ? < start hist { ( llm_prefill_range m ids start - hist start start ) } {}
    // (stopped part way: nothing of it is a prefix to reuse)
    ? ( llm_aborted ) { ( __api_prefix_clear ) ^ start } {}
    // the history's end is the next conversation turn's starting point
    : b keep ? ( llm_is_recurrent m ) == ( llm_snap_save m ) hist T
    ? & keep > hist 0 {
        : ( Vec i ) hs ( vec_new [i] )
        : ~ i k2 0
        ~ < k2 hist { ( vec_push [i] hs ( vec_at [i] keys k2 ) ) = k2 + k2 1 }
        ( locked_set [ApiPrefix] g_api_prefix @ ApiPrefix { ( string_clone name ) hs } )
    } { ( __api_prefix_clear ) }
    ? < hist n { ( llm_prefill_range m ids hist - n hist hist ) } {}
    ^ start
}

// How a prompt spells an image, by the model's vocabulary: `pad` once for
// each of its tokens — and it is the one placeholder the image has in the
// prompt (-1: the model has none). Qwen's is <|image_pad|>; Mistral's [IMG],
// with [IMG_BREAK] behind each of the image's rows but the last and [IMG_END]
// behind that one (`brk` ≥ 0).
: ImgToks { i pad i brk i end }

@ __api_img_toks Tok t → ImgToks {
    : i q ( tok_id_of t `<|image_pad|>` )
    ? >= q 0 { ^ @ ImgToks { q -1 -1 } } {}
    : i p ( tok_id_of t `[IMG]` )
    : i b ( tok_id_of t `[IMG_BREAK]` )
    : i e ( tok_id_of t `[IMG_END]` )
    ^ ? & & >= p 0 >= b 0 >= e 0 @ ImgToks { p b e } @ ImgToks { -1 -1 -1 }
}

// The prompt tokens an image of nx × ny is.
@ __api_img_len ImgToks it i nx i ny → i { ^ + * nx ny ? >= . it brk 0 ny 0 }

// Those tokens, onto `o`.
@ __api_img_push ImgToks it i nx i ny inout ( Vec i ) o → v {
    : ~ i y 0
    ~ < y ny {
        : ~ i x 0
        ~ < x nx { ( vec_push [i] o . it pad ) = x + x 1 }
        ? >= . it brk 0 { ( vec_push [i] o ? == + y 1 ny . it end . it brk ) } {}
        = y + y 1
    }
}

// A prompt's tokens, and for each image placeholder among them the number of
// the image behind it, -1 for none (chat_spell_images): the same word in
// somebody's text is a word.
: ImgPrompt { ( Vec i ) ids ( Vec i ) pads }

@ __api_prompt_ids Tok t String marked i nimg → ImgPrompt {
    ? == nimg 0 { ^ @ ImgPrompt { ( tok_encode t ( string_data marked ) T ) ( vec_new [i] ) } } {}
    : ChatSpelled sp ( chat_spell_images >= . ( __api_img_toks t ) brk 0 marked )
    ^ @ ImgPrompt { ( tok_encode t ( string_data . sp text ) T ) ( vec_clone [i] . sp pads ) }
}

// The tokens with each image's placeholder made its image's (`grids`: two
// numbers an image, across and down, in order; placeholders past them kept).
@ __api_expand_pads ImgPrompt pr ImgToks it ( Vec i ) grids → ( Vec i ) {
    : ( Vec i ) ids . pr ids
    : ~ ( Vec i ) o ( vec_with_cap [i] ( vec_len [i] ids ) )
    : ~ i ii 0
    : ~ i np 0
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        : i id ( vec_at [i] ids k )
        : b here & == id . it pad ( __api_pad_real pr np )
        ? == id . it pad { = np + np 1 } {}
        ? & here < ii ( vec_len [i] grids ) {
            ( __api_img_push it ( vec_at [i] grids ii ) ( vec_at [i] grids + ii 1 ) o )
            = ii + ii 2
        } { ( vec_push [i] o id ) }
        = k + k 1
    }
    ^ o
}

// Two hashes of an image's bytes (a polynomial each, under two primes):
// what tells a cached prefix's image from another of its size.
@ __api_img_hash ( Vec u ) b → ( Vec i ) {
    : ~ i h1 0
    : ~ i h2 0
    : ~ i k 0
    : i n ( vec_len [u] b )
    ~ < k n {
        : i x # i ( vec_at [u] b k )
        = h1 % + * h1 131 + x 1 2147483647
        = h2 % + * h2 257 + x 7 1000000007
        = k + k 1
    }
    : ~ ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o h1 ) ( vec_push [i] o h2 )
    ^ o
}

@ __api_pad_real ImgPrompt pr i k → b { ^ ?? ( vec_get [i] . pr pads k ) { T r → >= r 0 F → F } }

// The tokens image `b` takes in a prompt, when the memo knows it; -1 when not.
@ __api_vis_memo_tokens ImgToks it ( Vec u ) b → i {
    : ( Vec i ) h ( __api_img_hash b )
    : ( Vec VisMemo ) memo ( locked_take [( Vec VisMemo )] g_api_vismemo )
    : ~ i r -1
    : ~ i k 0
    ~ < k ( vec_len [VisMemo] memo ) {
        : VisMemo e ( vec_at [VisMemo] memo k )
        ? & == . e h1 ( vec_at [i] h 0 ) == . e h2 ( vec_at [i] h 1 ) { = r ( __api_img_len it . . e o nx . . e o ny ) } {}
        = k + k 1
    }
    ( locked_restore [( Vec VisMemo )] g_api_vismemo memo )
    ^ r
}

// Why prompt `pr` cannot carry `nimg` images ("" it can): the model's
// vocabulary has no word for an image, or the marks are not one an image.
@ __api_pad_check Tok t ImgPrompt pr i nimg → String {
    ? == nimg 0 { ^ ( string_new ) } {}
    : i pad . ( __api_img_toks t ) pad
    : ~ i np 0
    : ~ i seen 0
    : ~ i k 0
    ~ < k ( vec_len [i] . pr ids ) {
        ? == ( vec_at [i] . pr ids k ) pad {
            ? ( __api_pad_real pr seen ) { = np + np 1 } {}
            = seen + seen 1
        } {}
        = k + k 1
    }
    ? & == np nimg == seen ( vec_len [i] . pr pads ) { ^ ( string_new ) } {}
    : String em ( string_from `the prompt has ` ) ( string_push_int em np ) ( string_push_str em ` image placeholder(s) for ` )
    ( string_push_int em nimg ) ( string_push_str em ` image(s)` )
    ^ em
}

// The tokens the images take in a prompt beyond their placeholders, each
// read through the vision tower now (the memo keeps them for the
// generation that follows; under g_api_gen). Negative: an image could not
// be read — `err` says why.
@ __api_img_extra Llm m ( Vec ( Vec u ) ) imgs inout String err → i {
    : ImgToks it ( __api_img_toks ( llm_tok m ) )
    : ~ i extra 0
    : ~ i k 0
    ~ < k ( vec_len [( Vec u )] imgs ) {
        : ( Vec u ) b ( vec_at [( Vec u )] imgs k )
        ?? ( __api_vis_rows m b ( __api_img_hash b ) ) {
            T o → { = extra + extra - ( __api_img_len it . o nx . o ny ) 1 }
            F e → {
                = err ( string_from `image ` ) ( string_push_int err + k 1 ) ( string_push_str err `: ` ) ( string_push_str err ( string_data e ) )
                ^ -1
            }
        }
        = k + k 1
    }
    ^ extra
}

// Image `im` through the tower, when there is one.
@ __api_vis_run Llm m ? Vis cur Image im → !VisOut String {
    ?? cur {
        T v → {
            // (the memory it works in from the model's expert cache, when it
            // streams its experts)
            : ( Vec GkBuf ) lent ( llm_lend m ( vis_scratch v . im width . im height ) )
            : ~ ! VisOut String res @ !VisOut String { F ( string_new ) }
            // (given back whatever happens)
            : !v PanicInfo pr ( recover \ → v { = res ( vis_encode v im lent ) } )
            ( llm_lend_back m lent )
            ?? pr { T _ → {} F pi → { = res @ !VisOut String { F ( string_from ( string_data . pi msg ) ) } } }
            ^ res
        }
        F → { ^ @ !VisOut String { F ( string_from `this model has no vision projector, so it cannot see images (put its mmproj-*.gguf beside the model, or pull it from the model's repository)` ) } }
    }
}

// The rows of image `b`: from the memo, or through the vision tower.
@ __api_vis_rows Llm m ( Vec u ) b ( Vec i ) h → !VisOut String {
    : i h1 ( vec_at [i] h 0 )
    : i h2 ( vec_at [i] h 1 )
    : ( Vec VisMemo ) memo ( locked_take [( Vec VisMemo )] g_api_vismemo )
    : ~ i hit -1
    : ~ i k 0
    ~ < k ( vec_len [VisMemo] memo ) {
        : VisMemo e ( vec_at [VisMemo] memo k )
        ? & == . e h1 h1 == . e h2 h2 { = hit k } {}
        = k + k 1
    }
    ? >= hit 0 {
        : VisMemo e ( vec_at [VisMemo] memo hit )
        : VisOut r @ VisOut { ( vec_clone [u] . . e o rows ) . . e o nx . . e o ny }
        ( locked_restore [( Vec VisMemo )] g_api_vismemo memo )
        ^ @ !VisOut String { T r }
    } {}
    ( locked_restore [( Vec VisMemo )] g_api_vismemo memo )
    ?? ( image_decode b ) {
        T im → {
            : ~ ! VisOut String res @ !VisOut String { F ( string_from `the vision tower did not run` ) }
            // (in place: a panic on the way leaves the tower where it is)
            ( locked_update [? Vis] g_api_vis \ inout ? Vis cur → v { = res ( __api_vis_run m cur im ) } )
            // (the model's device current again: the tower's may be another)
            : b _rb ( llm_bind_thread m )
            ?? res {
                T o → {
                    : ~ ( Vec VisMemo ) mm ( locked_take [( Vec VisMemo )] g_api_vismemo )
                    ? >= ( vec_len [VisMemo] mm ) API_VIS_MEMO { : ?VisMemo _old ( vec_remove [VisMemo] mm 0 ) } {}
                    ( vec_push [VisMemo] mm @ VisMemo { h1 h2 @ VisOut { ( vec_clone [u] . o rows ) . o nx . o ny } } )
                    ( locked_restore [( Vec VisMemo )] g_api_vismemo mm )
                    ^ @ !VisOut String { T o }
                }
                F e → { ^ @ !VisOut String { F e } }
            }
        }
        F → {
            : String em ( string_from `an image could not be read: ` ) ( string_push_str em ( image_error ) )
            ^ @ !VisOut String { F em }
        }
    }
}

// The request's images into the model: `ids` is prompt `pr` with each image's
// placeholder (the template writes one an image) made the image's tokens, whose
// rows and places go to the model (llm_set_media), `keys` is `ids` with each
// image's tokens standing for that image, and `grids` its tokens across and
// down. No images: a text-only sequence. Empty: done; else why not.
@ __api_media Llm m Tok t ImgPrompt pr inout ( Vec i ) ids inout ( Vec i ) keys inout ( Vec i ) grids ( Vec ( Vec u ) ) imgs → String {
    : i nimg ( vec_len [( Vec u )] imgs )
    = ids ( vec_clone [i] . pr ids )
    ? == nimg 0 {
        = keys ( vec_clone [i] ids )
        : b _m ( llm_set_media m ( vec_new [i] ) ( vec_new [u] ) )
        ^ ( string_new )
    } {}
    ? ( llm_media_ok m ) {} { ^ ( string_from `this model cannot see images` ) }
    : String pe ( __api_pad_check t pr nimg )
    ? > ( string_len pe ) 0 { ^ pe } {}
    : ImgToks it ( __api_img_toks t )
    : ~ i k 0
    : ~ ( Vec u ) rows ( vec_new [u] )
    : ~ ( Vec i ) grid ( vec_new [i] )
    : ~ ( Vec i ) hs ( vec_new [i] )
    // (in the order the prompt has them: a template may have moved a message)
    : ( Vec i ) order ( vec_new [i] )
    ~ < k ( vec_len [i] . pr pads ) {
        : i num ( vec_at [i] . pr pads k )
        ? & >= num 0 < num nimg { ( vec_push [i] order num ) } {}
        = k + k 1
    }
    ? == nimg ( vec_len [i] order ) {} { ^ ( string_from `the prompt's images are not the request's` ) }
    = k 0
    ~ < k nimg {
        : ( Vec u ) b ( vec_at [( Vec u )] imgs ( vec_at [i] order k ) )
        : ( Vec i ) h ( __api_img_hash b )
        ?? ( __api_vis_rows m b h ) {
            T o → {
                ( vec_extend [u] rows . o rows )
                ( vec_push [i] grid . o nx ) ( vec_push [i] grid . o ny )
                ( vec_push [i] hs ( vec_at [i] h 0 ) ) ( vec_push [i] hs ( vec_at [i] h 1 ) )
            }
            F e → {
                : String em ( string_from `image ` ) ( string_push_int em + k 1 ) ( string_push_str em `: ` ) ( string_push_str em ( string_data e ) )
                ^ em
            }
        }
        = k + k 1
    }
    : ~ ( Vec i ) nids ( vec_with_cap [i] ( vec_len [i] ids ) )
    : ~ ( Vec i ) nkeys ( vec_with_cap [i] ( vec_len [i] ids ) )
    : ~ ( Vec i ) spans ( vec_new [i] )
    : ~ i ii 0
    : ~ i np 0
    = k 0
    ~ < k ( vec_len [i] ids ) {
        : i id ( vec_at [i] ids k )
        : b here & == id . it pad ( __api_pad_real pr np )
        ? == id . it pad { = np + np 1 } {}
        ? & here < ii nimg {
            : i nx ( vec_at [i] grid * ii 2 )
            : i ny ( vec_at [i] grid + * ii 2 1 )
            : i at ( vec_len [i] nids )
            // (the key: negative, so no token id is one)
            : i key - -1 + ( vec_at [i] hs * ii 2 ) * 2147483648 % ( vec_at [i] hs + * ii 2 1 ) 1048576
            // (one span, or one a row where a token of the prompt's own
            // stands behind each)
            : i ns ? >= . it brk 0 ny 1
            : i sl / * nx ny ns
            : ~ i y 0
            ~ < y ns {
                ( vec_push [i] spans + at * y + sl 1 ) ( vec_push [i] spans sl ) ( vec_push [i] spans nx ) ( vec_push [i] spans / ny ns )
                = y + y 1
            }
            ( __api_img_push it nx ny nids )
            : ~ i r at
            ~ < r ( vec_len [i] nids ) { ( vec_push [i] nkeys key ) = r + r 1 }
            = ii + ii 1
        } {
            ( vec_push [i] nids id ) ( vec_push [i] nkeys id )
        }
        = k + k 1
    }
    = ids nids
    = keys nkeys
    = grids grid
    ? ( llm_set_media m spans rows ) {} { ^ ( string_from `the vision tower's rows do not fit this model` ) }
    ^ ( string_new )
}

// The last reply __api_generate produced, whole — read by the web stream,
// under g_api_gen, to keep the answer in the conversation.
@ __api_last0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

: ( Locked String ) g_api_last ( __api_last0 )

@ __api_set_last s v → v { ( locked_set [String] g_api_last ( string_from v ) ) }

@ __api_get_last → String { ^ ( locked_get [String] g_api_last ) }

@ __api_proto_name i proto → s {
    ? == proto API_OLLAMA_GEN { ^ `/api/generate` } {}
    ? == proto API_OLLAMA_CHAT { ^ `/api/chat` } {}
    ? == proto API_OAI_CHAT { ^ `/v1/chat/completions` } {}
    ? == proto API_OAI_TEXT { ^ `/v1/completions` } {}
    ^ `web chat`
}

// One line of the live log per generation: who asked, how much, how fast.
@ __api_log_gen GenReq rq i nprompt i produced i gen_ms b broken → v {
    : String m ( string_from ( __api_proto_name . rq proto ) )
    ( string_push_str m ` · ` )
    ( string_push_int m nprompt )
    ( string_push_str m ` new prompt tokens in ` )
    ( __api_push_secs m . rq prompt_ms )
    ( string_push_str m ` s · ` )
    ( string_push_int m produced )
    ( string_push_str m ` tokens in ` )
    ( __api_push_secs m gen_ms )
    ( string_push_str m ` s` )
    ? > gen_ms 0 {
        ( string_push_str m ` (` )
        ( __api_push_secs m / * produced 1000000 gen_ms )
        ( string_push_str m ` tok/s)` )
    } {}
    ? broken { ( string_push_str m ` · client went away` ) } {}
    ( weblog ( string_data m ) )
}

// Under NURLLAMA_VERBOSE, what a generation asked of the expert cache:
// the prompt's part (a → b) and the reply's (b → c).
@ __api_log_experts LmXcStat a LmXcStat b LmXcStat c → v {
    ? | ! ( _lm_verbose ) == . c slots 0 { ^ } {}
    : String m ( string_from `  (experts: ` )
    ( string_push_int m . c slots )
    ( string_push_str m ` slots; prompt ` )
    ( __api_push_experts m a b )
    ( string_push_str m `; reply ` )
    ( __api_push_experts m b c )
    ( string_push_str m `)` )
    ( weblog ( string_data m ) )
}

@ __api_push_experts String m LmXcStat a LmXcStat b → v {
    ( string_push_int m - . b hits . a hits ) ( string_push_str m ` hits, ` )
    ( string_push_int m - . b loads . a loads ) ( string_push_str m ` loads (` )
    ( string_push_int m - . b ram . a ram ) ( string_push_str m ` from RAM, ` )
    ( string_push_int m - . b saved . a saved ) ( string_push_str m ` copied back), ` )
    ? > . b far . a far {
        ( string_push_int m - . b far . a far )
        ( string_push_str m ` used from RAM, ` )
    } {}
    ( string_push_int m / - . b bytes . a bytes 1048576 ) ( string_push_str m ` MiB in ` )
    ( string_push_int m / - . b ns . a ns 1000000 ) ( string_push_str m ` ms` )
}

// Generate for `rq` and answer it: `n` choices, one after another. Every
// token's text is appended to the choice's `full`; a stop sequence in the
// answer (not the reasoning) ends the generation and is cut off; while
// streaming, everything that can no longer change goes out at once
// (__api_flush), and the logprobs of the tokens it covers after it.
// finish_reason is `stop` when the model ended its turn (end-of-sequence,
// its dialect's terminator) or a stop sequence matched, `length` when the
// token budget or the context ran out, `tool_calls` when it called.
@ __api_generate TcpConn c inout GenReq rq → b {
    // (the last reply goes first: a request refused below must not leave
    // the previous one — maybe another client's — for the web stream to
    // store as this one's)
    ( __api_set_last `` )
    : Llm m ( __api_llm )
    ? ( llm_set_loops m . rq loops ) { ( __api_prefix_clear ) } {}
    : Tok t ( Tok_share ( llm_tok m ) )
    : i nimg ( vec_len [( Vec u )] . rq images )
    : ImgPrompt pr ( __api_prompt_ids t . rq prompt nimg )
    : ~ ( Vec i ) ids ( vec_new [i] )
    // the images: each placeholder becomes its image's tokens
    : ~ ( Vec i ) keys ( vec_new [i] )
    : ~ ( Vec i ) igrids ( vec_new [i] )
    : i tm0 ( monotonic_ns )
    : String merr ( __api_media m t pr ids keys igrids . rq images )
    ? > ( string_len merr ) 0 { ^ ( __api_fail c rq 400 ( string_data merr ) `` ) } {}
    ? > ( vec_len [i] igrids ) 0 {
        : String vm ( string_from `  (` )
        ( string_push_int vm / ( vec_len [i] igrids ) 2 ) ( string_push_str vm ` image(s) read in ` )
        ( string_push_int vm / - ( monotonic_ns ) tm0 1000000 ) ( string_push_str vm ` ms)` )
        ( weblog ( string_data vm ) )
    } {}
    : i nprompt ( vec_len [i] ids )
    = . rq ctx_prompt nprompt
    = . rq ctx_out 0
    ? >= nprompt ( llm_n_ctx m ) {
        ^ ( __api_fail c rq 400 ? > . rq round 0 `the conversation with the tools' results no longer fits in the model's context` `prompt is longer than the model's context` `context_length_exceeded` )
    } {}
    : ~ i limit - ( llm_n_ctx m ) nprompt
    ? & > . rq npredict 0 < . rq npredict limit { = limit . rq npredict } {}
    = . rq nprompt nprompt
    : b diffusion ( llm_is_diffusion m )
    : b oai ( __api_is_oai . rq proto )
    : b want_lp & oai >= . rq ntop 0
    : ~ ( Vec Choice ) outs ( vec_new [Choice] )
    : ~ i total 0
    : ~ i gen_total 0
    : ~ i gen_ns 0
    : ~ i prompt_new nprompt
    : ~ b broken F
    // (a web chat's later round goes on in the stream the first opened)
    : ~ b opened > . rq round 0
    : ~ i ci 0
    ~ & ! broken < ci . rq n {
        = . rq choice ci
        // (a reply the prompt already began — a forced function call —
        // starts with that text, so the stream and the parse see the
        // whole call)
        : ~ String full ( string_clone . rq prefill )
        : ~ i rsent -1
        : ~ i csent -1
        : ~ CutScan scan ( _cut_scan_new )
        : ~ i produced 0
        : ~ i drawn 0
        : ~ b ended F
        : ~ ( Vec LpTok ) lps ( vec_new [LpTok] )
        : ~ ( Vec i ) tends ( vec_new [i] )
        : ~ i lsent 0
        // Diffusion model: the block-denoise loop produces the whole
        // response (src/diffuse.nu); its tokens then go through the same
        // path as an autoregressive model's, just all at once.
        : Rng rng ( rng_seed + . rq seed ci )
        : ~ ( Vec i ) gen ( vec_new [i] )
        // the stream opens once the prompt is read, so its first frame can
        // say how long that took
        : i t0 ( monotonic_ns )
        : ~ i reused 0
        : ~ LmXcStat xs0 @ LmXcStat { 0 0 0 0 0 0 0 0 }
        : ~ LmXcStat xs1 @ LmXcStat { 0 0 0 0 0 0 0 0 }
        // (a diffusion model generates while it reads the prompt: that
        // time is the generation's, not the prompt's)
        : ~ i dz_ns 0
        ? diffusion {
            ( __api_prefix_clear )
            // (its reply counts from here: there is no prompt before it)
            = xs0 ( llm_xc_stat m )
            = xs1 xs0
            = gen ( dz_generate m ids limit 32 0.7 0.5 16 . rq temp rng )
            = dz_ns - ( monotonic_ns ) t0
        } {
            // a chat prompt's history: everything before its last generation
            // prompt, when that is a token prefix of the whole
            : ~ i hist nprompt
            ? . rq split {
                : i he ( chat_history_end g_api_style . rq prompt )
                ? > he 0 {
                    : String hp ( string_substr . rq prompt 0 he )
                    : ( Vec i ) hids ( __api_expand_pads ( __api_prompt_ids t hp nimg ) ( __api_img_toks t ) igrids )
                    : i hn ( vec_len [i] hids )
                    : ~ b pre < hn nprompt
                    : ~ i k 0
                    ~ & pre < k hn { ? != ( vec_at [i] hids k ) ( vec_at [i] ids k ) { = pre F } {} = k + k 1 }
                    ? pre { = hist hn } {}
                } {}
            } {}
            = xs0 ( llm_xc_stat m )
            = reused ( __api_prefill m ids keys hist )
            = xs1 ( llm_xc_stat m )
        }
        ? == ci 0 {
            = . rq prompt_ms ( elapsed_ms_since t0 )
            = . rq prompt_ns - - ( monotonic_ns ) t0 dz_ns
            = . rq nprompt - nprompt reused
            = prompt_new - nprompt reused
        } {}
        : i t1 ( monotonic_ns )
        ? & . rq stream ! opened {
            ? ( __api_begin_stream c rq ) {} { ^ T }
            = opened T
            = g_api_opened T
        } {}
        // a later choice's stream opens with its role
        ? & & . rq stream > ci 0 == . rq proto API_OAI_CHAT { ? ( __api_write_str c ( __oai_chunk rq `` T `` F ) ) {} { = broken T } } {}
        // the tokens: one a step, or (an MTP block) up to K + 1 (src/spec.nu)
        : ~ Dec dc ( dec_new ( Llm_share m ) nprompt rng . rq temp . rq topk . rq topp ( dec_k_for m ) )
        ? | | | | != . rq presence 0.0 != . rq frequency 0.0 > ( vec_len [i] . rq bias_id ) 0 . rq json >= . rq ntop 0 {
            ( dec_set_proc dc ( lproc_new . rq presence . rq frequency ( vec_clone [i] . rq bias_id ) ( vec_clone [f] . rq bias_v ) . rq json . rq obj_only ? . rq think_open ( chat_think_close . rq style ) `` . rq ntop ) )
        } {}
        ( dec_set_least dc ? < . rq least limit . rq least limit )
        ( llm_stage_set LM_WRITING limit `` )
        // (a raw completion's text is its own: no dialect)
        : ~ ChatFlow flow ( chat_flow ? . rq split . rq style CHAT_PLAIN . rq prompt )
        ~ & & & ! ended ! broken ! ( llm_aborted ) ? diffusion < produced ( vec_len [i] gen ) < produced limit {
            : ~ i nt 0
            ? diffusion { = nt ( vec_at [i] gen produced ) } { = nt ( dec_next dc ) = drawn + drawn 1 }
            ? & ! diffusion ( llm_is_eog m nt ) { = ended T } {
                : String own ( bytes_to_str ( tok_piece t nt ) )
                : String piece ( chat_flow_take flow own ( tok_piece_str t nt ) )
                // a chat dialect's terminator may arrive as plain text
                ? & ! diffusion ( chat_stop_matches g_api_style ( string_data piece ) ) { = ended T } {
                    = produced + produced 1
                    ( llm_stage_at produced 0 0 )
                    // a stop sequence ends the answer (never the reasoning)
                    : b stopped ( _api_take full ( string_data piece ) . rq split . rq think_open . rq style . rq stops scan )
                    ? stopped { = ended T } {}
                    // (an API session's watchers see the first choice as it
                    // grows; not the token that completed a stop sequence —
                    // the stored reply, cut at the stop, follows at the end)
                    ? & & >= . rq sess 0 == ci 0 ! stopped { ( apis_live_push ( string_data piece ) ) } {}
                    // (the token that completed a stop sequence carries text
                    // past the cut: its record is left out)
                    // (nor one the dialect gave other text for)
                    ? & & & want_lp ! diffusion ! stopped ( chat_flow_own own piece ) {
                        ( vec_push [LpTok] lps ( lproc_lp_at . dc p - drawn 1 ) )
                        ( vec_push [i] tends ( string_len full ) )
                    } {}
                    ? . rq stream {
                        ? ( __api_flush c rq full ended . rq tools_on rsent csent scan ) {} { = broken T }
                        ? & want_lp ! broken {
                            : i a ( __api_answer_at rq full scan )
                            ? & >= a 0 > csent a {
                                // the tokens the sent answer now covers
                                : ~ i hi lsent
                                ~ & < hi ( vec_len [i] tends ) <= ( vec_at [i] tends hi ) csent { = hi + hi 1 }
                                ? > hi lsent {
                                    : i from ? > lsent 0 ( vec_at [i] tends - lsent 1 ) -1
                                    : Json lp ( __oai_lp t == . rq proto API_OAI_CHAT lps tends ( string_len . rq prefill ) lsent hi ? < from a a from csent )
                                    ? ( __api_write_str c ( __oai_lp_chunk rq lp ) ) {} { = broken T }
                                    = lsent hi
                                } {}
                            } {}
                        } {}
                    } {}
                }
            }
        }
        ( llm_stage_set LM_IDLE 0 `` )
        : i gen_ms ( elapsed_ms_since t1 )
        = gen_total + gen_total gen_ms
        = gen_ns + + gen_ns - ( monotonic_ns ) t1 dz_ns
        ( __api_log_gen rq . rq nprompt produced gen_ms broken )
        ( __api_log_experts xs0 xs1 ( llm_xc_stat m ) )
        ? > . dc accepted 0 {
            : String am ( string_from `  (MTP: ` )
            ( string_push_int am . dc accepted ) ( string_push_str am ` drafted tokens kept in ` )
            ( string_push_int am . dc steps ) ( string_push_str am ` steps)` )
            ( weblog ( string_data am ) )
        } {}
        ? > reused 0 {
            : String rm ( string_from `  (` )
            ( string_push_int rm reused ) ( string_push_str rm ` prompt tokens reused from the last turn)` )
            ( weblog ( string_data rm ) )
        } {}
        ? broken {} {
            : s finish0 ? ended `stop` ? & diffusion < produced limit `stop` `length`
            = total + total produced
            ? . rq stream {
                : String answer . ( _api_parts full . rq split . rq think_open . rq style ) answer
                : ( Vec ToolCall ) calls . ( __api_reply_tools rq answer ) calls
                : b called > ( vec_len [ToolCall] calls ) 0
                // (its calls end the text as calls do, asked for or not)
                : b cut | called ( __api_calls_turned rq answer )
                // what was held back for a stop or a `</think>` that never
                // came (and a <tool_call> that did not parse: its text is
                // the answer's)
                ? ( __api_flush c rq full T cut rsent csent scan ) {} { ^ T }
                // text after the calls (the stream held back all of it from
                // the first <tool_call>): what the parse kept as content
                ? cut {
                    : String extra ( __api_after_calls rq full )
                    ? > ( string_len extra ) 0 {
                        : String ex ( __api_utf8 extra )
                        : String fr ? == . rq proto API_WEB ( __web_piece `text` ( string_data ex ) ) ( __oai_chunk rq ( string_data ex ) F `` F )
                        ? ( __api_write_str c fr ) {} { ^ T }
                    } {}
                } {}
                // (the web chat runs them, and the reply goes on)
                ? called { = . rq called . rq more } {}
                ? & want_lp < lsent ( vec_len [i] tends ) {
                    : i a ( __api_answer_at rq full scan )
                    : i from ? > lsent 0 ( vec_at [i] tends - lsent 1 ) -1
                    : i ce ( __api_content_end rq full a cut )
                    : i lo ? < a 0 ce ? < from a a from
                    : b _l ( __api_write_str c ( __oai_lp_chunk rq ( __oai_lp t == . rq proto API_OAI_CHAT lps tends ( string_len . rq prefill ) lsent ( vec_len [LpTok] lps ) lo ce ) ) )
                } {}
                ( __api_end_choice c rq ? called `tool_calls` finish0 calls )
            } {}
            ( vec_push [Choice] outs @ Choice { full ( string_from finish0 ) produced lps tends } )
        }
        = ci + ci 1
    }
    ? broken { ^ T } {}
    = . rq ctx_out total
    ( __api_set_last ( string_data . ( vec_at [Choice] outs 0 ) full ) )
    // (a web chat's reply that called: its stream stays open for the
    // results and the rest of the reply)
    ? . rq called { ^ T } {}
    // the web chat keeps the answer before its stream ends, so the last
    // frame can name the stored message (a branch starts from it)
    : ~ i amsg -1
    ? == . rq proto API_WEB { = amsg ( __web_store_reply rq ( string_data . ( vec_at [Choice] outs 0 ) full ) ) } {}
    ? . rq stream {
        ( __api_close_stream c rq ( string_data . ( vec_at [Choice] outs 0 ) finish ) prompt_new total gen_total gen_ns ( llm_n_ctx m ) amsg )
    } {
        ( __api_reply_once c rq t outs prompt_new total gen_ns )
    }
    ^ T
}

// ── request parsing ─────────────────────────────────────────────────

// A top-level number of the body (OpenAI puts its knobs there).
@ __api_num_i Json j s key i def → i {
    ?? ( json_obj_get j key ) {
        T v → { ?? ( json_num_as_i v ) { T n → { ^ n } F → { ^ def } } }
        F → { ^ def }
    }
}

@ __api_num_f Json j s key f def → f {
    ?? ( json_obj_get j key ) {
        T v → { ?? ( json_num_as_f v ) { T x → { ^ x } F → { ^ def } } }
        F → { ^ def }
    }
}

// `stop`: one string or an array of them (OpenAI; ollama's options.stop).
@ __api_stops Json v inout ( Vec String ) out → v {
    ? ( json_is_str v ) { ( vec_push [String] out ( string_from ( json_str_data v ) ) ) ^ } {}
    ? ( json_is_arr v ) {
        : ~ i k 0
        ~ < k ( json_arr_len v ) {
            ?? ( json_arr_get v k ) {
                T e → { ? ( json_is_str e ) { ( vec_push [String] out ( string_from ( json_str_data e ) ) ) } {} }
                F → {}
            }
            = k + k 1
        }
    } {}
}

// An image a request carries inline: a data: URL (`data:image/png;base64,…`)
// or bare base64 — its bytes, or why not.
@ __api_img_data s url inout ( Vec ( Vec u ) ) imgs → String {
    : ~ String body ( string_from url )
    ? != 0 ( nurl_str_starts url `data:` ) {
        : i at ( nurl_str_find url `;base64,` )
        ? < at 0 { ^ ( string_from `an image's data: URL must be base64 (data:image/png;base64,…)` ) } {}
        = body ( string_substr body + at 8 - ( string_len body ) + at 8 )
    } {
        ? | != 0 ( nurl_str_starts url `http://` ) != 0 ( nurl_str_starts url `https://` ) {
            ^ ( string_from `an image must come as data (a data:image/…;base64 URL), not as a link nurllama would fetch` )
        } {}
    }
    ?? ( b64_decode_vec ( string_data body ) ) {
        T bytes → {
            ? == 0 ( vec_len [u] bytes ) { ^ ( string_from `an image is empty` ) } {}
            ( vec_push [( Vec u )] imgs bytes )
            ^ ( string_new )
        }
        F _e → { ^ ( string_from `an image's base64 does not decode` ) }
    }
}

// An OpenAI message's content as text: a string, or an array of parts —
// `text`, and `image_url` (a data: URL: the image goes to `imgs`, its
// placeholder into the text where the part stands). Any other part is
// refused, not silently dropped. Empty: read; else why not.
@ __oai_content Json mo inout String out inout ( Vec ( Vec u ) ) imgs → String {
    ?? ( json_obj_get mo `content` ) {
        T cv → {
            ? ( json_is_str cv ) { ( string_push_str out ( json_str_data cv ) ) ^ ( string_new ) } {}
            ? ( json_is_null cv ) { ^ ( string_new ) } {}
            ? ( json_is_arr cv ) {
                : ~ b last_text F
                : ~ i k 0
                ~ < k ( json_arr_len cv ) {
                    ?? ( json_arr_get cv k ) {
                        T part → {
                            : String ty ( __api_str part `type` `` )
                            : s tys ( string_data ty )
                            ? | != 0 ( nurl_str_eq tys `image_url` ) != 0 ( nurl_str_eq tys `input_image` ) {
                                : ~ String url ( string_new )
                                ?? ( json_obj_get part `image_url` ) {
                                    T iu → {
                                        ? ( json_is_str iu ) { = url ( string_from ( json_str_data iu ) ) } { = url ( __api_str iu `url` `` ) }
                                    }
                                    F → {}
                                }
                                : String ie ( __api_img_data ( string_data url ) imgs )
                                ? > ( string_len ie ) 0 { ^ ie } {}
                                ( string_push_str out ( string_data ( chat_image_mark - ( vec_len [( Vec u )] imgs ) 1 ) ) )
                                = last_text F
                            } {
                                ? ( nurl_str_eq tys `text` ) {} {
                                    : String m ( string_from `a message part of type '` ) ( string_push_str m tys ) ( string_push_str m `' is not supported (text and image_url are)` )
                                    ^ m
                                }
                                ? & last_text > ( string_len out ) 0 { ( string_push_char out 10 ) } {}
                                : String tx ( __api_str part `text` `` )
                                ( string_push_str out ( string_data tx ) )
                                = last_text T
                            }
                        }
                        F → {}
                    }
                    = k + k 1
                }
                ^ ( string_new )
            } {}
            ^ ( string_from `a message's content must be a string or an array of parts` )
        }
        F → { ^ ( string_new ) }
    }
}

// A request's role as the templates know it: OpenAI's newer `developer`
// is the system turn, the legacy `function` result a tool turn.
@ _api_role_name String role → String {
    ? ( nurl_str_eq ( string_data role ) `developer` ) { ^ ( string_from `system` ) } {}
    ? ( nurl_str_eq ( string_data role ) `function` ) { ^ ( string_from `tool` ) } {}
    ^ role
}

// An assistant message's tool_calls (and the legacy function_call) into
// `m`: each call's function name and its arguments' text (a string as
// given, an object as its JSON).
@ _oai_msg_calls Json mo inout ChatMsg m → String {
    ?? ( json_obj_get mo `tool_calls` ) {
        T tcs → {
            ? ( json_is_null tcs ) { ^ ( string_new ) } {}
            ? ( json_is_arr tcs ) {} { ^ ( string_from `tool_calls must be an array` ) }
            : ~ i k 0
            ~ < k ( json_arr_len tcs ) {
                ?? ( json_arr_get tcs k ) {
                    T tc → {
                        : String e ( __oai_one_call tc m )
                        ? > ( string_len e ) 0 { ^ e } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ?? ( json_obj_get mo `function_call` ) {
        T fc → { ? ( json_is_obj fc ) { ^ ( __oai_one_call fc m ) } {} }
        F → {}
    }
    ^ ( string_new )
}

@ __oai_one_call Json tc inout ChatMsg m → String {
    : Json f ?? ( json_obj_get tc `function` ) { T x → x F → tc }
    : String name ( __api_str f `name` `` )
    ? == 0 ( string_len name ) { ^ ( string_from `a tool call is missing its function name` ) } {}
    : ~ String args ( string_from `{}` )
    ?? ( json_obj_get f `arguments` ) {
        T a → {
            ? ( json_is_str a ) {
                ? > ( string_len ( string_trim ( string_from ( json_str_data a ) ) ) ) 0 { = args ( string_from ( json_str_data a ) ) } {}
            } { ? ( json_is_null a ) {} { = args ( json_stringify a ) } }
        }
        F → {}
    }
    ( vec_push [ToolCall] . m calls @ ToolCall { ( __api_str tc `id` `` ) name args } )
    ^ ( string_new )
}

// The request's tools (and the legacy `functions`) into `tools`, as
// {type: function, function: {name, description, parameters}} each, and
// tool_choice (and the legacy function_call) into `force` — "" auto,
// `required`, or one function's name; `none` takes the tools away. An
// error message (empty = none).
@ _oai_tools Json j inout Json tools inout String force → String {
    ?? ( json_obj_get j `tools` ) {
        T tv → {
            ? ( json_is_null tv ) {} {
                ? ( json_is_arr tv ) {} { ^ ( string_from `tools must be an array` ) }
                : ~ i k 0
                ~ < k ( json_arr_len tv ) {
                    ?? ( json_arr_get tv k ) {
                        T t → {
                            : String ty ( __api_str t `type` `function` )
                            ? ( nurl_str_eq ( string_data ty ) `function` ) {} { ^ ( string_from `only tools of type "function" are supported` ) }
                            ?? ( json_obj_get t `function` ) {
                                T f → {
                                    ? > ( string_len ( __api_str f `name` `` ) ) 0 {} { ^ ( string_from `a tool's function is missing its name` ) }
                                    : b _1 ( json_arr_push tools ( json_clone t ) )
                                }
                                F → { ^ ( string_from `a tool is missing its "function"` ) }
                            }
                        }
                        F → {}
                    }
                    = k + k 1
                }
            }
        }
        F → {}
    }
    ?? ( json_obj_get j `functions` ) {
        T fv → {
            ? ( json_is_arr fv ) {
                : ~ i k 0
                ~ < k ( json_arr_len fv ) {
                    ?? ( json_arr_get fv k ) {
                        T f → {
                            ? > ( string_len ( __api_str f `name` `` ) ) 0 {} { ^ ( string_from `a function is missing its name` ) }
                            : Json t ( json_obj_new )
                            : b _1 ( json_obj_set t `type` ( json_str_lit `function` ) )
                            : b _2 ( json_obj_set t `function` ( json_clone f ) )
                            : b _3 ( json_arr_push tools t )
                        }
                        F → {}
                    }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    : ~ ? Json cv ( json_obj_get j `tool_choice` )
    ? ( opt_is_some [Json] cv ) {} { = cv ( json_obj_get j `function_call` ) }
    ?? cv {
        T c → {
            ? ( json_is_str c ) {
                : s cs ( json_str_data c )
                ? ( nurl_str_eq cs `none` ) { = tools ( json_arr_new ) ^ ( string_new ) } {}
                ? ( nurl_str_eq cs `required` ) { = force ( string_from ( chat_force_any ) ) } {
                    ? ( nurl_str_eq cs `auto` ) {} { ^ ( string_from `tool_choice must be "none", "auto", "required" or a function` ) }
                }
            } {
                ? ( json_is_obj c ) {
                    : Json f ?? ( json_obj_get c `function` ) { T x → x F → c }
                    = force ( __api_str f `name` `` )
                    ? == 0 ( string_len force ) { ^ ( string_from `tool_choice names no function` ) } {}
                } {}
            }
        }
        F → {}
    }
    ? > ( string_len force ) 0 {
        ? == 0 ( json_arr_len tools ) { ^ ( string_from `tool_choice asks for a call but no tools are given` ) } {}
        ? ( nurl_str_eq ( string_data force ) ( chat_force_any ) ) {} {
            // one function: the model is offered only it
            : ~ Json one ( json_arr_new )
            : ~ i k 0
            ~ < k ( json_arr_len tools ) {
                ?? ( json_arr_get tools k ) {
                    T t → {
                        ?? ( json_obj_get t `function` ) {
                            T f → { ? ( nurl_str_eq ( string_data ( __api_str f `name` `` ) ) ( string_data force ) ) { : b _1 ( json_arr_push one ( json_clone t ) ) } {} }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
            ? == 0 ( json_arr_len one ) {
                : String m ( string_from `tool_choice names a function that is not among the tools: ` )
                ( string_push_str m ( string_data force ) )
                ^ m
            } {}
            = tools one
        }
    } {}
    ^ ( string_new )
}

// The messages with `hint` at the end of their system turn (one made when
// there is none) — JSON mode's instruction; a json_object request that
// already asks for JSON in its own words is left as it is.
@ __api_with_hint ( Vec ChatMsg ) msgs String hint → ( Vec ChatMsg ) {
    : ~ ( Vec ChatMsg ) out ( vec_new [ChatMsg] )
    : b schema >= ( nurl_str_find ( string_data hint ) `schema` ) 0
    : ~ b asks F
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → { ? >= ( nurl_str_find ( string_data . m content ) `JSON` ) 0 { = asks T } {} }
            F → {}
        }
        = k + k 1
    }
    : b add | schema ! asks
    : ~ b first T
    = k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                : ~ ChatMsg c @ ChatMsg { ( string_clone . m role ) ( string_clone . m content ) . m has_reasoning ( string_clone . m reasoning ) ( vec_clone_with [ToolCall] . m calls \ ToolCall x → ToolCall { ^ @ ToolCall { ( string_clone . x id ) ( string_clone . x name ) ( string_clone . x args ) } } ) ( string_clone . m call_id ) }
                ? & & add first == 0 k {
                    ? ( nurl_str_eq ( string_data . m role ) `system` ) {
                        ( string_push_str . c content `\n\n` )
                        ( string_push_str . c content ( string_data hint ) )
                    } {
                        ( vec_push [ChatMsg] out ( chat_msg `system` ( string_data hint ) ) )
                    }
                    = first F
                } {}
                ( vec_push [ChatMsg] out c )
            }
            F → {}
        }
        = k + k 1
    }
    ? & add == 0 ( vec_len [ChatMsg] msgs ) { ( vec_push [ChatMsg] out ( chat_msg `system` ( string_data hint ) ) ) } {}
    ^ out
}

// The OpenAI fields of `j` into `rq` — a chat's messages into `msgs`, to be
// rendered once the model (and so its chat template) is loaded; an error
// message (empty = none).
// What this server cannot do is refused with a reason rather than ignored:
// best_of other than n, an image part.
// A chat message from a request: its role, its text, and an assistant
// message's reasoning when the request gives it apart (`rkey`: OpenAI's
// reasoning_content, ollama's thinking), a tool result's call.
@ _api_chat_msg s role String content Json mo s rkey → ChatMsg {
    ?? ( json_obj_get mo rkey ) {
        T rv → {
            ? & ( json_is_str rv ) != 0 ( nurl_str_eq role `assistant` ) { ^ ( chat_msg_r role ( string_data content ) ( json_str_data rv ) ) } {}
        }
        F → {}
    }
    : ~ ChatMsg m ( chat_msg role ( string_data content ) )
    = . m call_id ( __api_str mo `tool_call_id` `` )
    ^ m
}

// The template switches a request may set (ChatOpts): OpenAI's top-level
// reasoning_effort, and vLLM's chat_template_kwargs {reasoning_effort,
// enable_thinking} — the template's own variables, passed through.
@ _api_chat_opts Json j inout ChatOpts o → v {
    ?? ( json_obj_get j `reasoning_effort` ) { T v → { ? ( json_is_str v ) { = . o effort ( string_from ( json_str_data v ) ) } {} } F → {} }
    ?? ( json_obj_get j `chat_template_kwargs` ) {
        T kw → {
            ?? ( json_obj_get kw `reasoning_effort` ) { T v → { ? ( json_is_str v ) { = . o effort ( string_from ( json_str_data v ) ) } {} } F → {} }
            ?? ( json_obj_get kw `enable_thinking` ) { T v → { ? ( json_is_bool v ) { = . o thinking ? ( json_bool_val v ) 1 0 } {} } F → {} }
        }
        F → {}
    }
}

@ __oai_parse Json j inout GenReq rq inout ( Vec ChatMsg ) msgs inout ChatOpts opts → String {
    : b chat == . rq proto API_OAI_CHAT
    = . rq n ( __api_num_i j `n` 1 )
    ? | < . rq n 1 > . rq n 16 { ^ ( string_from `n must be between 1 and 16` ) } {}
    ? != ( __api_num_i j `best_of` . rq n ) . rq n { ^ ( string_from `best_of other than n is not supported` ) } {}
    = . rq presence ( __api_num_f j `presence_penalty` 0.0 )
    = . rq frequency ( __api_num_f j `frequency_penalty` 0.0 )
    ? | | | < . rq presence -2.0 > . rq presence 2.0 < . rq frequency -2.0 > . rq frequency 2.0 {
        ^ ( string_from `presence_penalty and frequency_penalty must be between -2 and 2` )
    } {}
    ?? ( json_obj_get j `logit_bias` ) {
        T lb → {
            ? ( json_is_null lb ) {} {
                ? ( json_is_obj lb ) {} { ^ ( string_from `logit_bias must be an object of token ids` ) }
                : ( Vec String ) ks ( json_obj_keys lb )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) {
                    : String key ( string_clone ( vec_at [String] ks k ) )
                    ?? ( string_to_int key ) {
                        T id → {
                            : ~ f bv ( __api_num_f lb ( string_data key ) 0.0 )
                            ? > bv 100.0 { = bv 100.0 } {}
                            ? < bv -100.0 { = bv -100.0 } {}
                            ( vec_push [i] . rq bias_id id )
                            ( vec_push [f] . rq bias_v bv )
                        }
                        F _ → { ^ ( string_from `logit_bias keys must be token ids` ) }
                    }
                    = k + k 1
                }
            }
        }
        F → {}
    }
    ? chat {
        : ~ Json tools ( json_arr_new )
        : ~ String force ( string_new )
        : String terr ( _oai_tools j tools force )
        ? > ( string_len terr ) 0 { ^ terr } {}
        = . rq tools_on > ( json_arr_len tools ) 0
        = . rq parallel ( __api_bool j `parallel_tool_calls` T )
        = . rq tools ( json_clone tools )
        ? ( nurl_str_eq ( string_data force ) ( chat_force_any ) ) {} { = . rq only ( string_clone force ) }
        = . opts tools tools
        = . opts force force
    } {}
    // response_format: the answer is JSON (src/jsongram.nu constrains every
    // token); a schema is shown to the model, which the grammar does not
    // enforce beyond JSON itself — an object when the schema's type is
    : ~ String jhint ( string_new )
    ?? ( json_obj_get j `response_format` ) {
        T rf → {
            : String ty ( __api_str rf `type` `text` )
            : s ts ( string_data ty )
            ? ( nurl_str_eq ts `json_object` ) {
                = . rq json T
                = . rq obj_only T
                = jhint ( string_from `Respond with a single JSON object and nothing else.` )
            } {
                ? ( nurl_str_eq ts `json_schema` ) {
                    = . rq json T
                    = . rq obj_only T
                    = jhint ( string_from `Respond with a single JSON value and nothing else` )
                    ?? ( json_obj_get rf `json_schema` ) {
                        T js → {
                            ?? ( json_obj_get js `schema` ) {
                                T sc → {
                                    : String sty ( __api_str sc `type` `object` )
                                    = . rq obj_only ( nurl_str_eq ( string_data sty ) `object` )
                                    ( string_push_str jhint `, matching this JSON schema:\n` )
                                    : String st ( json_stringify sc )
                                    ( string_push_str jhint ( string_data st ) )
                                }
                                F → { ( string_push_str jhint `.` ) }
                            }
                        }
                        F → { ( string_push_str jhint `.` ) }
                    }
                } {
                    ? ( nurl_str_eq ts `text` ) {} { ^ ( string_from `response_format must be text, json_object or json_schema` ) }
                }
            }
        }
        F → {}
    }
    // a forced call is the reply, not a JSON document: the two cannot both hold
    ? & . rq json > ( string_len . opts force ) 0 {
        ^ ( string_from `response_format cannot be combined with a tool_choice that forces a call` )
    } {}
    // logprobs: chat's boolean + top_logprobs (0-20); the completions API's
    // count of alternatives (0-5)
    ?? ( json_obj_get j `logprobs` ) {
        T lv → {
            ? chat {
                ? ( json_is_bool lv ) {
                    ? ( json_bool_val lv ) {
                        = . rq ntop ( __api_num_i j `top_logprobs` 0 )
                        ? | < . rq ntop 0 > . rq ntop 20 { ^ ( string_from `top_logprobs must be between 0 and 20` ) } {}
                    } {}
                } { ? ( json_is_null lv ) {} { ^ ( string_from `logprobs must be a boolean (with top_logprobs for the alternatives)` ) } }
            } {
                ? ( json_is_null lv ) {} {
                    ?? ( json_num_as_i lv ) { T nv → { = . rq ntop nv } F → { = . rq ntop -1 } }
                    ? | < . rq ntop 0 > . rq ntop 5 { ^ ( string_from `logprobs must be between 0 and 5` ) } {}
                }
            }
        }
        F → {}
    }
    = . rq stream ( __api_bool j `stream` F )
    ?? ( json_obj_get j `stream_options` ) {
        T so → { = . rq usage ( __api_bool so `include_usage` F ) }
        F → {}
    }
    // OpenAI's own defaults: temperature 1, top_p 1, no top-k (top_k is
    // not OpenAI's, but servers commonly take it); a chat runs to the end
    // of its turn, a completion to 16 tokens
    = . rq npredict ( __api_num_i j `max_completion_tokens` ( __api_num_i j `max_tokens` ? chat 0 16 ) )
    = . rq least ( __api_num_i j `min_tokens` 0 )
    ? & > . rq npredict 0 > . rq least . rq npredict { ^ ( string_from `min_tokens is more than max_tokens` ) } {}
    = . rq temp ( __api_num_f j `temperature` 1.0 )
    = . rq topp ( __api_num_f j `top_p` 1.0 )
    = . rq topk ( __api_num_i j `top_k` 0 )
    = . rq seed ( __api_num_i j `seed` ( monotonic_ns ) )
    ?? ( json_obj_get j `stop` ) { T sv → { ( __api_stops sv . rq stops ) } F → {} }
    ? chat {
        ?? ( json_obj_get j `messages` ) {
            T arr → {
                ? ( json_is_arr arr ) {} { ^ ( string_from `messages must be an array` ) }
                : ~ i k 0
                ~ < k ( json_arr_len arr ) {
                    ?? ( json_arr_get arr k ) {
                        T mo → {
                            : ~ String role ( __api_str mo `role` `user` )
                            = role ( _api_role_name role )
                            : ~ String content ( string_new )
                            : String ce0 ( __oai_content mo content . rq images )
                            ? > ( string_len ce0 ) 0 { ^ ce0 } {}
                            : ~ ChatMsg cm ( _api_chat_msg ( string_data role ) content mo `reasoning_content` )
                            ? ( nurl_str_eq ( string_data role ) `assistant` ) {
                                : String ce ( _oai_msg_calls mo cm )
                                ? > ( string_len ce ) 0 { ^ ce } {}
                            } {}
                            ( vec_push [ChatMsg] msgs cm )
                        }
                        F → {}
                    }
                    = k + k 1
                }
            }
            F → { ^ ( string_from `missing "messages"` ) }
        }
        ( _api_chat_opts j opts )
        ? > ( string_len jhint ) 0 { = msgs ( __api_with_hint msgs jhint ) } {}
    } {
        ?? ( json_obj_get j `prompt` ) {
            T pv → {
                ? ( json_is_str pv ) { = . rq prompt ( string_from ( json_str_data pv ) ) } {
                    ? & ( json_is_arr pv ) == ( json_arr_len pv ) 1 {
                        ?? ( json_arr_get pv 0 ) {
                            T p0 → {
                                ? ( json_is_str p0 ) { = . rq prompt ( string_from ( json_str_data p0 ) ) } { ^ ( string_from `prompt must be a string` ) }
                            }
                            F → {}
                        }
                    } { ^ ( string_from `prompt must be a string (or an array of exactly one)` ) }
                }
            }
            F → { ^ ( string_from `missing "prompt"` ) }
        }
    }
    ^ ( string_new )
}

// ollama's `images` of `mo` (base64 strings): to `imgs`, a placeholder each
// into `out`. One that does not decode refuses the request (why; "" none
// did), as ollama answers it with a 400 before the model runs.
@ __ollama_images Json mo inout String out inout ( Vec ( Vec u ) ) imgs → String {
    ?? ( json_obj_get mo `images` ) {
        T ia → {
            ? ( json_is_arr ia ) {
                : ~ i k 0
                ~ < k ( json_arr_len ia ) {
                    ?? ( json_arr_get ia k ) {
                        T iv → {
                            // (one that is not an image refuses the request:
                            // answered without it, the reply would be about
                            // the others only)
                            : ~ String e ( string_from `not a base64 string` )
                            ? ( json_is_str iv ) { = e ( __api_img_data ( json_str_data iv ) imgs ) } {}
                            ? > ( string_len e ) 0 {
                                : String m ( string_from `images[` )
                                ( string_push_int m k )
                                ( string_push_str m `]: ` )
                                ( string_push_str m ( string_data e ) )
                                ^ m
                            } {}
                            ( string_push_str out ( string_data ( chat_image_mark - ( vec_len [( Vec u )] imgs ) 1 ) ) )
                        }
                        F → {}
                    }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    ^ ( string_new )
}

// The ollama fields of `j` into `rq`; why the request is refused ("" it
// is not).
@ __ollama_parse Json j inout GenReq rq → String {
    ? == . rq proto API_OLLAMA_GEN {
        : ~ String gp ( string_new )
        : String ie ( __ollama_images j gp . rq images )
        ? > ( string_len ie ) 0 { ^ ie } {}
        ( string_push_str gp ( string_data ( __api_str j `prompt` `` ) ) )
        = . rq prompt gp
    } {
        // the message list through the model's own chat template
        : ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
        ?? ( json_obj_get j `messages` ) {
            T arr → {
                : ~ i k 0
                ~ < k ( json_arr_len arr ) {
                    ?? ( json_arr_get arr k ) {
                        T mo → {
                            : String role ( __api_str mo `role` `user` )
                            // (ollama's `images`, base64: before the text)
                            : ~ String content ( string_new )
                            : String ie ( __ollama_images mo content . rq images )
                            ? > ( string_len ie ) 0 { ^ ie } {}
                            ( string_push_str content ( string_data ( __api_str mo `content` `` ) ) )
                            ( vec_push [ChatMsg] msgs ( _api_chat_msg ( string_data role ) content mo `thinking` ) )
                        }
                        F → {}
                    }
                    = k + k 1
                }
            }
            F → {}
        }
        // ollama's `think` is the template's enable_thinking
        : ~ ChatOpts opts ( chat_opts_none )
        ?? ( json_obj_get j `think` ) { T v → { ? ( json_is_bool v ) { = . opts thinking ? ( json_bool_val v ) 1 0 } {} } F → {} }
        = . rq prompt ( chat_render_marked g_api_style msgs opts )
    }
    = . rq stream ( __api_bool j `stream` T )
    = . rq npredict ( __api_opt_i j `num_predict` 128 )
    = . rq temp ( __api_opt_f j `temperature` 0.8 )
    = . rq topk ( __api_opt_i j `top_k` 40 )
    = . rq topp ( __api_opt_f j `top_p` 0.95 )
    = . rq seed ( __api_opt_i j `seed` 42 )
    ?? ( json_obj_get j `options` ) {
        T o → { ?? ( json_obj_get o `stop` ) { T sv → { ( __api_stops sv . rq stops ) } F → {} } }
        F → {}
    }
    ^ ( string_new )
}

// Whether a request's Host (`h`, with its port) names this machine:
// `localhost`, an address of 127.0.0.0/8 written as four numbers, or
// `[::1]` — each with a port of digits, or none.
@ __api_host_hdr_loopback String h → b {
    : String t ( string_to_lower ( string_trim h ) )
    : i n ( string_len t )
    // (where the name ends: after `]` for a bracketed one, else at `:`)
    : ~ i end n
    ? & > n 0 == ( string_get t 0 ) 91 {
        ?? ( string_index_of t `]` ) {
            T k → { = end + k 1 }
            F → { ^ F }
        }
    } {
        ?? ( string_index_of t `:` ) {
            T k → { = end k }
            F → {}
        }
    }
    ? < end n {
        ? & == ( string_get t end ) 58 > n + end 1 {} { ^ F }
        : ~ i k + end 1
        ~ < k n {
            : i c ( string_get t k )
            ? & >= c 48 <= c 57 {} { ^ F }
            = k + k 1
        }
    } {}
    : String name ( string_substr t 0 end )
    ? | != 0 ( nurl_str_eq ( string_data name ) `localhost` ) != 0 ( nurl_str_eq ( string_data name ) `[::1]` ) { ^ T } {}
    // 127.a.b.c: four numbers of 0 to 255, the first 127
    : ( Vec String ) parts ( string_split name `.` )
    ? == ( vec_len [String] parts ) 4 {} { ^ F }
    : ~ i p 0
    ~ < p 4 {
        : String part ( vec_at [String] parts p )
        : i pl ( string_len part )
        ? & > pl 0 <= pl 3 {} { ^ F }
        : ~ i v 0
        : ~ i q 0
        ~ < q pl {
            : i c ( string_get part q )
            ? & >= c 48 <= c 57 {} { ^ F }
            = v + * v 10 - c 48
            = q + q 1
        }
        ? | > v 255 & == p 0 != v 127 { ^ F } {}
        = p + p 1
    }
    ^ T
}

// Why a request is refused for the Host it names ("": it is not). A
// server with no token that listens on this machine only answers a
// request made to this machine by name — localhost, 127.x.x.x, [::1] —
// and no other: a page whose name was made to point at 127.0.0.1 (DNS
// rebinding) is its own site to the browser, its Origin and its Host
// agree, and with no token nothing else is asked; only that Host gives
// it away. A server with a token answers any Host (the token is what is
// asked — and a TLS proxy in front of it forwards the public name), and
// one the network reaches with no token answers any too (it adds no
// command server). A request with no Host (no browser sends one) is
// not refused for it.
@ __api_host_refusal HttpRequest req → String {
    ? & == g_api_auth 0 g_api_loopback {} { ^ ( string_new ) }
    ?? ( header_get . req headers `Host` ) {
        T h → { ? ( __api_host_hdr_loopback h ) { ^ ( string_new ) } {} }
        F → { ^ ( string_new ) }
    }
    ^ ( string_from `refused: this server answers only requests made to this machine by name (localhost, 127.0.0.1, [::1])` )
}

// Whether `host` (what the server listens on) is this machine only.
@ __api_host_loopback s host → b {
    ? | | != 0 ( nurl_str_eq host `localhost` ) != 0 ( nurl_str_eq host `::1` ) != 0 ( nurl_str_eq host `[::1]` ) { ^ T } {}
    ^ ( string_starts_with ( string_from host ) `127.` )
}

// `v` lower-cased and trimmed, up to a `;` (a media type's parameters).
@ __web_hval String v → String {
    : String t ( string_to_lower ( string_trim v ) )
    ?? ( string_index_of t `;` ) {
        T k → { ^ ( string_trim ( string_substr t 0 k ) ) }
        F → {}
    }
    ^ t
}

// Why a request that changes something (POST, PUT, PATCH, DELETE under
// /web/) is refused: a browser sent it from another site's page ("": it
// did not). A page can make a browser send a POST anywhere — with the
// browser's cookies, and to a server with no token nothing else is asked
// — so such a request must show it came from this server's own page:
//   - `Origin`, when there is one, is this server's (http:// or https://
//     and the Host the request names); `Sec-Fetch-Site`, when there is
//     one, is same-origin or none (typed in, not from a page);
//   - a body (every POST, PUT and PATCH but an upload, whose body is the
//     file) is sent as application/json — a type no page can send to
//     another site without the browser first asking this server, which
//     does not allow it (no CORS headers).
// A client that is not a browser (curl, ncode, a script) sends no Origin
// and is not refused for it.
@ __web_refusal HttpRequest req → String {
    : s m ( string_data . req method )
    : b body | | != 0 ( nurl_str_eq m `POST` ) != 0 ( nurl_str_eq m `PUT` ) != 0 ( nurl_str_eq m `PATCH` )
    ? | body != 0 ( nurl_str_eq m `DELETE` ) {} { ^ ( string_new ) }
    ? ( string_starts_with . req path `/web/` ) {} { ^ ( string_new ) }
    ?? ( header_get . req headers `Sec-Fetch-Site` ) {
        T v → {
            : String sf ( __web_hval v )
            ? | != 0 ( nurl_str_eq ( string_data sf ) `same-origin` ) != 0 ( nurl_str_eq ( string_data sf ) `none` ) {} { ^ ( string_from `refused: the request came from another site's page` ) }
        }
        F → {}
    }
    ?? ( header_get . req headers `Origin` ) {
        T o → {
            : String lo ( __web_hval o )
            : String host ( __web_hval ?? ( header_get . req headers `Host` ) { T h → h F → ( string_new ) } )
            : String a ( string_from `http://` )
            ( string_push_str a ( string_data host ) )
            : String b2 ( string_from `https://` )
            ( string_push_str b2 ( string_data host ) )
            ? & > ( string_len host ) 0 | != 0 ( nurl_str_eq ( string_data lo ) ( string_data a ) ) != 0 ( nurl_str_eq ( string_data lo ) ( string_data b2 ) ) {} { ^ ( string_from `refused: the request came from another site's page` ) }
        }
        F → {}
    }
    ? & body == 0 ( nurl_str_eq ( string_data . req path ) `/web/uploads` ) {
        : String ct ( __web_hval ?? ( header_get . req headers `Content-Type` ) { T v → v F → ( string_new ) } )
        ? ( nurl_str_eq ( string_data ct ) `application/json` ) {} { ^ ( string_from `refused: send the body as Content-Type: application/json` ) }
    } {}
    ^ ( string_new )
}

// ── the stream hook: every generating route ─────────────────────────

@ __api_stream_hook TcpConn c HttpRequest req → b {
    // (every request comes here first: one made to this server under
    // another name, when it has no token, goes no further)
    : String hr ( __api_host_refusal req )
    ? > ( string_len hr ) 0 {
        : String hm ( string_clone hr )
        ( string_push_str hm ` (Host ` )
        ( string_push_str hm ( string_data ( mcp_escape ( string_data ?? ( header_get . req headers `Host` ) { T h → h F → ( string_new ) } ) ) ) )
        ( string_push_str hm `)` )
        ( weblog ( string_data hm ) )
        ^ ( __api_error_chunked c API_WEB 403 ( string_data hr ) `` )
    } {}
    // (… and one that changes something, from another site's page)
    : String refused ( __web_refusal req )
    ? > ( string_len refused ) 0 {
        : String lm ( string_clone refused )
        ( string_push_str lm ` (` )
        ( string_push_str lm ( string_data . req method ) )
        ( string_push_str lm ` ` )
        ( string_push_str lm ( string_data . req path ) )
        ( string_push_str lm `)` )
        ( weblog ( string_data lm ) )
        ^ ( __api_error_chunked c API_WEB 403 ( string_data refused ) `` )
    } {}
    : s path ( string_data . req path )
    ? ( nurl_str_eq path `/web/chat/stream` ) {
        ? ( nurl_str_eq ( string_data . req method ) `POST` ) { ^ ( __web_chat_stream c req ) } {}
    } {}
    : ~ i proto -1
    ? ( nurl_str_eq path `/api/generate` ) { = proto API_OLLAMA_GEN } {}
    ? ( nurl_str_eq path `/api/chat` ) { = proto API_OLLAMA_CHAT } {}
    ? ( nurl_str_eq path `/v1/chat/completions` ) { = proto API_OAI_CHAT } {}
    ? ( nurl_str_eq path `/v1/completions` ) { = proto API_OAI_TEXT } {}
    ? < proto 0 { ^ F } {}
    ? ( nurl_str_eq ( string_data . req method ) `POST` ) {} { ^ F }
    ? ( __api_authed req ) {} {
        ( weblog `refused a request without the bearer token` )
        ^ ( __api_error_chunked c proto 401 `unauthorized: this server wants Authorization: Bearer <token>` `invalid_api_key` )
    }

    : !Json JsonError pj ( __api_body_json req )
    ?? pj {
        F _ → { ^ ( __api_error_chunked c proto 400 `invalid JSON body` `` ) }
        T j → {
            // the API session it belongs to, when the client names one
            : String skey ?? ( header_get . req headers `X-Nurllama-Session` ) { T v → v F → ( string_new ) }
            : String ua ?? ( header_get . req headers `User-Agent` ) { T v → v F → ( string_new ) }
            // … and the browser it is shown to (none: it is not kept)
            : String owner ?? ( header_get . req headers `X-Nurllama-Client` ) { T v → ( string_trim v ) F → ( string_new ) }
            // one generation (and model load) at a time; a failed one
            // answers 500 if its stream had not begun, else the connection
            // closes on the cut stream
            // … and the remote session its agent mirrors (ncode's /remote:
            // a browser's Stop ends this generation)
            : String rh ?? ( header_get . req headers `X-Ncode-Remote` ) { T v → ( string_trim v ) F → ( string_new ) }
            : i rcolon ?? ( string_index_of rh `:` ) { T x → x F → -1 }
            : i rid ?? ( string_to_int ? >= rcolon 0 ( string_substr rh 0 rcolon ) ( string_clone rh ) ) { T x → x F _ → -1 }
            : i rturn ? >= rcolon 0 ?? ( string_to_int ( string_substr rh + rcolon 1 - - ( string_len rh ) rcolon 1 ) ) { T x → x F _ → -1 } -1
            : ~ b r T
            : ApiGenEnd ge ( __api_gen_locked \ → v {
                ( __api_rem_begin rid rturn )
                = r ( __api_hook_gen c proto j skey ua owner )
                ( __api_rem_end )
            } )
            ?? . ge why {
                T why → { ? . ge opened {} { = r ( __api_error_chunked c proto 500 ( string_data why ) `` ) } }
                F → {}
            }
            ^ r
        }
    }
}

// An API generation request, under g_api_gen.
@ __api_hook_gen TcpConn c i proto Json j String skey String ua String owner → b {
    : i t_req0 ( monotonic_ns )
    // the request's own model, or the server's default
    : ~ String model ( __api_str j `model` `` )
    ? > ( string_len model ) 0 {} {
        = model ( __api_cfg_model )
    }
    ? > ( string_len model ) 0 {} {
        ^ ( __api_error_chunked c proto 400 `missing "model" and the server has no default — start it as: nurllama serve <model>` `` )
    }
    : b oai ( __api_is_oai proto )
    : String idp ( string_from ? == proto API_OAI_CHAT `chatcmpl-` `cmpl-` )
    ( string_push_str idp ( string_data ( uuid_v4 ) ) )
    : b chat | == proto API_OAI_CHAT == proto API_OLLAMA_CHAT
    : ~ GenReq rq @ GenReq { proto ( string_clone model ) ( string_new ) F 0 0 0.0 0 1.0 0 ( vec_new [String] ) F idp ( now_seconds ) chat F g_api_style -1 0 0 F ( json_arr_new ) ( string_new ) T ( string_new ) 0.0 0.0 ( vec_new [i] ) ( vec_new [f] ) F F -1 1 0 -1 -1 0 0 t_req0 0 0 ( vec_new [( Vec u )] ) F F 0 ( string_new ) ( json_arr_new ) 0 }
    : ~ ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
    : ~ ChatOpts opts ( chat_opts_none )
    ? oai {
        : String perr ( __oai_parse j rq msgs opts )
        ? > ( string_len perr ) 0 { ^ ( __api_error_chunked c proto 400 ( string_data perr ) `` ) } {}
    } {}
    // (the model loads after the request is known to be one it can
    // answer — a refused request must not swap the resident model)
    : i tl ( monotonic_ns )
    : String lerr ( __api_ensure ( string_data model ) )
    ? > ( string_len lerr ) 0 {
        ^ ( __api_error_chunked c proto 404 ( string_data lerr ) `model_not_found` )
    } {}
    = . rq load_ns - ( monotonic_ns ) tl
    // what the loaded model's decoder cannot honour is refused, not ignored
    : Llm lm ( __api_llm )
    : b adjusts | > . rq least 0 | | | | != . rq presence 0.0 != . rq frequency 0.0 > ( vec_len [i] . rq bias_id ) 0 . rq json >= . rq ntop 0
    ? & adjusts ( llm_is_diffusion lm ) {
        ^ ( __api_error_chunked c proto 400 `a diffusion model takes no response_format, logprobs, logit_bias, penalties or min_tokens` `` )
    } {}
    = . rq loops ( __api_loops j )
    : i ml ( llm_loops_max lm )
    ? | < . rq loops 0 > . rq loops ml {
        : ~ String e ( string_from `num_loops: ` )
        ? == ml 0 { ( string_push_str e `this model's layers run once` ) } { ( string_push_str e `this model runs 1 to ` ) ( string_push_int e ml ) ( string_push_str e ` loops here` ) }
        ^ ( __api_error_chunked c proto 400 ( string_data e ) `` )
    } {}
    ? & . rq json == 0 ( vec_len [i] ( llm_eog_ids lm ) ) {
        ^ ( __api_error_chunked c proto 400 `this model has no end-of-generation token, so a JSON reply could not end: response_format is not available` `` )
    } {}
    ? oai {
        ? == proto API_OAI_CHAT {
            = . opts tfmt g_api_tfmt
            = . rq prompt ( chat_render_marked g_api_style msgs opts )
            // a forced call: the reply is begun with it
            ? . rq tools_on {
                = . rq prefill ( chat_tool_prefill opts . rq prompt )
                ( string_push_str . rq prompt ( string_data . rq prefill ) )
                = . rq prefill ( chat_flow_prefill g_api_style . rq prefill )
            } {}
            ? & & == g_api_style CHAT_MUSE . rq json == 0 ( string_len . rq prefill ) { ( string_push_str . rq prompt ( chat_muse_answer ) ) } {}
        } {}
    } {
        : String operr ( __ollama_parse j rq )
        ? > ( string_len operr ) 0 { ^ ( __api_error_chunked c proto 400 ( string_data operr ) `` ) } {}
    }
    // a chat prompt that ends inside <think> (GLM's) leaves the reply
    // reasoning from its first token (the loaded model's dialect)
    = . rq style g_api_style
    = . rq think_open & chat ( chat_think_opened . rq style . rq prompt )
    // a chat goes on in its browser's list of API sessions
    ? & chat > ( string_len owner ) 0 {
        ?? ( json_obj_get j `messages` ) {
            T ms → {
                = . rq sess ( apis_begin ( string_data owner ) ( string_data skey ) ( string_data ua ) ( __api_proto_name proto ) ( string_data model ) ( __api_n_ctx ) ms ( string_data . rq prefill ) . rq think_open ( chat_think_open . rq style ) ( chat_think_close . rq style ) )
                = g_api_sess . rq sess
            }
            F → {}
        }
    } {}
    : b r ( __api_generate c rq )
    ? >= . rq sess 0 {
        : String last ( __api_get_last )
        ( apis_end . rq sess ( string_data last ) . rq ctx_prompt . rq ctx_out )
        = g_api_sess -1
    } {}
    ^ r
}

// ── plain JSON routes ───────────────────────────────────────────────

// The names in the local store.
@ __api_store_names → ( Vec String ) {
    : String mdir ( path_join ( string_data ( __api_cfg_root ) ) `manifests` )
    ?? ( dir_list ( string_data mdir ) ) {
        T names → { ^ names }
        F _ → { ^ ( vec_new [String] ) }
    }
}

@ __api_tags HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : Json arr ( json_arr_new )
    : String rootS ( __api_cfg_root )
    : ( Vec String ) names ( __api_store_names )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : s nm ( string_data ( vec_at [String] names k ) )
        : Json o ( json_obj_new )
        : b _1 ( json_obj_set o `name` ( json_str_lit nm ) )
        : b _2 ( json_obj_set o `model` ( json_str_lit nm ) )
        : ~ i sz 0
        ?? ( nl_resolve rootS nm ) {
            T bp → {
                ?? ( file_size ( string_data bp ) ) {
                    T n → { = sz n }
                    F _ → {}
                }
            }
            F → {}
        }
        : b _3 ( json_obj_set o `size` ( json_int sz ) )
        : b _4 ( json_arr_push arr o )
        = k + k 1
    }
    : Json root ( json_obj_new )
    : b _r ( json_obj_set root `models` arr )
    : String txt ( json_stringify root )
    : HttpResponse resp ( response_new 200 )
    ( response_set_header resp `Content-Type` `application/json` )
    ( response_set_body_str resp ( string_data txt ) )
    ^ resp
}

@ __api_show HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : !Json JsonError pj ( __api_body_json req )
    ?? pj {
        F _ → { ^ ( response_text 400 `{"error":"invalid JSON body"}\n` ) }
        T j → {
            : String model ( __api_str j `model` `` )
            : String rootS ( __api_cfg_root )
            : ?String rp ( nl_resolve rootS ( string_data model ) )
            ?? rp {
                F → {
                    ^ ( response_text 404 `{"error":"model not found"}\n` )
                }
                T path → {
                    : Json o ( json_obj_new )
                    : b _1 ( json_obj_set o `model` ( json_str_lit ( string_data model ) ) )
                    ?? ( model_meta ( string_data path ) ) {
                        T gg → {
                            : Json d ( json_obj_new )
                            : s arch ( gguf_kv_str_or gg `general.architecture` `?` )
                            : b _2 ( json_obj_set d `general.architecture` ( json_str_lit arch ) )
                            // the architecture's own keys (they were read as llama.*,
                            // which only a llama model has)
                            : String kb ( string_from arch ) ( string_push_str kb `.block_count` )
                            : String ke ( string_from arch ) ( string_push_str ke `.embedding_length` )
                            : String kc ( string_from arch ) ( string_push_str kc `.context_length` )
                            : b _3 ( json_obj_set d ( string_data kb ) ( json_int ( gguf_kv_int_or gg ( string_data kb ) 0 ) ) )
                            : b _4 ( json_obj_set d ( string_data ke ) ( json_int ( gguf_kv_int_or gg ( string_data ke ) 0 ) ) )
                            : b _5 ( json_obj_set d ( string_data kc ) ( json_int ( gguf_kv_int_or gg ( string_data kc ) 0 ) ) )
                            : b _6 ( json_obj_set d `tensors` ( json_int ( gguf_n_tensors gg ) ) )
                            : b _7 ( json_obj_set o `model_info` d )
                        }
                        F _e → {}
                    }
                    : String txt ( json_stringify o )
                    : HttpResponse resp ( response_new 200 )
                    ( response_set_header resp `Content-Type` `application/json` )
                    ( response_set_body_str resp ( string_data txt ) )
                    ^ resp
                }
            }
        }
    }
}

// ── OpenAI's model list ─────────────────────────────────────────────

// One OpenAI model object: `created` is when the model file was written.
@ __oai_model_obj s name → Json {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_str_lit name ) )
    : b _2 ( json_obj_set o `object` ( json_str_lit `model` ) )
    : ~ i created 0
    ?? ( nl_resolve ( __api_cfg_root ) name ) {
        T bp → { ?? ( fs_stat ( string_data bp ) ) { T st → { = created . st mtime } F _ → {} } }
        F → {}
    }
    : b _3 ( json_obj_set o `created` ( json_int created ) )
    : b _4 ( json_obj_set o `owned_by` ( json_str_lit `nurllama` ) )
    // the context, when it is the resident model (it is decided at load)
    ?? ( __api_llm_opt ) {
        T m → {
            : String res ( __api_cfg_name )
            ? != 0 ( nurl_str_eq ( string_data res ) name ) { : b _5 ( json_obj_set o `context_length` ( json_int ( llm_n_ctx m ) ) ) } {}
        }
        F → {}
    }
    ^ o
}

// GET /v1/models — the store, and the server's default model when it is
// not one of them (a path given to `serve`).
@ __oai_models HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __api_error_resp API_OAI_CHAT 401 `unauthorized: this server wants Authorization: Bearer <token>` `invalid_api_key` ) }
    : Json arr ( json_arr_new )
    : ( Vec String ) names ( __api_store_names )
    : String dflt ( __api_cfg_model )
    : ~ b listed F
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : s nm ( string_data ( vec_at [String] names k ) )
        ? ( nurl_str_eq nm ( string_data dflt ) ) { = listed T } {}
        : b _1 ( json_arr_push arr ( __oai_model_obj nm ) )
        = k + k 1
    }
    ? & ! listed > ( string_len dflt ) 0 { : b _2 ( json_arr_push arr ( __oai_model_obj ( string_data dflt ) ) ) } {}
    : Json root ( json_obj_new )
    : b _3 ( json_obj_set root `object` ( json_str_lit `list` ) )
    : b _4 ( json_obj_set root `data` arr )
    : String txt ( json_stringify root )
    : HttpResponse resp ( response_new 200 )
    ( response_set_header resp `Content-Type` `application/json` )
    ( response_set_body_str resp ( string_data txt ) )
    ^ resp
}

// GET /v1/models/:id — a model this server can open.
@ __oai_model HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __api_error_resp API_OAI_CHAT 401 `unauthorized: this server wants Authorization: Bearer <token>` `invalid_api_key` ) }
    : ~ String id ( string_new )
    ?? ( params_get ps `id` ) { T v → { = id ( string_from ( string_data v ) ) } F → {} }
    ?? ( nl_resolve ( __api_cfg_root ) ( string_data id ) ) {
        T _p → {
            : String txt ( json_stringify ( __oai_model_obj ( string_data id ) ) )
            : HttpResponse resp ( response_new 200 )
            ( response_set_header resp `Content-Type` `application/json` )
            ( response_set_body_str resp ( string_data txt ) )
            ^ resp
        }
        F → {
            : String msg ( string_from `model '` )
            ( string_push_str msg ( string_data id ) )
            ( string_push_str msg `' not found` )
            ^ ( __api_error_resp API_OAI_CHAT 404 ( string_data msg ) `model_not_found` )
        }
    }
}

// ── the web chat UI: cookie sessions + the nurldb history ────────────

// The per-client GUID. Read from the `nl_client` cookie; minted (and
// set on the response) on first contact. Each browser thereby carries
// its own identity, and conversations are scoped to it.
@ __web_guid HttpRequest req HttpResponse resp → String {
    ?? ( request_cookie req `nl_client` ) {
        T c → { ? > ( string_len c ) 0 { ^ c } {} }
        F → {}
    }
    : String guid ( uuid_v4 )
    : String sc ( string_from `nl_client=` )
    ( string_push_str sc ( string_data guid ) )
    ( string_push_str sc `; Path=/; Max-Age=34560000; SameSite=Lax; HttpOnly` )
    ( response_set_header resp `Set-Cookie` ( string_data sc ) )
    ^ guid
}

// True when the request may touch the data endpoints: always, for an
// open server; otherwise it must carry `Authorization: Bearer <token>`.
// Every data route asks this — /api/*, /v1/* and /web/* alike.
@ __api_authed HttpRequest req → b {
    ? == g_api_auth 0 { ^ T } {}
    ?? ( header_get . req headers `Authorization` ) {
        T h → {
            : String want ( string_from `Bearer ` )
            ( string_push_str want ( string_data ( __api_cfg_token ) ) )
            : b ok ( nurl_str_eq ( string_data h ) ( string_data want ) )
            ^ ok
        }
        F → {}
    }
    ^ F
}

// A client id as the cookie carries it: 8–64 letters, digits and dashes.
@ __web_guid_ok String g → b {
    : i n ( string_len g )
    ? | < n 8 > n 64 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( string_get g k )
        ? | | == c 45 & >= c 48 <= c 57 | & >= c 97 <= c 122 & >= c 65 <= c 90 {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ __web_unauth → HttpResponse {
    ^ ( response_text 401 `{"error":"unauthorized"}\n` )
}

@ __web_json HttpResponse resp s txt → HttpResponse {
    ( response_set_header resp `Content-Type` `application/json` )
    ( response_set_body_str resp txt )
    ^ resp
}

// Synchronous full-reply generation: run the model over `ids` and
// return the decoded text (no streaming — the web UI wants one reply).
// Diffusion models denoise a block; others sample autoregressively.
@ __web_gen_reply Llm m String prompt ( Vec i ) ids i npredict f temp i seed → String {
    ( __api_prefix_clear )
    // (no image of an earlier request stays on the shared model: a text
    // prompt over its positions would read its rows)
    : b _m ( llm_set_media m ( vec_new [i] ) ( vec_new [u] ) )
    // (nor the loops an earlier request asked for)
    : b _l ( llm_set_loops m 0 )
    : Tok t ( Tok_share ( llm_tok m ) )
    : String out ( string_new )
    ? > ( vec_len [i] ids ) ( llm_n_ctx m ) { ^ out } {}
    ? ( llm_is_diffusion m ) {
        // Conservative diffusion defaults that produce correct output on
        // EVERY llada2 variant: block 32, a high mask-commit threshold,
        // and editing OFF (edit-threshold 1.1). The token-editing pass is
        // a LLaDA2.1 capability — enabling it on a 2.0 model (not trained
        // for it) degrades into repetition ("France France"). Power users
        // tune per-call via the CLI `run` command.
        : Rng drng ( rng_seed seed )
        : ( Vec i ) gen ( dz_generate m ids npredict 32 0.9 1.1 8 temp drng )
        : ~ i gi 0
        ~ < gi ( vec_len [i] gen ) {
            : ~ i gid 0
            ?? ( vec_get [i] gen gi ) { T x → { = gid x } F → {} }
            : ( Vec u ) pb ( tok_piece t gid )
            : String piece ( bytes_to_str pb )
            ( string_push_str out ( string_data piece ) )
            = gi + gi 1
        }
        ^ ( __api_utf8 out )
    } {}
    // autoregressive
    ( llm_stage_set LM_READING ( vec_len [i] ids ) `` )
    ( llm_prefill m ids )
    : Rng rng ( rng_seed seed )
    : i nprompt ( vec_len [i] ids )
    : ~ Dec dc ( dec_new ( Llm_share m ) nprompt rng temp 40 0.95 ( dec_k_for m ) )
    : ~ i pos nprompt
    : ~ i produced 0
    : ~ b stop F
    : ~ ChatFlow flow ( chat_flow g_api_style prompt )
    ~ & & < produced npredict < pos ( llm_n_ctx m ) ! stop {
        : i nt ( dec_next dc )
        ? ( llm_is_eog m nt ) { = stop T } {
            : ( Vec u ) pb ( tok_piece t nt )
            : String piece ( chat_flow_take flow ( bytes_to_str pb ) ( tok_piece_str t nt ) )
            ? ( chat_stop_matches g_api_style ( string_data piece ) ) { = stop T } {
                ( string_push_str out ( string_data piece ) )
                = pos + pos 1
                = produced + produced 1
            }
        }
    }
    ^ ( __api_utf8 out )
}

// Ensure the configured model is loaded, render the message history
// through its chat template, and return the assistant's reply — or
// the reason it cannot (no model configured / the load failed).
@ __web_reply String sys Json history s new_content → !String String {
    ? == 0 ( nurl_str_len ( string_data ( __api_cfg_model ) ) ) {
        ^ @ !String String { F ( string_from `no model is configured — restart the server with a model: nurllama serve MODEL (or run the setup wizard: nurllama start)` ) }
    } {}
    : String lerr ( __api_ensure ( string_data ( __api_cfg_model ) ) )
    ? > ( string_len lerr ) 0 {
        ^ @ !String String { F lerr }
    } {}
    : Llm m ( __api_llm )
    : Tok t ( Tok_share ( llm_tok m ) )
    // message list = the client's system prompt + stored history + the new user turn
    : ( Vec ChatMsg ) msgs ( __web_msgs sys history new_content )
    : String prompt ( chat_render g_api_style msgs )
    : ( Vec i ) ids ( tok_encode t ( string_data prompt ) T )
    // (a long saved system prompt can outgrow the context: said, not
    // answered with an empty reply)
    ? >= ( vec_len [i] ids ) ( llm_n_ctx m ) {
        ^ @ !String String { F ( string_from `the conversation (with your system prompt) is longer than the model's context — shorten or clear the system prompt, or start a new chat` ) }
    } {}
    : String reply ( __web_gen_reply m prompt ids 512 0.0 42 )
    // the conversation keeps the answer; a reasoning model's reasoning is
    // cut off as the APIs cut it (__api_think_split)
    : b open ( chat_think_opened g_api_style prompt )
    ^ @ !String String { T . ( _api_parts reply T open g_api_style ) answer }
}

// GET /web/session — mint/refresh the cookie, return the client id and
// the configured model.
@ __web_session HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : b _e ( hist_ensure_client ( string_data guid ) ( hist_now ) )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `client` ( json_str_lit ( string_data guid ) ) )
    : b _2 ( json_obj_set o `model` ( json_str_lit ( string_data ( __api_cfg_model ) ) ) )
    : String txt ( json_stringify o )
    : HttpResponse r ( __web_json resp ( string_data txt ) )
    ^ r
}

// GET /web/settings — this client's own settings: { system_prompt }.
@ __web_settings HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    ^ ( __web_settings_reply resp guid )
}

// { system_prompt } as stored — or a 500 when it cannot be read (the page
// must not take that for an empty prompt).
@ __web_settings_reply HttpResponse resp String guid → HttpResponse {
    ?? ( hist_read_system ( string_data guid ) ) {
        T sp → {
            : Json o ( json_obj_new )
            : b _1 ( json_obj_set o `system_prompt` ( json_str_lit ( string_data sp ) ) )
            : String txt ( json_stringify o )
            : HttpResponse r ( __web_json resp ( string_data txt ) )
            ^ r
        }
        F _ → { ^ ( response_text 500 `{"error":"could not read the settings"}\n` ) }
    }
}

// POST /web/settings { system_prompt } — set them ("" clears the prompt).
// Every chat this client starts or continues opens with the prompt as its
// system turn; it is not stored in the conversation, so a change applies to
// the next turn of every conversation.
@ __web_set_settings HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : b _e ( hist_ensure_client ( string_data guid ) ( hist_now ) )
    ?? ( __api_body_json req ) {
        F _ → { ^ ( response_text 400 `{"error":"invalid JSON body"}\n` ) }
        T j → {
            ?? ( json_obj_get j `system_prompt` ) {
                T v → {
                    ? ( json_is_str v ) {} { ^ ( response_text 400 `{"error":"system_prompt must be a string"}\n` ) }
                    ? > ( nurl_str_len ( json_str_data v ) ) 65536 { ^ ( response_text 400 `{"error":"system_prompt is longer than 64 KiB"}\n` ) } {}
                    : String saved ( string_trim ( string_from ( json_str_data v ) ) )
                    ? ( hist_set_system ( string_data guid ) ( string_data saved ) ) {} {
                        ^ ( response_text 500 `{"error":"could not store the settings"}\n` )
                    }
                    // (what was stored, not a read-back that might fail)
                    : Json o ( json_obj_new )
                    : b _1 ( json_obj_set o `system_prompt` ( json_str_lit ( string_data saved ) ) )
                    : String txt ( json_stringify o )
                    : HttpResponse r ( __web_json resp ( string_data txt ) )
                    ^ r
                }
                F → {}
            }
        }
    }
    ^ ( __web_settings_reply resp guid )
}

// A web chat's messages: the client's system prompt (when it set one), the
// stored turns, and the new user turn.
// A stored `tool_call` row (__web_step_call) given back to the reply
// that made the call: the last assistant turn in `msgs` (its results may
// have come between). The name and the arguments are as they were sent.
@ __web_fold_call inout ( Vec ChatMsg ) msgs Json mo → v {
    : ~ i la ( vec_len [ChatMsg] msgs )
    : ~ i q - la 1
    ~ & >= q 0 == la ( vec_len [ChatMsg] msgs ) {
        ? ( nurl_str_eq ( string_data . ( vec_at [ChatMsg] msgs q ) role ) `assistant` ) { = la q } {}
        = q - q 1
    }
    ? < la ( vec_len [ChatMsg] msgs ) {
        : ToolCall tc ( __web_stored_call ( __api_str mo `content` `` ) )
        : b _u ( vec_update [ChatMsg] msgs la \ inout ChatMsg am → v { ( vec_push [ToolCall] . am calls @ ToolCall { ( string_clone . tc id ) ( string_clone . tc name ) ( string_clone . tc args ) } ) } )
    } {}
}

// A stored turn; a tool's result is stored behind the call it answers, which
// is the last one given back so far.
@ __web_push_turn inout ( Vec ChatMsg ) msgs String role String text → v {
    : ~ ChatMsg m ( chat_msg ( string_data role ) ( string_data text ) )
    ? ( nurl_str_eq ( string_data role ) `tool` ) {
        : ~ i q - ( vec_len [ChatMsg] msgs ) 1
        ~ >= q 0 {
            : ( Vec ToolCall ) cs . ( vec_at [ChatMsg] msgs q ) calls
            : i nc ( vec_len [ToolCall] cs )
            ? > nc 0 { = . m call_id ( string_clone . ( vec_at [ToolCall] cs - nc 1 ) id ) = q 0 } {}
            = q - q 1
        }
    } {}
    ( vec_push [ChatMsg] msgs m )
}

@ __web_msgs String sys Json history s content → ( Vec ChatMsg ) {
    : ~ ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
    ? > ( string_len sys ) 0 { ( vec_push [ChatMsg] msgs ( chat_msg `system` ( string_data sys ) ) ) } {}
    : ~ i k 0
    ~ < k ( json_arr_len history ) {
        ?? ( json_arr_get history k ) {
            T mo → {
                : String role ( __api_str mo `role` `user` )
                : String text ( __api_str mo `content` `` )
                ? ( nurl_str_eq ( string_data role ) `tool_call` ) { ( __web_fold_call msgs mo ) } { ( __web_push_turn msgs role text ) }
            }
            F → {}
        }
        = k + k 1
    }
    ( vec_push [ChatMsg] msgs ( chat_msg `user` content ) )
    ^ msgs
}

// GET /web/conversations — this client's conversations, newest first.
@ __web_conversations HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : Json arr ( hist_list_conversations ( string_data guid ) )
    : String txt ( json_stringify arr )
    : HttpResponse r ( __web_json resp ( string_data txt ) )
    ^ r
}

// GET /web/conversations/:id/messages — only if this client owns it.
@ __web_messages HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : ~ i conv -1
    ?? ( params_get ps `id` ) {
        T idv → {
            ?? ( string_to_int idv ) { T n → { = conv n } F _ → {} }
        }
        F → {}
    }
    : String owner ( hist_conversation_owner conv )
    : b owns ( nurl_str_eq ( string_data owner ) ( string_data guid ) )
    ? owns {} {
        ^ ( response_text 404 `{"error":"not found"}\n` )
    }
    : Json all ( hist_get_messages conv )
    // (a reply that called MCP tools: each call, as it was made, with the
    // reply's text before it — kept as rows of their own, __web_step_call)
    : Json arr ( json_arr_new )
    // (the last reply's place in `arr`: a call's results come between it
    // and the next call)
    : ~ i last -1
    : ~ i k 0
    ~ < k ( json_arr_len all ) {
        ?? ( json_arr_get all k ) {
            T mo → {
                : String role ( __api_str mo `role` `` )
                ? ( nurl_str_eq ( string_data role ) `tool_call` ) {
                    : ToolCall tc ( __web_stored_call ( __api_str mo `content` `` ) )
                    ? >= last 0 {
                        ?? ( json_arr_get arr last ) {
                            T am → {
                                ? ( json_obj_has am `calls` ) {} { : b _l ( json_obj_set am `calls` ( json_arr_new ) ) }
                                ?? ( json_obj_get am `calls` ) {
                                    T cs → {
                                        : Json co ( json_obj_new )
                                        : b _n ( json_obj_set co `name` ( json_str_lit ( string_data . tc name ) ) )
                                        : b _a ( json_obj_set co `args` ( json_str_lit ( string_data . tc args ) ) )
                                        : b _p ( json_arr_push cs co )
                                    }
                                    F → {}
                                }
                            }
                            F → {}
                        }
                    } {}
                } {
                    ? ( nurl_str_eq ( string_data role ) `assistant` ) { = last ( json_arr_len arr ) } {}
                    : b _m ( json_arr_push arr ( json_clone mo ) )
                }
            }
            F → {}
        }
        = k + k 1
    }
    : String txt ( json_stringify arr )
    : HttpResponse r ( __web_json resp ( string_data txt ) )
    ^ r
}

// ── the web chat's MCP servers (src/mcp.nu) ─────────────────────────

// {servers: [{name, type, line, status, error, tools}], model_tools}: 1
// the model's template takes tools, 0 it does not, -1 no model is loaded.
@ __web_mcp_reply HttpResponse resp → HttpResponse {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `servers` ( mcp_list_json ) )
    : b up ?? ( __api_llm_opt ) { T _m → T F → F }
    : b _2 ( json_obj_set o `model_tools` ( json_int ? up ? g_api_tools 1 0 -1 ) )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/mcp
@ __web_mcp HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    ^ ( __web_mcp_reply ( response_new 200 ) )
}

@ __web_err i status s msg → HttpResponse {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `error` ( json_str_lit msg ) )
    : String txt ( json_stringify o )
    ( string_push_char txt 10 )
    ^ ( response_text status ( string_data txt ) )
}

// POST /web/mcp  {name, server: {command, args, env} | {url, headers}}
// Saved to the config and started (a command runs here, as this server's
// user); the list as GET's.
@ __web_mcp_add HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    ?? ( __api_body_json req ) {
        F _ → { ^ ( __web_err 400 `invalid JSON body` ) }
        T j → {
            : String name ( string_trim ( __api_str j `name` `` ) )
            : Json ent ?? ( json_obj_get j `server` ) { T e → ( json_clone e ) F → ( json_null ) }
            // a command runs as nurllama's user: a server with no token
            // that the network reaches would run one for anyone there
            ? & & == g_api_auth 0 ! g_api_loopback & ( json_is_obj ent ) ( json_obj_has ent `command` ) {
                ^ ( __web_err 403 `this server has no token and the network reaches it: a command server is not added here (anyone who reaches it could run commands as nurllama's user) — give it a token (nurllama start), or add a server by its URL` )
            } {}
            : String why ( mcp_add ( __api_cfg_root ) ( string_data name ) ent )
            ? > ( string_len why ) 0 { ^ ( __web_err 400 ( string_data why ) ) } {}
            ^ ( __web_mcp_reply ( response_new 200 ) )
        }
    }
}

// DELETE /web/mcp/:name — stopped, and no longer in the config.
@ __web_mcp_delete HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String name ?? ( params_get ps `name` ) { T v → v F → ( string_new ) }
    : ~ String why ( string_new )
    : i r ( mcp_remove ( __api_cfg_root ) ( string_data name ) why )
    ? == r 0 { ^ ( __web_err 404 `no such MCP server` ) } {}
    ? < r 0 { ^ ( __web_err 500 ( string_data why ) ) } {}
    ^ ( __web_mcp_reply ( response_new 200 ) )
}

// DELETE /web/conversations/:id — only if this client owns it.
@ __web_delete HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : ~ i conv -1
    ?? ( params_get ps `id` ) {
        T idv → {
            ?? ( string_to_int idv ) { T n → { = conv n } F _ → {} }
        }
        F → {}
    }
    // (its files go once no attachment — a branch's — keeps them)
    ( mutex_lock g_web_conv )
    : ( Vec String ) files ( hist_conv_files conv )
    : b ok ( hist_delete_conversation conv ( string_data guid ) )
    ? ok {
        : ~ i k 0
        ~ < k ( vec_len [String] files ) {
            : String f ( vec_at [String] files k )
            ? == 0 ( hist_file_refs ( string_data f ) ) {
                : !v IoErr _x ( file_delete ( string_data ( path_join ( string_data ( __web_uploads_dir ) ) ( string_data f ) ) ) )
            } {}
            = k + k 1
        }
    } {}
    ( mutex_unlock g_web_conv )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `ok` ( json_bool ok ) )
    : String txt ( json_stringify o )
    : HttpResponse r ( __web_json resp ( string_data txt ) )
    ^ r
}

// POST /web/chat  { "conversation_id": N|null, "content": "…" }
// Persists the user turn, generates a reply against the conversation's
// full history, persists that too, and returns { conversation_id, reply }.
@ __web_chat HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : b _e ( hist_ensure_client ( string_data guid ) ( hist_now ) )
    : ~ i rc_status 200
    : ~ String out_txt ( string_new )
    ?? ( __api_body_json req ) {
        F _ → {
            = rc_status 400
            = out_txt ( string_from `{"error":"invalid JSON body"}` )
        }
        T j → {
            : String content ( __api_str j `content` `` )
            ? == 0 ( string_len content ) {
                = rc_status 400
                = out_txt ( string_from `{"error":"empty content"}` )
            } {
                : ~ i conv -1
                ?? ( json_obj_get j `conversation_id` ) {
                    T cv → { ?? ( json_num_as_i cv ) { T n → { = conv n } F → {} } }
                    F → {}
                }
                // an unknown or someone-else's conversation starts a new one
                ? >= conv 0 {
                    : String own ( hist_conversation_owner conv )
                    ? ( nurl_str_eq ( string_data own ) ( string_data guid ) ) {} { = conv -1 }
                } {}
                ? < conv 0 {
                    = conv ( hist_new_conversation ( string_data guid ) ( string_data ( __api_cfg_model ) ) ( hist_now ) )
                } {}
                // (one generation at a time, and the turns of it stored
                // under the same lock: two requests of a conversation can
                // neither interleave their turns nor miss each other's)
                // (a generation that failed answers 500 with why, and the
                // lock is given back: __api_gen_locked)
                : ~ ! String String wr @ !String String { F ( string_from `could not read your system prompt — try again` ) }
                : ApiGenEnd ge ( __api_gen_locked \ → v {
                    // the prior turns (before adding this one) are the context
                    : Json history ( hist_get_messages conv )
                    // (the client's system prompt is read first: a failed read
                    // refuses the turn — not stored, not answered without it)
                    ?? ( hist_read_system ( string_data guid ) ) {
                        T sys → {
                            : b _u ( hist_add_message conv `user` ( string_data content ) ( hist_now ) )
                            = wr ( __web_reply sys history ( string_data content ) )
                        }
                        F _ → {}
                    }
                    ?? wr {
                        T rp → { : b _a ( hist_add_message conv `assistant` ( string_data rp ) ( hist_now ) ) }
                        F _ → {}
                    }
                } )
                ?? . ge why {
                    T why → { = wr @ !String String { F ( string_clone why ) } }
                    F → {}
                }
                ?? wr {
                    T reply → {
                        : Json o ( json_obj_new )
                        : b _1 ( json_obj_set o `conversation_id` ( json_int conv ) )
                        : b _2 ( json_obj_set o `reply` ( json_str_lit ( string_data reply ) ) )
                        = out_txt ( json_stringify o )
                    }
                    F emsg → {
                        = rc_status 500
                        : Json eo ( json_obj_new )
                        : b _e1 ( json_obj_set eo `error` ( json_str_lit ( string_data emsg ) ) )
                        = out_txt ( json_stringify eo )
                    }
                }
            }
        }
    }
    // A failure answers on `resp` too: it carries the Set-Cookie a first
    // contact was given, and the conversation just made for that cookie
    // stays reachable (a fresh response dropped it, and the client never
    // saw its own conversation again).
    = . resp status rc_status
    : HttpResponse r ( __web_json resp ( string_data out_txt ) )
    ^ r
}

// ── the web UI's model management, downloads and live log ────────────

// POST /web/chat/stream  { conversation_id, content, attachments?, think?, effort?, model?, max_tokens?, min_tokens? }
// (`effort`: the reasoning effort while thinking, one of the model's
// /web/models `efforts`; "" its template's default. `model`: the model the
// page's menus are for — another one is refused with 409)
// The chat as the page wants it: the reasoning and the answer stream as
// they are generated (API_WEB frames), the answer is kept in the
// conversation when the reply is over. `attachments` are ids of the
// client's own uploads (POST /web/uploads): they become the user turn's.
@ __web_chat_stream TcpConn c HttpRequest req → b {
    ? ( __api_authed req ) {} { ^ ( __api_error_chunked c API_WEB 401 `unauthorized` `` ) }
    : String guid ?? ( request_cookie req `nl_client` ) { T g → g F → ( string_new ) }
    ? == 0 ( string_len guid ) { ^ ( __api_error_chunked c API_WEB 400 `no session cookie — reload the page` `` ) } {}
    : b _e ( hist_ensure_client ( string_data guid ) ( hist_now ) )
    ?? ( __api_body_json req ) {
        F _ → { ^ ( __api_error_chunked c API_WEB 400 `invalid JSON body` `` ) }
        T j → {
            : String content ( __api_str j `content` `` )
            : ( Vec i ) atts ( __web_att_ids j )
            : ~ i conv -1
            ?? ( json_obj_get j `conversation_id` ) {
                T cv → { ?? ( json_num_as_i cv ) { T n → { = conv n } F → {} } }
                F → {}
            }
            : b think ( __api_bool j `think` F )
            : String effort ( __api_str j `effort` `` )
            : String want ( __api_str j `model` `` )
            : i npredict ( __api_num_i j `max_tokens` 8192 )
            : i nleast ( __api_num_i j `min_tokens` 0 )
            // the MCP servers that are due, started before the generation
            // lock is taken: a slow one holds up this reply, not every
            // other generation and model load — and only for a model that
            // may be offered their tools (one whose template takes none
            // waits for no server). The model is asked again under the
            // lock, and the reply is made with the one asked of there: a
            // default changed meanwhile to one that takes tools, when the
            // servers were not started, gives the lock back, starts them,
            // and takes it again (once: then they have been started).
            : ~ b ensured F
            ? & ( mcp_any ) ( __api_model_takes_tools ( string_data ( __api_cfg_model ) ) ) {
                ( mcp_ensure )
                = ensured T
            } {}
            // (a failed generation as the API routes': __api_stream_hook)
            : ~ b r T
            : ~ b again T
            ~ again {
                = again F
                : ApiGenEnd ge ( __api_gen_locked \ → v {
                    : String now ( __api_cfg_model )
                    ? & & ! ensured ( mcp_any ) ( __api_model_takes_tools ( string_data now ) ) { = again T } {
                        = r ( __web_stream_gen c ( string_data guid ) conv ( string_data content ) atts think ( string_data effort ) ( string_data want ) npredict nleast ( string_data now ) )
                    }
                } )
                ?? . ge why {
                    T why → { ? . ge opened {} { = r ( __api_error_chunked c API_WEB 500 ( string_data why ) `` ) } }
                    F → {}
                }
                ? again {
                    ( mcp_ensure )
                    = ensured T
                } {}
            }
            ^ r
        }
    }
}

: i WEB_ATT_MAX 16  // files one message sends (the rest are left out)
: i WEB_TOOL_ROUNDS 16  // a web chat reply's rounds of tool calls at most (src/mcp.nu's tools)

// The uploads a message names (`attachments`: ids): each once, in order,
// WEB_ATT_MAX at most — whose they are is looked at by the caller.
@ __web_att_ids Json j → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    ?? ( json_obj_get j `attachments` ) {
        T av → {
            : ~ i k 0
            ~ & < k ( json_arr_len av ) < ( vec_len [i] out ) WEB_ATT_MAX {
                ?? ( json_arr_get av k ) {
                    T x → {
                        ?? ( json_num_as_i x ) {
                            T n → {
                                : ~ b seen F
                                : ~ i q 0
                                ~ < q ( vec_len [i] out ) {
                                    ? == ( vec_at [i] out q ) n { = seen T } {}
                                    = q + q 1
                                }
                                ? seen {} { ( vec_push [i] out n ) }
                            }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// The web stream's generation, under g_api_gen (`atts`: the uploads the
// message names; `conv0`: the conversation it goes on, -1 a new one).
// `model0`: the default model as it was when the lock was taken (the
// MCP servers were started, or not, for it).
@ __web_stream_gen TcpConn c s guid i conv1 s content ( Vec i ) atts0 b think s effort s want i npredict i nleast s model0 → b {
    // (under the lock: two streams cannot both send one upload; only this
    // client's that no message has taken yet)
    : ( Vec i ) atts ( hist_att_unsent atts0 guid )
    ? & == 0 ( nurl_str_len content ) == 0 ( vec_len [i] atts ) { ^ ( __api_error_chunked c API_WEB 400 `empty content` `` ) } {}
    : ~ i conv0 conv1
    ? >= conv0 0 {
        : String own ( hist_conversation_owner conv0 )
        ? ( nurl_str_eq ( string_data own ) guid ) {} { = conv0 -1 }
    } {}
    : String model ( string_from model0 )
    ? == 0 ( string_len model ) {
        ^ ( __api_error_chunked c API_WEB 400 `no model is selected — pick one from the model menu` `` )
    } {}
    // (the page says which model its menus are for: another browser
    // switched it meanwhile — refused, under the lock, before anything is
    // stored, so the page takes the new model's menus and the message waits)
    ? & > ( nurl_str_len want ) 0 == 0 ( nurl_str_eq want ( string_data model ) ) {
        : String wm ( string_from `the model was changed to ` )
        ( string_push_str wm ( string_data ( __api_disp ( string_data model ) ) ) )
        ( string_push_str wm ` by another browser — check Think and Effort, then send again` )
        ^ ( __api_error_chunked c API_WEB 409 ( string_data wm ) `` )
    } {}
    : String lerr ( __api_ensure ( string_data model ) )
    ? > ( string_len lerr ) 0 { ^ ( __api_error_chunked c API_WEB 500 ( string_data lerr ) `` ) } {}
    ? & > nleast 0 ( llm_is_diffusion ( __api_llm ) ) {
        ^ ( __api_error_chunked c API_WEB 400 `a diffusion model takes no min tokens — clear the field` `` )
    } {}
    // (an effort the model does not take — a menu of the model before:
    // another browser switched it — is refused, not mapped to another)
    ? & think > ( nurl_str_len effort ) 0 {
        : Json ef ( __api_efforts ( string_data model ) )
        : ~ b known F
        : ~ i ek 0
        ~ < ek ( json_arr_len ef ) {
            ?? ( json_arr_get ef ek ) { T ev → { ? ( nurl_str_eq ( json_str_data ev ) effort ) { = known T } {} } F → {} }
            = ek + ek 1
        }
        ? known {} {
            : String em ( string_from `this model takes no reasoning effort '` )
            ( string_push_str em effort )
            ( string_push_str em `' (the model was changed meanwhile?) — pick the effort again` )
            ^ ( __api_error_chunked c API_WEB 409 ( string_data em ) `` )
        }
    } {}
    // (the client's system prompt first: a failed read refuses the turn
    // before it is stored, rather than answering without the prompt)
    : ~ String sys ( string_new )
    ?? ( hist_read_system guid ) {
        T v → { = sys v }
        F _ → { ^ ( __api_error_chunked c API_WEB 500 `could not read your system prompt — try again` `` ) }
    }
    // the turns so far and this one with its files, as they will be stored:
    // a prompt the model cannot take is refused before anything is kept
    : Json history ? >= conv0 0 ( hist_get_messages conv0 ) ( json_arr_new )
    : Json turn ( json_obj_new )
    : b _r ( json_obj_set turn `role` ( json_str_lit `user` ) )
    : b _c ( json_obj_set turn `content` ( json_str_lit content ) )
    : Json refs ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [i] atts ) {
        : Json ro ( json_obj_new )
        : b _i ( json_obj_set ro `id` ( json_int ( vec_at [i] atts k ) ) )
        : b _p ( json_arr_push refs ro )
        = k + k 1
    }
    : b _a ( json_obj_set turn `attachments` refs )
    : b _h ( json_arr_push history turn )
    : ~ ( Vec ( Vec u ) ) imgs ( vec_new [( Vec u )] )
    : ~ ( Vec ChatMsg ) msgs ( __web_msgs_img sys history ( __api_vision_on ) imgs )
    : ~ ChatOpts opts ( chat_opts_none )
    = . opts thinking ? think 1 0
    ? think { = . opts effort ( string_from effort ) } {}
    // the MCP servers' tools (src/mcp.nu), when the model's template takes
    // tools; else the page is told why there are none
    : ~ String note ( string_new )
    // (what each tool's name meant when it was offered: a call goes there)
    : ~ McpOffer offer ( mcp_offer_none )
    ? ( mcp_any ) {
        ? g_api_tools {
            // (started before the lock: __web_chat_stream)
            = offer ( mcp_offer )
            = . opts tools ( json_clone . offer tools )
            = . opts tfmt g_api_tfmt
            : String st ( mcp_starting_names )
            ? > ( string_len st ) 0 {
                = note ( string_from `still starting, not offered to this reply: ` )
                ( string_push_str note ( string_data st ) )
            } {
                ? == 0 ( json_arr_len . opts tools ) { = note ( string_from `no MCP server is running: open MCP servers… to see why` ) } {}
            }
        } { = note ( string_from `this model's chat template takes no tools: the MCP servers' tools are not offered to it` ) }
    } {}
    : b tools_on > ( json_arr_len . opts tools ) 0
    : String prompt ( chat_render_marked g_api_style msgs opts )
    ?? ( __api_llm_opt ) {
        T m → {
            : Tok t ( Tok_share ( llm_tok m ) )
            : ~ String ierr ( string_new )
            : ImgPrompt pr ( __api_prompt_ids t prompt ( vec_len [( Vec u )] imgs ) )
            : ( Vec i ) pids ( vec_clone [i] . pr ids )
            // (refused before the turn is stored, so it can be sent again
            // with its files)
            : String pe ( __api_pad_check t pr ( vec_len [( Vec u )] imgs ) )
            ? > ( string_len pe ) 0 {
                ^ ( __api_error_chunked c API_WEB 400 ( string_data pe ) `` )
            } {}
            : i extra ( __api_img_extra m imgs ierr )
            ? < extra 0 { ^ ( __api_error_chunked c API_WEB 400 ( string_data ierr ) `` ) } {}
            ? >= + extra ( vec_len [i] pids ) ( llm_n_ctx m ) {
                ^ ( __api_error_chunked c API_WEB 400 `this message (with its files) does not fit in the model's context — shorten it, send fewer files, or start a new chat` `context_length_exceeded` )
            } {}
        }
        F → {}
    }
    // (stored under g_web_conv: a conversation deleted meanwhile takes
    // no turn, and its files are not left behind)
    ( mutex_lock g_web_conv )
    : ~ i conv conv0
    : ~ b gone F
    ? >= conv 0 { = gone == 0 ( string_len ( hist_conversation_owner conv ) ) } {}
    ? & ! gone < conv 0 { = conv ( hist_new_conversation guid ( string_data model ) ( hist_now ) ) } {}
    : i umsg ? gone -1 ( hist_add_user_turn conv content atts guid ( hist_now ) )
    ( mutex_unlock g_web_conv )
    ? gone { ^ ( __api_error_chunked c API_WEB 404 `this conversation was deleted` `` ) } {}
    ? < umsg 0 { ^ ( __api_error_chunked c API_WEB 500 `could not store your message — try again` `` ) } {}
    : b open ( chat_think_opened g_api_style prompt )
    // Qwen's own advice for a thinking model: no greedy decoding (it loops)
    : ~ GenReq rq @ GenReq { API_WEB ( string_clone model ) prompt T npredict nleast ? think 0.6 0.7 20 ? think 0.95 0.8 % ( now_ms ) 1000000 ( vec_new [String] ) F ( string_new ) ( now_seconds ) T open g_api_style conv 0 0 tools_on ( json_clone . opts tools ) ( string_new ) T ( string_new ) 0.0 0.0 ( vec_new [i] ) ( vec_new [f] ) F F -1 1 0 -1 umsg 0 0 ( monotonic_ns ) 0 0 imgs tools_on F 0 note ( json_arr_new ) 0 }
    : ~ b r ( __api_generate c rq )
    // a reply that called: each call run, its result sent and given to the
    // model, and the reply goes on — WEB_TOOL_ROUNDS rounds at most (the
    // last one is offered no tools). Each round is kept as it ends: a
    // round after it that fails, or a client that leaves, does not take
    // the calls made and their results away.
    ~ . rq called {
        = . rq called F
        : String full ( __api_get_last )
        : Parts ps ( _api_parts full T . rq think_open . rq style )
        : String ans ( __api_utf8 . ps answer )
        : ToolParse tp ( __api_reply_tools rq ans )
        ( __web_step rq `assistant` ( string_data . tp content ) )
        ( vec_push [ChatMsg] msgs @ ChatMsg { ( string_from `assistant` ) ( string_clone . tp content ) F ( string_new ) ( __web_calls . tp calls ) ( string_new ) } )
        : ~ i k 0
        ~ < k ( vec_len [ToolCall] . tp calls ) {
            : ToolCall tc ( vec_at [ToolCall] . tp calls k )
            : Json f1 ( json_obj_new )
            : b _1 ( json_obj_set f1 `t` ( json_str_lit `tool` ) )
            : b _2 ( json_obj_set f1 `name` ( json_str_lit ( string_data . tc name ) ) )
            : b _3 ( json_obj_set f1 `args` ( json_str_lit ( string_data . tc args ) ) )
            ? ( __api_write_str c ( __web_frame f1 ) ) {} {
                ( __web_keep_steps rq )
                ^ T
            }
            : Json args ?? ( json_parse ( string_data . tc args ) ) { T a → a F _ → ( json_obj_new ) }
            : McpText res ( mcp_call offer ( string_data . tc name ) args )
            : String lm ( string_from `  (tool ` )
            ( string_push_str lm ( string_data . tc name ) )
            ( string_push_str lm ? . res err `: failed)` `)` )
            ( weblog ( string_data lm ) )
            : Json f2 ( json_obj_new )
            : b _4 ( json_obj_set f2 `t` ( json_str_lit `tool_result` ) )
            : b _5 ( json_obj_set f2 `name` ( json_str_lit ( string_data . tc name ) ) )
            : b _6 ( json_obj_set f2 `text` ( json_str_lit ( string_data . res text ) ) )
            : b _7 ( json_obj_set f2 `error` ( json_bool . res err ) )
            // (a failed call's result says so, to the model as to the page)
            : String said ? . res err ( string_from `Error: ` ) ( string_new )
            ( string_push_str said ( string_data . res text ) )
            ( __web_step_call rq tc )
            ( __web_step rq `tool` ( string_data said ) )
            : ~ ChatMsg rm ( chat_msg `tool` ( string_data said ) )
            = . rm call_id ( string_clone . tc id )
            ( vec_push [ChatMsg] msgs rm )
            ? ( __api_write_str c ( __web_frame f2 ) ) {} {
                ( __web_keep_steps rq )
                ^ T
            }
            = k + k 1
        }
        ( __web_keep_steps rq )
        = . rq round + . rq round 1
        // the last round: no tools offered — the model answers with what it
        // has (a call it wrote then would be run by nobody), and the page
        // is told why
        ? >= + . rq round 1 WEB_TOOL_ROUNDS {
            = . rq more F
            = . rq tools_on F
            = . rq tools ( json_arr_new )
            = . opts tools ( json_arr_new )
            : Json fn ( json_obj_new )
            : b _n1 ( json_obj_set fn `t` ( json_str_lit `note` ) )
            : String nt ( string_from `the reply has made its ` )
            ( string_push_int nt - WEB_TOOL_ROUNDS 1 )
            ( string_push_str nt ` rounds of tool calls: the model answers now, offered no tools` )
            : b _n2 ( json_obj_set fn `text` ( json_str_lit ( string_data nt ) ) )
            ? ( __api_write_str c ( __web_frame fn ) ) {} { ^ T }
        } {}
        = . rq prompt ( chat_render_marked g_api_style msgs opts )
        = . rq think_open ( chat_think_opened g_api_style . rq prompt )
        = r ( __api_generate c rq )
    }
    ^ r
}

// A copy of `cs`, each call its own.
@ __web_calls ( Vec ToolCall ) cs → ( Vec ToolCall ) {
    : ~ ( Vec ToolCall ) out ( vec_new [ToolCall] )
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] cs ) {
        : ToolCall tc ( vec_at [ToolCall] cs k )
        ( vec_push [ToolCall] out @ ToolCall { ( string_clone . tc id ) ( string_clone . tc name ) ( string_clone . tc args ) } )
        = k + k 1
    }
    ^ out
}

// A message of a reply's tool rounds, kept as the round ends
// (__web_keep_steps): the reply's text before its calls (`assistant`),
// each call made (`tool_call`, __web_step_call) and its result (`tool`).
@ __web_step inout GenReq rq s role s content → v {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `role` ( json_str_lit role ) )
    : b _2 ( json_obj_set o `content` ( json_str_lit content ) )
    : b _3 ( json_arr_push . rq steps o )
}

// A call made, kept as it was sent: {id, name, arguments} — the arguments
// the JSON the tool was given (the parse that knew the tools' schemas
// made them; the model's markup read again without them could differ).
@ __web_step_call inout GenReq rq ToolCall tc → v {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_str_lit ( string_data . tc id ) ) )
    : b _2 ( json_obj_set o `name` ( json_str_lit ( string_data . tc name ) ) )
    : Json a ?? ( json_parse ( string_data . tc args ) ) { T j → j F _ → ( json_str_lit ( string_data . tc args ) ) }
    : b _3 ( json_obj_set o `arguments` a )
    ( __web_step rq `tool_call` ( string_data ( json_stringify o ) ) )
}

// A stored `tool_call` row's call again ({} arguments when it cannot be
// read).
@ __web_stored_call String content → ToolCall {
    ?? ( json_parse ( string_data content ) ) {
        T o → {
            : String args ?? ( json_obj_get o `arguments` ) {
                T a → ? ( json_is_str a ) ( string_from ( json_str_data a ) ) ( json_stringify a )
                F → ( string_from `{}` )
            }
            ^ @ ToolCall { ( __api_str o `id` `` ) ( __api_str o `name` `` ) args }
        }
        F _ → {}
    }
    ^ @ ToolCall { ( string_new ) ( string_new ) ( string_from `{}` ) }
}

// The tool rounds' messages not yet kept, kept now — once: they leave
// `rq` as they are stored. (Not into a conversation deleted meanwhile.)
@ __web_keep_steps inout GenReq rq → v {
    ? == 0 ( json_arr_len . rq steps ) { ^ } {}
    ( mutex_lock g_web_conv )
    : b live > ( string_len ( hist_conversation_owner . rq conv ) ) 0
    : ~ i k 0
    ~ & live < k ( json_arr_len . rq steps ) {
        ?? ( json_arr_get . rq steps k ) {
            T o → { : i _s ( hist_add_message_id . rq conv ( string_data ( __api_str o `role` `` ) ) ( string_data ( __api_str o `content` `` ) ) ( hist_now ) ) }
            F → {}
        }
        = k + k 1
    }
    ( mutex_unlock g_web_conv )
    = . rq steps ( json_arr_new )
}

// The web chat's reply is over: keep its answer (a reasoning model's
// reasoning is cut off as the APIs cut it). The stored message's id, -1
// when there was nothing to keep. (Its tool rounds were kept as each
// ended.)
@ __web_store_reply GenReq rq s full → i {
    : String fs ( string_from full )
    : Parts ps ( _api_parts fs T . rq think_open . rq style )
    // (not into a conversation deleted while it was written)
    ( mutex_lock g_web_conv )
    : b live > ( string_len ( hist_conversation_owner . rq conv ) ) 0
    : i id ? | ! live == 0 ( nurl_str_len full ) -1 ( hist_add_message_id . rq conv `assistant` ( string_data ( __api_utf8 . ps answer ) ) ( hist_now ) )
    ( mutex_unlock g_web_conv )
    ^ id
}

// ── attachments ─────────────────────────────────────────────────────

: i WEB_UPLOAD_MAX 67108864  // 64 MiB a file (the request body cap; the http package reads a
// whole body before any route sees it, so every worker may hold one)
: i WEB_TEXT_MAX 262144  // a text file the model reads whole: 256 KiB at most

@ __web_uploads_dir → String { ^ ( path_join ( string_data ( __api_cfg_root ) ) `uploads` ) }

// `raw` made safe to be a file's display name: its last path component,
// no control characters or quotes, at most 200 bytes ("file" when nothing
// is left).
@ __web_file_name String raw → String {
    : i n ( string_len raw )
    : ~ i from 0
    : ~ i k 0
    ~ < k n {
        : i ch ( string_get raw k )
        ? | == ch 47 == ch 92 { = from + k 1 } {}
        = k + k 1
    }
    : String out ( string_new )
    = k from
    ~ & < k n < ( string_len out ) 200 {
        : i ch ( string_get raw k )
        ? | < ch 32 | == ch 34 == ch 127 {} { ( string_push_char out ch ) }
        = k + k 1
    }
    // (not cut inside a character: when the next byte goes on one, the
    // last character's bytes go too)
    : ~ i e ( string_len out )
    ? & < k n == 128 & ( string_get raw k ) 192 {
        ~ & > e 0 == 128 & ( string_get out - e 1 ) 192 { = e - e 1 }
        ? > e 0 { = e - e 1 } {}
    } {}
    : String trimmed ( string_trim ( string_substr out 0 e ) )
    ? == 0 ( string_len trimmed ) { ^ ( string_from `file` ) } {}
    ^ trimmed
}

// The bytes as text the model can read: valid UTF-8, no NUL, not too long.
@ __web_as_text ( Vec u ) bytes → ?String {
    : i n ( vec_len [u] bytes )
    ? > n WEB_TEXT_MAX { ^ @ ?String { F } } {}
    : ~ i k 0
    ~ < k n {
        ? == 0 ( vec_at [u] bytes k ) { ^ @ ?String { F } } {}
        = k + k 1
    }
    : String t ( bytes_to_str bytes )
    ? ( utf8_valid ( string_data t ) ) { ^ @ ?String { T t } } {}
    ^ @ ?String { F }
}

// A user turn's text as the model gets it: what was typed, then each file
// sent with it — a text file's contents in an <attachment> element, any
// other kind named (this model cannot see an image, a video or a binary).
@ __web_turn_text Json mo → String {
    : ~ ( Vec ( Vec u ) ) none ( vec_new [( Vec u )] )
    ^ ( __web_turn_text_img mo 0 none )
}

// A PNG or JPEG file's bytes (what the vision tower reads)?
@ __web_is_image ( Vec u ) b → b {
    : i n ( vec_len [u] b )
    // (PNG's whole signature: 89 'PNG' CR LF 1A LF)
    ? & >= n 8 & & & == ( vec_at [u] b 0 ) 137 == ( vec_at [u] b 1 ) 80 & == ( vec_at [u] b 2 ) 78 == ( vec_at [u] b 3 ) 71 & & == ( vec_at [u] b 4 ) 13 == ( vec_at [u] b 5 ) 10 & == ( vec_at [u] b 6 ) 26 == ( vec_at [u] b 7 ) 10 { ^ T } {}
    ? & >= n 3 & == ( vec_at [u] b 0 ) 255 & == ( vec_at [u] b 1 ) 216 == ( vec_at [u] b 2 ) 255 { ^ T } {}
    ^ F
}

// T when an upload of type `mime` may be an image: an image type, or one
// that says nothing (an upload sent without a Content-Type) — its bytes
// decide (__web_is_image).
@ __web_may_be_image s mime → b {
    ^ | | != 0 ( nurl_str_starts mime `image/` ) == 0 ( nurl_str_len mime ) != 0 ( nurl_str_eq mime `application/octet-stream` )
}

// The same, by `mode`: 0 as above; 1 (a model that sees) a PNG or JPEG
// goes to `imgs`, its placeholder before what was typed; 2 (a /remote
// agent, which fetches the images itself) a PNG or JPEG is left out.
@ __web_turn_text_img Json mo i mode inout ( Vec ( Vec u ) ) imgs → String {
    : b vision > mode 0
    : ~ String out ( __api_str mo `content` `` )
    : ~ String pre ( string_new )
    ?? ( json_obj_get mo `attachments` ) {
        T aa → {
            : ~ i k 0
            ~ < k ( json_arr_len aa ) {
                ?? ( json_arr_get aa k ) {
                    T ao → {
                        : i aid ( __api_num_i ao `id` -1 )
                        ?? ( hist_att_get aid ) {
                            T ha → {
                                : String fpath ( path_join ( string_data ( __web_uploads_dir ) ) ( string_data . ha file ) )
                                : ~ ? String txt @ ?String { F }
                                : ~ b seen F
                                ? & vision ( __web_may_be_image ( string_data . ha mime ) ) {
                                    ?? ( read_file_bytes ( string_data fpath ) ) {
                                        T bs → {
                                            ? ( __web_is_image bs ) {
                                                ? == mode 1 {
                                                    ( vec_push [( Vec u )] imgs bs )
                                                    ( string_push_str pre ( string_data ( chat_image_mark - ( vec_len [( Vec u )] imgs ) 1 ) ) )
                                                } {}
                                                = seen T
                                            } {}
                                        }
                                        F _ → {}
                                    }
                                } {}
                                ? & ! seen <= . ha size WEB_TEXT_MAX {
                                    ?? ( read_file_bytes ( string_data fpath ) ) { T bs → { = txt ( __web_as_text bs ) } F _ → {} }
                                } {}
                                ? seen {} {
                                    ? > ( string_len out ) 0 { ( string_push_str out `\n\n` ) } {}
                                    ?? txt {
                                        T t → {
                                            ( string_push_str out `<attachment name="` )
                                            ( string_push_str out ( string_data . ha name ) )
                                            ( string_push_str out `">\n` )
                                            ( string_push_str out ( string_data t ) )
                                            ? ( string_ends_with t `\n` ) {} { ( string_push_char out 10 ) }
                                            ( string_push_str out `</attachment>` )
                                        }
                                        F → {
                                            ( string_push_str out `[attached: ` )
                                            ( string_push_str out ( string_data . ha name ) )
                                            ( string_push_str out ` (` )
                                            ( string_push_str out ( string_data . ha mime ) )
                                            ( string_push_str out `, ` )
                                            ( string_push_int out . ha size )
                                            ( string_push_str out ` bytes) — not text, so its contents are not shown to you]` )
                                        }
                                    }
                                }
                            }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ? > ( string_len pre ) 0 {
        ( string_push_str pre ( string_data out ) )
        ^ pre
    } {}
    ^ out
}

// A web chat's messages: the client's system prompt (when it set one) and
// the stored turns, each user turn with its files.
@ __web_msgs_all String sys Json history → ( Vec ChatMsg ) {
    : ~ ( Vec ( Vec u ) ) none ( vec_new [( Vec u )] )
    ^ ( __web_msgs_img sys history F none )
}

// The same, `vision` on: the turns' images to `imgs`, in order.
@ __web_msgs_img String sys Json history b vision inout ( Vec ( Vec u ) ) imgs → ( Vec ChatMsg ) {
    : ~ ( Vec ChatMsg ) msgs ( vec_new [ChatMsg] )
    ? > ( string_len sys ) 0 { ( vec_push [ChatMsg] msgs ( chat_msg `system` ( string_data sys ) ) ) } {}
    : ~ i k 0
    ~ < k ( json_arr_len history ) {
        ?? ( json_arr_get history k ) {
            T mo → {
                : String role ( __api_str mo `role` `user` )
                : String text ( __web_turn_text_img mo ? vision 1 0 imgs )
                ? ( nurl_str_eq ( string_data role ) `tool_call` ) { ( __web_fold_call msgs mo ) } { ( __web_push_turn msgs role text ) }
            }
            F → {}
        }
        = k + k 1
    }
    ^ msgs
}

// POST /web/uploads?name=FILE — the body is the file (its Content-Type its
// kind). Kept in $NURLLAMA_HOME/uploads as the client's, sent with no
// message yet: { id, name, mime, size }.
@ __web_upload HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : b _e ( hist_ensure_client ( string_data guid ) ( hist_now ) )
    : i size ( vec_len [u] . req body )
    ? == 0 size { ^ ( response_text 400 `{"error":"empty file"}\n` ) } {}
    : String name ( __web_file_name ( __web_query req `name` ) )
    : ~ String mime ?? ( header_get . req headers `Content-Type` ) { T v → v F → ( string_new ) }
    = mime ( string_trim mime )
    ? | == 0 ( string_len mime ) > ( string_len mime ) 200 { = mime ( string_from `application/octet-stream` ) } {}
    = mime ( __web_type_of . req body mime )
    : String dir ( __web_uploads_dir )
    : !v IoErr _d ( dir_create_all ( string_data dir ) )
    : String file ( uuid_v4 )
    : String fpath ( path_join ( string_data dir ) ( string_data file ) )
    ?? ( write_file_bytes ( string_data fpath ) . req body ) {
        T _ → {}
        F _ → { ^ ( response_text 500 `{"error":"could not store the file"}\n` ) }
    }
    : i id ( hist_att_new ( string_data guid ) ( string_data name ) ( string_data mime ) size ( string_data file ) ( hist_now ) )
    ? < id 0 {
        : !v IoErr _x ( file_delete ( string_data fpath ) )
        ^ ( response_text 500 `{"error":"could not record the file"}\n` )
    } {}
    : String um ( string_from `upload: ` )
    ( string_push_str um ( string_data name ) )
    ( string_push_str um ` (` )
    ( string_push_int um size )
    ( string_push_str um ` bytes)` )
    ( weblog ( string_data um ) )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int id ) )
    : b _2 ( json_obj_set o `name` ( json_str_lit ( string_data name ) ) )
    : b _3 ( json_obj_set o `mime` ( json_str_lit ( string_data mime ) ) )
    : b _4 ( json_obj_set o `size` ( json_int size ) )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// The type of an uploaded file labelled `mime`, by its bytes where the label
// says a picture, video or sound, or nothing: what the page tells of a file —
// whether the model sees it — goes by the type. A PNG or a JPEG is one; what
// says so and is not is some file; and a text the model is given whole is a
// text (browsers call TypeScript's .ts a video).
@ __web_type_of ( Vec u ) body String mime → String {
    : s m ( string_data mime )
    : b svg != 0 ( nurl_str_starts m `image/svg` )
    ? & ( __web_may_be_image m ) ( __web_is_image body ) { ^ ( string_from ? == ( vec_at [u] body 0 ) 137 `image/png` `image/jpeg` ) } {}
    : b media & ! svg | | != 0 ( nurl_str_starts m `image/` ) != 0 ( nurl_str_starts m `video/` ) != 0 ( nurl_str_starts m `audio/` )
    ? & & media <= ( vec_len [u] body ) WEB_TEXT_MAX ( opt_is_some [String] ( __web_as_text body ) ) { ^ ( string_from `text/plain` ) } {}
    ? | != 0 ( nurl_str_eq m `image/png` ) != 0 ( nurl_str_eq m `image/jpeg` ) { ^ ( string_from `application/octet-stream` ) } {}
    ^ ( string_clone mime )
}

// The type a browser may show `m0` in place as ("": it downloads): the
// pictures, video, sound, plain text and PDF on this list, sent as the
// list has them. Anything else (HTML, SVG — a script could ride along)
// downloads.
@ __web_inline_mime s m0 → String {
    // the media type alone, in lower case (no parameters, no whitespace)
    : String mt ( string_new )
    : ( Slice u ) mv ( slice_of_str m0 )
    : ~ i k 0
    ~ & < k ( slice_len [u] mv ) != ( slice_byte mv k ) 59 {
        : i ch ( slice_byte mv k )
        ? | == ch 32 & >= ch 9 <= ch 13 {} { ( string_push_char mt ? & >= ch 65 <= ch 90 + ch 32 ch ) }
        = k + k 1
    }
    : s m ( string_data mt )
    ? != 0 ( nurl_str_eq m `text/plain` ) { ^ ( string_from `text/plain; charset=utf-8` ) } {}
    : String list ( string_from ` image/png image/jpeg image/gif image/webp image/avif image/bmp video/mp4 video/webm video/ogg audio/mpeg audio/ogg audio/wav audio/webm audio/mp4 audio/flac audio/aac application/pdf ` )
    : String key ( string_from ` ` )
    ( string_push_str key m )
    ( string_push_str key ` ` )
    ? & > ( string_len mt ) 0 ( string_contains list ( string_data key ) ) { ^ ( string_from m ) } {}
    ^ ( string_new )
}

// GET /web/uploads/:id — the file, to the client it belongs to.
@ __web_upload_get HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i id ?? ( params_get ps `id` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
    ?? ( hist_att_get id ) {
        T ha → {
            ? ( nurl_str_eq ( string_data . ha guid ) ( string_data guid ) ) {} { ^ ( response_text 404 `{"error":"not found"}\n` ) }
            : String fpath ( path_join ( string_data ( __web_uploads_dir ) ) ( string_data . ha file ) )
            ?? ( read_file_bytes ( string_data fpath ) ) {
                T bs → {
                    : String imt ( __web_inline_mime ( string_data . ha mime ) )
                    : b inl > ( string_len imt ) 0
                    ( response_set_header resp `Content-Type` ? inl ( string_data imt ) `application/octet-stream` )
                    : String cd ( string_from ? inl `inline; filename*=UTF-8''` `attachment; filename*=UTF-8''` )
                    ( string_push_str cd ( string_data ( __web_pct ( string_data . ha name ) ) ) )
                    ( response_set_header resp `Content-Disposition` ( string_data cd ) )
                    ( response_set_header resp `X-Content-Type-Options` `nosniff` )
                    ( response_set_header resp `Content-Security-Policy` `sandbox` )
                    ( response_set_header resp `Cache-Control` `private, max-age=86400` )
                    ( response_set_body_bytes resp bs )
                    ^ resp
                }
                F _ → { ^ ( response_text 404 `{"error":"the file is gone"}\n` ) }
            }
        }
        F → {}
    }
    ^ ( response_text 404 `{"error":"not found"}\n` )
}

// `t` percent-encoded for a header's filename* (RFC 5987): letters, digits
// and -._~ as they are.
@ __web_pct s t → String {
    : String out ( string_new )
    : ( Slice u ) b ( slice_of_str t )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? | | | | & >= c 48 <= c 57 & >= c 65 <= c 90 & >= c 97 <= c 122 | == c 45 == c 46 | == c 95 == c 126 {
            ( string_push_char out c )
        } {
            ( string_push_char out 37 )
            : i hi >> c 4
            : i lo & c 15
            ( string_push_char out ? < hi 10 + 48 hi + 55 hi )
            ( string_push_char out ? < lo 10 + 48 lo + 55 lo )
        }
        = k + k 1
    }
    ^ out
}

// ── branches, token counts, API sessions ────────────────────────────

// POST /web/conversations/:id/branch { message_id } — a new conversation
// holding this one's turns up to and including `message_id`:
// { conversation_id }.
@ __web_branch HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i conv ?? ( params_get ps `id` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
    : i mid ?? ( __api_body_json req ) { T j → ( __api_num_i j `message_id` -1 ) F _ → -1 }
    ( mutex_lock g_web_conv )
    : i nid ( hist_branch conv mid ( string_data guid ) ( hist_now ) )
    ( mutex_unlock g_web_conv )
    ? < nid 0 { ^ ( response_text 404 `{"error":"no such conversation or message"}\n` ) } {}
    : String bm ( string_from `branched conversation ` )
    ( string_push_int bm conv )
    ( string_push_str bm ` after message ` )
    ( string_push_int bm mid )
    ( weblog ( string_data bm ) )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `conversation_id` ( json_int nid ) )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/conversations/:id/tokens — how much of the model's context the
// conversation fills: its turns (and the client's system prompt and the
// files) through the chat template, tokenised by the resident model —
// { tokens, n_ctx, exact: true }. With no model resident, an estimate
// (a token ≈ 4 bytes): { tokens, n_ctx: 0, exact: false }.
@ __web_tokens HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i conv ?? ( params_get ps `id` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
    : String owner ( hist_conversation_owner conv )
    ? ( nurl_str_eq ( string_data owner ) ( string_data guid ) ) {} { ^ ( response_text 404 `{"error":"not found"}\n` ) }
    // (a prompt that cannot be read is no prompt to count: the turn would
    // be refused the same way)
    : ~ String sys ( string_new )
    ?? ( hist_read_system ( string_data guid ) ) {
        T v → { = sys v }
        F _ → { ^ ( response_text 500 `{"error":"could not read your system prompt"}\n` ) }
    }
    : Json history ( hist_get_messages conv )
    // (an image's tokens as the memo knows them — the vision tower is not
    // run here, beside a generation: an image not read yet is an estimate)
    : ~ ( Vec ( Vec u ) ) imgs ( vec_new [( Vec u )] )
    : ( Vec ChatMsg ) msgs ( __web_msgs_img sys history ( __api_vision_on ) imgs )
    : Json o ( json_obj_new )
    : ?Llm res ( __api_llm_opt )
    ?? res {
        T m → {
            // (the tokenizer is read-only: no need to wait for a generation)
            : Tok t ( Tok_share ( llm_tok m ) )
            // (the MCP tools a chat offers the model now are in its prompt)
            : ~ ChatOpts opts ( chat_opts_none )
            ? & g_api_tools ( mcp_any ) {
                = . opts tools . ( mcp_offer ) tools
                = . opts tfmt g_api_tfmt
            } {}
            : String prompt ( chat_render_marked g_api_style msgs opts )
            : ( Vec i ) ids ( vec_clone [i] . ( __api_prompt_ids t prompt ( vec_len [( Vec u )] imgs ) ) ids )
            : ImgToks it ( __api_img_toks t )
            : ~ i extra 0
            : ~ b exact T
            : ~ i k 0
            ~ < k ( vec_len [( Vec u )] imgs ) {
                : i nt ( __api_vis_memo_tokens it ( vec_at [( Vec u )] imgs k ) )
                ? >= nt 0 { = extra + extra - nt 1 } { = extra + extra 255 = exact F }
                = k + k 1
            }
            : b _1 ( json_obj_set o `tokens` ( json_int + extra ( vec_len [i] ids ) ) )
            : b _2 ( json_obj_set o `n_ctx` ( json_int ( llm_n_ctx m ) ) )
            : b _3 ( json_obj_set o `exact` ( json_bool exact ) )
        }
        F → {
            : ~ i bytes 0
            : ~ i k 0
            ~ < k ( vec_len [ChatMsg] msgs ) {
                = bytes + bytes ( string_len . ( vec_at [ChatMsg] msgs k ) content )
                = k + k 1
            }
            : b _4 ( json_obj_set o `tokens` ( json_int / + bytes 3 4 ) )
            : b _5 ( json_obj_set o `n_ctx` ( json_int 0 ) )
            : b _6 ( json_obj_set o `exact` ( json_bool F ) )
        }
    }
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/api-sessions — the API's chat sessions (src/apisess.nu), the
// most recently active first. Every client of the server sees them: they
// are the server's, not a browser's.
@ __web_api_sessions HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : String txt ( apis_list_json ( string_data guid ) )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/api-sessions/:id?v=VERSION — one session; its messages and last
// reply only when they changed since VERSION, its reply so far while live.
@ __web_api_session HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : i id ?? ( params_get ps `id` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
    : String vs ( __web_query req `v` )
    : i ver ?? ( string_to_int vs ) { T n → n F _ → -1 }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : String txt ( apis_get_json id ( string_data guid ) ver )
    ? == 0 ( string_len txt ) { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ^ ( __web_json resp ( string_data txt ) )
}

// A model the page can pick: a value to load it by, a label, a size.
@ __web_model_obj s value s label i size s kind → Json {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `value` ( json_str_lit value ) )
    : b _2 ( json_obj_set o `label` ( json_str_lit label ) )
    : b _3 ( json_obj_set o `size` ( json_int size ) )
    : b _4 ( json_obj_set o `kind` ( json_str_lit kind ) )
    ^ o
}

// GET /web/models — what the model menu offers: the *.gguf files in the
// configured models directory, the GGUF files in hub's shared cache
// (~/.nurl/models: what the page downloads lands there) and the
// `nurllama pull` store; the default model and the one resident, and the
// reasoning efforts the default one takes (__api_efforts).
@ __web_models HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : Json arr ( json_arr_new )
    : NlConfig nc ( locked_get [NlConfig] g_api_nlcfg )
    ? > ( string_len . nc models_dir ) 0 {
        ?? ( dir_list ( string_data . nc models_dir ) ) {
            T names → {
                : ~ i k 0
                ~ < k ( vec_len [String] names ) {
                    : String nm ( string_clone ( vec_at [String] names k ) )
                    ? & != 0 ( nurl_str_ends ( string_data nm ) `.gguf` ) ! ( nl_is_sidecar_file ( string_data nm ) ) {
                        : String full ( path_join ( string_data . nc models_dir ) ( string_data nm ) )
                        : i sz ?? ( file_size ( string_data full ) ) { T z → z F _ → 0 }
                        : b _p ( json_arr_push arr ( __web_model_obj ( string_data full ) ( string_data nm ) sz `file` ) )
                    } {}
                    = k + k 1
                }
            }
            F _ → {}
        }
    } {}
    // hub's cache: single GGUF files
    : String hroot ( hub_store_root )
    : String hmdir ( path_join ( string_data hroot ) `manifests` )
    ?? ( dir_list ( string_data hmdir ) ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String nm ( string_clone ( vec_at [String] names k ) )
                ?? ( hub_manifest_read hroot ( string_data nm ) ) {
                    T j → {
                        : String hn ( __api_str j `name` `` )
                        : String kind ( __api_str j `kind` `` )
                        : i sz ( __api_num_i j `size` 0 )
                        ? & & != 0 ( nurl_str_eq ( string_data kind ) `file` ) != 0 ( nurl_str_ends ( string_data hn ) `.gguf` ) ! ( nl_is_sidecar_file ( string_data hn ) ) {
                            ? ( opt_is_some [String] ( __api_hub_cached ( string_data hn ) ) ) {
                                : b _p ( json_arr_push arr ( __web_model_obj ( string_data hn ) ( string_data hn ) sz `hub` ) )
                            } {}
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
    // the `nurllama pull` store
    : ( Vec String ) sn ( __api_store_names )
    : ~ i k 0
    ~ < k ( vec_len [String] sn ) {
        : String nm ( string_clone ( vec_at [String] sn k ) )
        : i sz ?? ( nl_resolve ( __api_cfg_root ) ( string_data nm ) ) { T bp → ?? ( file_size ( string_data bp ) ) { T z → z F _ → 0 } F → 0 }
        : b _p ( json_arr_push arr ( __web_model_obj ( string_data nm ) ( string_data nm ) sz `pulled` ) )
        = k + k 1
    }
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `current` ( json_str_lit ( string_data ( __api_cfg_model ) ) ) )
    : ApiLoaded now ( __api_loaded )
    : b _2 ( json_obj_set o `resident` ( json_str_lit ( string_data . now name ) ) )
    : b _3 ( json_obj_set o `models` arr )
    : b _4 ( json_obj_set o `efforts` ( __api_efforts ( string_data ( __api_cfg_model ) ) ) )
    // (whether the loaded model sees images; not known of one not loaded)
    ? > ( string_len . now name ) 0 { : b _5 ( json_obj_set o `sees` ( json_bool . now sees ) ) } {}
    : HttpResponse resp ( response_new 200 )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// The reasoning efforts model `name`'s chat template takes while it
// thinks (the web chat's Effort menu, the default `high` among them):
// Qwen4's low/high/xhigh, GLM-5.3's and Mistral's low/high/max, Nemotron's medium/high; none for any other
// template, whose thinking is only on or off. The resident model's are
// its style's; another's are read from its metadata.
@ __api_efforts s name → Json {
    : Json arr ( json_arr_new )
    ? == 0 ( nurl_str_len name ) { ^ arr } {}
    : ~ i style CHAT_PLAIN
    ? ( nurl_str_eq ( string_data ( __api_cfg_name ) ) name ) { = style g_api_style } {
        : ~ ? String rp ( nl_resolve ( __api_cfg_root ) name )
        ? ( opt_is_some [String] rp ) {} { = rp ( __api_hub_cached name ) }
        ?? rp {
            T path → { ?? ( model_meta ( string_data path ) ) { T gg → { = style ( chat_style_of gg ) } F _e → {} } }
            F → {}
        }
    }
    ? == style CHAT_MUSE {
        : b _0 ( json_arr_push arr ( json_str_lit `low` ) )
        : b _1 ( json_arr_push arr ( json_str_lit `medium` ) )
        : b _2 ( json_arr_push arr ( json_str_lit `high` ) )
        : b _3 ( json_arr_push arr ( json_str_lit `xhigh` ) )
    } {}
    ? == style CHAT_NEMO {
        : b _0 ( json_arr_push arr ( json_str_lit `medium` ) )
        : b _1 ( json_arr_push arr ( json_str_lit `high` ) )
    } {}
    ? | | == style CHAT_QWEN4 == style CHAT_GLM53 == style CHAT_MISTRAL {
        : b _1 ( json_arr_push arr ( json_str_lit `low` ) )
        : b _2 ( json_arr_push arr ( json_str_lit `high` ) )
        : b _3 ( json_arr_push arr ( json_str_lit ? == style CHAT_QWEN4 `xhigh` `max` ) )
    } {}
    ^ arr
}

// POST /web/model { model } — make `model` the default and load it now (the
// one resident before is unloaded first: one model fits the device). A
// wizard-started server saves it as the config's model.
@ __web_set_model HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String model ?? ( __api_body_json req ) { T j → ( __api_str j `model` `` ) F _ → ( string_new ) }
    ? == 0 ( string_len model ) { ^ ( response_text 400 `{"error":"no model given"}\n` ) } {}
    : String sm ( string_from `switching the default model to ` )
    ( string_push_str sm ( string_data ( __api_disp ( string_data model ) ) ) )
    ( weblog ( string_data sm ) )
    : ~ String lerr ( string_new )
    : ApiGenEnd ge ( __api_gen_locked \ → v { = lerr ( __api_ensure ( string_data model ) ) } )
    ?? . ge why {
        T why → { = lerr ( string_clone why ) }
        F → {}
    }
    : Json o ( json_obj_new )
    ? > ( string_len lerr ) 0 {
        : b _e ( json_obj_set o `error` ( json_str_lit ( string_data lerr ) ) )
        : HttpResponse er ( response_new 500 )
        : String et ( json_stringify o )
        ^ ( __web_json er ( string_data et ) )
    } {}
    ( __api_set_model ( string_data model ) )
    ? g_api_persist {
        : ~ NlConfig nc ( locked_take [NlConfig] g_api_nlcfg )
        = . nc model ( string_clone model )
        : b saved ( cfg_save ( __api_cfg_root ) nc )
        ( locked_restore [NlConfig] g_api_nlcfg nc )
        ? saved { ( weblog `saved as the config's default model` ) } { ( weblog `could not save the config` ) }
    } {}
    : b _1 ( json_obj_set o `ok` ( json_bool T ) )
    : b _2 ( json_obj_set o `model` ( json_str_lit ( string_data model ) ) )
    : HttpResponse resp ( response_new 200 )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/hf/files?repo=org/repo — the GGUF files of a Hugging Face
// repository, with their sizes, for the download dialog.
@ __web_hf_files HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String repo ( __web_query req `repo` )
    : Json arr ( json_arr_new )
    : Json o ( json_obj_new )
    ? == 0 ( string_len repo ) {
        ^ ( response_text 400 `{"error":"give a repository: org/repo"}\n` )
    } {}
    : HubRef r ( hub_ref_parse ( string_data repo ) )
    ?? ( hub_hf_tree r ) {
        T files → {
            : ~ i k 0
            ~ < k ( vec_len [HubFile] files ) {
                : HubFile f ( vec_at [HubFile] files k )
                ? != 0 ( nurl_str_ends ( string_data . f path ) `.gguf` ) {
                    : Json fo ( json_obj_new )
                    : b _1 ( json_obj_set fo `path` ( json_str_lit ( string_data . f path ) ) )
                    : b _2 ( json_obj_set fo `size` ( json_int . f size ) )
                    : b _3 ( json_arr_push arr fo )
                } {}
                = k + k 1
            }
            : b _4 ( json_obj_set o `repo` ( json_str_lit ( string_data . r repo ) ) )
            : b _5 ( json_obj_set o `files` arr )
        }
        F e → {
            : b _6 ( json_obj_set o `error` ( json_str_lit ( string_data e ) ) )
        }
    }
    : HttpResponse resp ( response_new 200 )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// One download at a time, in the background, through hub.
: PullJob {
    b active
    b ok
    String ref
    String path  // the finished file
    String error
}

@ __pull_job0 → ( Locked PullJob ) {
    ^ ( locked_new [PullJob] @ PullJob { F F ( string_new ) ( string_new ) ( string_new ) } )
}

: ( Locked PullJob ) g_pull_job ( __pull_job0 )

// (the reference it was started with: the job is reserved for it, so
// only this worker clears `active`)
@ __web_pull_worker String ref → v {
    : String sm ( string_from `download started: ` )
    ( string_push_str sm ( string_data ref ) )
    ( weblog ( string_data sm ) )
    : i t0 ( monotonic_ns )
    : !String String got ( hub_get ( string_data ref ) )
    // (a split model's other files: its tensors, part of the download)
    : !String String got2 ?? got {
        T fp0 → ?? ( nl_fetch_parts ( string_data ref ) \ s r → v {
            : String m ( string_from `downloading its other file: ` )
            ( string_push_str m r )
            ( weblog ( string_data m ) )
        } ) { T _ → @ !String String { T fp0 } F e → @ !String String { F e } }
        F e → @ !String String { F e }
    }
    ?? got2 {
        T fpath → {
            // name it as the model menu does: by its hub ref
            : HubRef hr ( hub_ref_parse ( string_data ref ) )
            : ~ String path ( string_clone fpath )
            ? & ! . hr is_url > ( string_len . hr subpath ) 0 {
                = path ( string_clone . hr repo )
                ( string_push_char path 64 )
                ( string_push_str path ( string_data . hr rev ) )
                ( string_push_char path 47 )
                ( string_push_str path ( string_data . hr subpath ) )
            } {}
            : String dm ( string_from `downloaded ` )
            ( string_push_str dm ( string_data ref ) )
            ( string_push_str dm ` in ` )
            ( __api_push_secs dm ( elapsed_ms_since t0 ) )
            ( string_push_str dm ` s` )
            ( weblog ( string_data dm ) )
            // a model's own MTP file comes along (its drafts); the
            // model is usable without it
            : String mref ( nl_mtp_ref ( string_data ref ) fpath )
            ? > ( string_len mref ) 0 {
                : String mm ( string_from `downloading its MTP file: ` )
                ( string_push_str mm ( string_data mref ) )
                ( weblog ( string_data mm ) )
                ?? ( hub_get ( string_data mref ) ) {
                    T _p → { ( weblog `MTP file downloaded` ) }
                    F e → {
                        : String me ( string_from `the MTP file did not download (the model runs without its drafts): ` )
                        ( string_push_str me ( string_data e ) )
                        ( weblog ( string_data me ) )
                    }
                }
            } {}
            // … and the repository's vision projector (the images it sees)
            : String vref ( nl_mmproj_ref ( string_data ref ) fpath )
            ? > ( string_len vref ) 0 {
                : String vm ( string_from `downloading its vision projector: ` )
                ( string_push_str vm ( string_data vref ) )
                ( weblog ( string_data vm ) )
                ?? ( hub_get ( string_data vref ) ) {
                    T _p → { ( weblog `vision projector downloaded` ) }
                    F e → {
                        : String ve ( string_from `the vision projector did not download (the model runs, but sees no images): ` )
                        ( string_push_str ve ( string_data e ) )
                        ( weblog ( string_data ve ) )
                    }
                }
            } {}
            ( locked_set [PullJob] g_pull_job @ PullJob { F T ref path ( string_new ) } )
        }
        F e → {
            : String em ( string_from `download failed: ` )
            ( string_push_str em ( string_data e ) )
            ( weblog ( string_data em ) )
            ( locked_set [PullJob] g_pull_job @ PullJob { F F ref ( string_new ) e } )
        }
    }
}

// POST /web/pull { ref } — start downloading `ref` (org/repo/file.gguf, a
// Hugging Face URL…) into hub's cache. 409 while another download runs.
@ __web_pull HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String ref ?? ( __api_body_json req ) { T j → ( string_trim ( __api_str j `ref` `` ) ) F _ → ( string_new ) }
    ? == 0 ( string_len ref ) { ^ ( response_text 400 `{"error":"no model reference given"}\n` ) } {}
    // check and reserve in one locked section: two requests cannot both
    // find the job idle
    : ~ PullJob cur ( locked_take [PullJob] g_pull_job )
    : b busy . cur active
    ? busy {} { = cur @ PullJob { T F ( string_clone ref ) ( string_new ) ( string_new ) } }
    ( locked_restore [PullJob] g_pull_job cur )
    ? busy { ^ ( response_text 409 `{"error":"a download is already running"}\n` ) } {}
    : String wref ( string_clone ref )
    : ( @ v ) body \ → v { ( __web_pull_worker wref ) }
    ?? ( thread_spawn_owned body ) {
        T t → { ( thread_detach t ) }
        F _ → {
            ( locked_set [PullJob] g_pull_job @ PullJob { F F ( string_clone ref ) ( string_new ) ( string_from `could not start a download thread` ) } )
            ^ ( response_text 500 `{"error":"could not start a download thread"}\n` )
        }
    }
    ^ ( response_text 202 `{"ok":true}\n` )
}

// GET /web/pull — the download's state and hub's byte counts.
@ __web_pull_status HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : PullJob jb ( locked_get [PullJob] g_pull_job )
    : HubProgress hp ( hub_progress )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `active` ( json_bool . jb active ) )
    : b _2 ( json_obj_set o `ok` ( json_bool . jb ok ) )
    : b _3 ( json_obj_set o `ref` ( json_str_lit ( string_data . jb ref ) ) )
    : b _4 ( json_obj_set o `path` ( json_str_lit ( string_data . jb path ) ) )
    : b _5 ( json_obj_set o `error` ( json_str_lit ( string_data . jb error ) ) )
    : b _6 ( json_obj_set o `done` ( json_int . hp done ) )
    : b _7 ( json_obj_set o `total` ( json_int . hp total ) )
    : HttpResponse resp ( response_new 200 )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// A query parameter's value ("" when absent), %XX and + decoded.
@ __web_query HttpRequest req s key → String {
    : String q ( string_clone . req query )
    : String want ( string_from key )
    ( string_push_char want 61 )
    : ~ String out ( string_new )
    : ( Vec String ) parts ( string_split q `&` )
    : ~ i k 0
    ~ < k ( vec_len [String] parts ) {
        : String p ( string_clone ( vec_at [String] parts k ) )
        ? != 0 ( nurl_str_starts ( string_data p ) ( string_data want ) ) {
            : String raw ( string_substr p ( string_len want ) - ( string_len p ) ( string_len want ) )
            = out ( __web_unescape raw )
            = k ( vec_len [String] parts )
        } { = k + k 1 }
    }
    ^ out
}

@ __web_hexval i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ? & >= c 65 <= c 70 { ^ - c 55 } {}
    ^ -1
}

@ __web_unescape String raw → String {
    : String out ( string_new )
    : i n ( string_len raw )
    : ~ i k 0
    ~ < k n {
        : i ch ( string_get raw k )
        ? == ch 43 { ( string_push_char out 32 ) = k + k 1 } {
            ? & == ch 37 < + k 2 n {
                : i hi ( __web_hexval ( string_get raw + k 1 ) )
                : i lo ( __web_hexval ( string_get raw + k 2 ) )
                ? & >= hi 0 >= lo 0 {
                    ( string_push_char out + * hi 16 lo )
                    = k + k 3
                } { ( string_push_char out ch ) = k + k 1 }
            } { ( string_push_char out ch ) = k + k 1 }
        }
    }
    ^ out
}

// GET /web/log?since=N — the live log's lines after N.
@ __web_log HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String sv ( __web_query req `since` )
    : i since ?? ( string_to_int sv ) { T n → n F _ → 0 }
    : HttpResponse resp ( response_new 200 )
    : String txt ( weblog_json since )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /favicon.svg — the logo; no token needed (a browser fetches it
// without one).
@ __web_favicon → HttpResponse {
    : HttpResponse resp ( response_new 200 )
    ( response_set_header resp `Content-Type` `image/svg+xml` )
    ( response_set_header resp `Cache-Control` `public, max-age=86400` )
    ( response_set_body_str resp ( webui_favicon ) )
    ^ resp
}

// ── remote sessions (src/remote.nu) ─────────────────────────────────
//
// The agent's side (/remote/*) needs the server's bearer token, like the
// API, and the session's secret in X-Remote-Secret; the browser's side
// (/web/remote/*) is its nl_client's.

@ __rem_id Params ps → i {
    ^ ?? ( params_get ps `id` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
}

@ __rem_secret HttpRequest req → String {
    ^ ?? ( header_get . req headers `X-Remote-Secret` ) { T v → ( string_trim v ) F → ( string_new ) }
}

@ __rem_json s txt → HttpResponse {
    : HttpResponse resp ( response_new 200 )
    ^ ( __web_json resp txt )
}

// POST /remote/open {client, cwd, model} → {id, secret, code}: the link
// that adopts it is /?pair=CODE.
@ __remote_open HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : Json j ?? ( __api_body_json req ) { T v → v F _ → ( json_obj_new ) }
    : String client ( __api_str j `client` `` )
    : String txt ( rem_open ( string_data client ) ( string_data ( __api_str j `cwd` `` ) ) ( string_data ( __api_str j `model` `` ) ) )
    : String m ( string_from `remote session opened by ` )
    ( string_push_str m ( string_data client ) )
    ( weblog ( string_data m ) )
    ^ ( __rem_json ( string_data txt ) )
}

// POST /remote/:id/push {events, live, think, busy, ask} → {adopted}
@ __remote_push HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    ?? ( __api_body_json req ) {
        T j → {
            : i r ( rem_push ( __rem_id ps ) ( string_data ( __rem_secret req ) ) j )
            ? == r -1 { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
            ? == r -2 { ^ ( response_text 403 `{"error":"not this session's secret"}\n` ) } {}
            ^ ( __rem_json ? == r 1 `{"adopted":true}` `{"adopted":false}` )
        }
        F _ → { ^ ( response_text 400 `{"error":"invalid JSON body"}\n` ) }
    }
}

// GET /remote/:id/poll?wait=SECONDS&ack=SEQ → {adopted, inbox: [...]}:
// what the browser said that the agent has not acknowledged (SEQ: the last
// entry it took; without it, what it is handed is gone), waiting up to
// SECONDS (≤ 25) for something. 503 when too many agents wait already.
@ __remote_poll HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : i w0 ?? ( string_to_int ( __web_query req `wait` ) ) { T n → n F _ → 20 }
    : i w ? < w0 0 0 ? > w0 25 25 w0
    : i ack ?? ( string_to_int ( __web_query req `ack` ) ) { T n → ? < n 0 -1 n F _ → -1 }
    : String txt ( rem_poll ( __rem_id ps ) ( string_data ( __rem_secret req ) ) ack * w 1000 )
    ? == ( string_len txt ) 0 { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ? != 0 ( nurl_str_eq ( string_data txt ) `#` ) { ^ ( response_text 503 `{"error":"too many agents are waiting — try again"}\n` ) } {}
    ? != 0 ( nurl_str_eq ( string_data txt ) `!` ) { ^ ( response_text 403 `{"error":"not this session's secret"}\n` ) } {}
    ^ ( __rem_json ( string_data txt ) )
}

// POST /remote/:id/close — the agent is done with it.
@ __remote_close HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    ? ( rem_close ( __rem_id ps ) ( string_data ( __rem_secret req ) ) ) {} { ^ ( response_text 404 `{"error":"no such session"}\n` ) }
    ^ ( __rem_json `{"ok":true}` )
}

// POST /remote/:id/reopen → {id, code, adopted}: the agent (its secret)
// takes up the session again, closed or not — a resumed ncode. 404 when
// there is none (unknown or evicted), 403 for another secret.
@ __remote_reopen HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : String r ( rem_reopen ( __rem_id ps ) ( string_data ( __rem_secret req ) ) )
    ? == 0 ( string_len r ) { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ? != 0 ( nurl_str_eq ( string_data r ) `!` ) { ^ ( response_text 403 `{"error":"not this session's secret"}\n` ) } {}
    ^ ( __rem_json ( string_data r ) )
}

// POST /web/remote/pair {code} → {id}: this browser adopts the session.
@ __web_remote_pair HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : String code ?? ( __api_body_json req ) { T j → ( __api_str j `code` `` ) F _ → ( string_new ) }
    : i id ( rem_pair ( string_data code ) ( string_data guid ) )
    ? < id 0 { ^ ( response_text 404 `{"error":"no open session has that link (it was closed, or the server restarted)"}\n` ) } {}
    ( weblog `a browser adopted a remote session` )
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int id ) )
    : String txt ( json_stringify o )
    ^ ( __web_json resp ( string_data txt ) )
}

// GET /web/remote — this browser's remote sessions.
@ __web_remotes HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : String txt ( rem_list_json ( string_data guid ) )
    ^ ( __web_json resp ( string_data txt ) )
}

// The remote sessions' Stops, under one lock: the session (ncode's
// /remote) whose agent made the request being generated and the turn of
// it (its X-Ncode-Remote header, "ID:TURN"; -1: none), and for each
// session a browser stopped, the turn it stopped — that turn's requests
// are stopped, now or when they come, and no later turn's. A begin, an
// end and a Stop each read and write it whole, the model's abort flag
// with it.
: ApiRemCtl {
    i cur
    i turn
    ( Vec i ) sids
    ( Vec i ) sturns
}

@ __api_remctl0 → ( Locked ApiRemCtl ) { ^ ( locked_new [ApiRemCtl] @ ApiRemCtl { -1 -1 ( vec_new [i] ) ( vec_new [i] ) } ) }

: ( Locked ApiRemCtl ) g_api_remctl ( __api_remctl0 )

// The turn session `id` has stopped (-1: none).
@ __api_rem_stopped_turn ApiRemCtl x i id → i {
    : ~ i k 0
    ~ < k ( vec_len [i] . x sids ) {
        ? == ( vec_at [i] . x sids k ) id { ^ ( vec_at [i] . x sturns k ) } {}
        = k + k 1
    }
    ^ -1
}

@ __api_rem_begin i rid i rturn → v {
    ( locked_update [ApiRemCtl] g_api_remctl \ inout ApiRemCtl x → v {
        = . x cur rid
        = . x turn rturn
        ( llm_abort_set & & >= rid 0 >= rturn 0 == rturn ( __api_rem_stopped_turn x rid ) )
    } )
}

@ __api_rem_end → v {
    ( locked_update [ApiRemCtl] g_api_remctl \ inout ApiRemCtl x → v {
        // (a request stopped part way leaves no prefix to reuse — whatever
        // it got to: the history's, cached before the rest was read, too;
        // read under the lock a Stop sets it under)
        ? ( llm_aborted ) { ( __api_prefix_clear ) } {}
        = . x cur -1
        = . x turn -1
        ( llm_abort_set F )
    } )
}

// The turn a Stop of session `id` stops: the request being generated, if
// it is the session's; else the turn the agent last said.
@ __api_rem_target i id → i {
    : ApiRemCtl x ( locked_get [ApiRemCtl] g_api_remctl )
    ? == id . x cur { ^ . x turn } {}
    ^ ( rem_turn id )
}

// A browser stopped turn `turn` of remote session `id`: kept for the
// session (its other Stops too, and other sessions' left as they are), and
// its request stopped now if this server is generating it.
@ __api_rem_stop i id i turn → v {
    : ~ b now F
    ( locked_update [ApiRemCtl] g_api_remctl \ inout ApiRemCtl x → v {
        : ~ b had F
        : ~ i k 0
        ~ < k ( vec_len [i] . x sids ) {
            // (the later Stop kept: one for an earlier turn landing late
            // does not undo it — turns only grow)
            ? == ( vec_at [i] . x sids k ) id {
                ? > turn ( vec_at [i] . x sturns k ) { : b _s ( vec_set [i] . x sturns k turn ) } {}
                = had T
            } {}
            = k + k 1
        }
        ? had {} { ( vec_push [i] . x sids id ) ( vec_push [i] . x sturns turn ) }
        ? & & == id . x cur >= turn 0 == turn . x turn { ( llm_abort_set T ) = now T } {}
    } )
    ? now { ( weblog `a remote session's browser stopped the generation` ) } {}
}

// What the engine is doing now (model.nu: LmStage), as the web UI shows it
// beside an agent's own word: {phase, done, total, ms, what, layer,
// layers}; F when it is idle.
@ __api_engine_json → ?Json {
    : LmStage x ( llm_stage )
    ? == . x phase LM_IDLE { ^ @ ?Json { F } } {}
    : Json o ( json_obj_new )
    : s ph ? == . x phase LM_LOADING `loading` ? == . x phase LM_READING `reading` `writing`
    : b _1 ( json_obj_set o `phase` ( json_str_lit ph ) )
    : b _2 ( json_obj_set o `done` ( json_int . x done ) )
    : b _3 ( json_obj_set o `total` ( json_int . x total ) )
    : b _4 ( json_obj_set o `ms` ( json_int - / ( monotonic_ns ) 1000000 . x t0 ) )
    : b _5 ( json_obj_set o `what` ( json_str_lit ( string_data . x what ) ) )
    : b _6 ( json_obj_set o `layer` ( json_int . x layer ) )
    : b _7 ( json_obj_set o `layers` ( json_int . x layers ) )
    ^ @ ?Json { T o }
}

// GET /web/remote/:id?v=VERSION — one of them; its events only when they
// changed since VERSION; and what the engine is doing (`engine`, when it
// is busy).
@ __web_remote HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i ver ?? ( string_to_int ( __web_query req `v` ) ) { T n → n F _ → -1 }
    : ~ String txt ( rem_get_json ( __rem_id ps ) ( string_data guid ) ver )
    ? == 0 ( string_len txt ) { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ?? ( __api_engine_json ) {
        T e → {
            // (the session's object, the engine's beside its fields)
            : ~ i end - ( string_len txt ) 1
            ~ & > end 0 != ( string_get txt end ) 125 { = end - end 1 }
            ? > end 0 {
                : String t2 ( string_substr txt 0 end )
                ( string_push_str t2 `,"engine":` )
                ( string_push_str t2 ( string_data ( json_stringify e ) ) )
                ( string_push_str t2 `}` )
                = txt t2
            } {}
        }
        F → {}
    }
    ^ ( __web_json resp ( string_data txt ) )
}

// POST /web/remote/:id/say {text} — a message for the agent.
@ __web_remote_say HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : ~ String text ( string_new )
    // the files sent along: this browser's own uploads
    : Json files ( json_arr_new )
    : Json refs ( json_arr_new )
    ?? ( __api_body_json req ) {
        T j → {
            = text ( __api_str j `text` `` )
            : ( Vec i ) ids ( __web_att_ids j )
            ? > ( vec_len [i] ids ) 0 {
                : ~ i k 0
                ~ < k ( vec_len [i] ids ) {
                    : i aid ( vec_at [i] ids k )
                    ?? ( hist_att_get aid ) {
                        T ha → {
                            ? ( nurl_str_eq ( string_data . ha guid ) ( string_data guid ) ) {
                                : Json f ( json_obj_new )
                                : b _1 ( json_obj_set f `id` ( json_int aid ) )
                                : b _2 ( json_obj_set f `name` ( json_str_lit ( string_data . ha name ) ) )
                                : b _3 ( json_obj_set f `mime` ( json_str_lit ( string_data . ha mime ) ) )
                                : b _4 ( json_obj_set f `size` ( json_int . ha size ) )
                                ? ( __web_upload_is_image ha ) { : b _im ( json_obj_set f `image` ( json_bool T ) ) } {}
                                : b _5 ( json_arr_push files f )
                                : Json r ( json_obj_new )
                                : b _6 ( json_obj_set r `id` ( json_int aid ) )
                                : b _7 ( json_arr_push refs r )
                            } {}
                        }
                        F → {}
                    }
                    = k + k 1
                }
            } {}
        }
        F _ → {}
    }
    ? & == ( string_len ( string_trim text ) ) 0 == ( json_arr_len files ) 0 { ^ ( response_text 400 `{"error":"say something"}\n` ) } {}
    : Json mo ( json_obj_new )
    : b _m ( json_obj_set mo `attachments` refs )
    : String context ( __web_turn_text mo )
    : ~ ( Vec ( Vec u ) ) none ( vec_new [( Vec u )] )
    : String cimg ( __web_turn_text_img mo 2 none )
    ^ ( __web_rem_sent resp ( rem_say ( __rem_id ps ) ( string_data guid ) ( string_data text ) files ( string_data context ) ( string_data cimg ) ) )
}

// An upload that is a PNG or JPEG (its type, then its first bytes).
@ __web_upload_is_image HistAtt ha → b {
    ? ( __web_may_be_image ( string_data . ha mime ) ) {} { ^ F }
    : String fpath ( path_join ( string_data ( __web_uploads_dir ) ) ( string_data . ha file ) )
    ?? ( read_file_bytes ( string_data fpath ) ) { T bs → { ^ ( __web_is_image bs ) } F _ → { ^ F } }
}

// GET /remote/:id/files/:fid — a file the browser sent the agent, to the
// agent (its secret): the bytes, as uploaded. 404 for any other.
@ __remote_file HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : i fid ?? ( params_get ps `fid` ) { T v → ?? ( string_to_int v ) { T n → n F _ → -1 } F → -1 }
    : String owner ( rem_file_owner ( __rem_id ps ) ( string_data ( __rem_secret req ) ) fid )
    ? == 0 ( string_len owner ) { ^ ( response_text 404 `{"error":"not found"}\n` ) } {}
    ?? ( hist_att_get fid ) {
        T ha → {
            ? ( nurl_str_eq ( string_data . ha guid ) ( string_data owner ) ) {} { ^ ( response_text 404 `{"error":"not found"}\n` ) }
            : String fpath ( path_join ( string_data ( __web_uploads_dir ) ) ( string_data . ha file ) )
            ?? ( read_file_bytes ( string_data fpath ) ) {
                T bs → {
                    : HttpResponse resp ( response_new 200 )
                    ( response_set_header resp `Content-Type` `application/octet-stream` )
                    ( response_set_header resp `X-Content-Type-Options` `nosniff` )
                    ( response_set_body_bytes resp bs )
                    ^ resp
                }
                F _ → { ^ ( response_text 404 `{"error":"the file is gone"}\n` ) }
            }
        }
        F → {}
    }
    ^ ( response_text 404 `{"error":"not found"}\n` )
}

// The answer to a browser's message or answer for the agent (REM_*).
@ __web_rem_sent HttpResponse resp i r → HttpResponse {
    ? == r REM_NONE { ^ ( response_text 404 `{"error":"no such open session"}\n` ) } {}
    ? == r REM_FULL { ^ ( response_text 503 `{"error":"the agent has not taken its earlier messages yet — try again in a moment"}\n` ) } {}
    ? == r REM_STALE { ^ ( response_text 409 `{"error":"the agent no longer waits on that question"}\n` ) } {}
    ^ ( __web_json resp `{"ok":true}` )
}

// POST /web/remote/:id/answer {id, yes} — the answer to the agent's question.
@ __web_remote_answer HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : ~ i ask -1
    : ~ i yes -1
    ?? ( __api_body_json req ) {
        T j → {
            = ask ( __api_num_i j `id` -1 )
            ?? ( json_obj_get j `yes` ) { T v → { ? ( json_is_bool v ) { = yes ? ( json_bool_val v ) 1 0 } {} } F → {} }
        }
        F _ → {}
    }
    ? < yes 0 { ^ ( response_text 400 `{"error":"yes must be true or false"}\n` ) } {}
    ^ ( __web_rem_sent resp ( rem_answer ( __rem_id ps ) ( string_data guid ) ask == yes 1 ) )
}

// POST /web/remote/:id/stop — the browser stops the agent's turn: the
// agent is told (it ends the turn), and its request being generated here,
// if one is, stops at once.
@ __web_remote_stop HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i id ( __rem_id ps )
    // (the turn it stops, taken once: for the request and the agent alike)
    : i turn ( __api_rem_target id )
    : i r ( rem_stop id ( string_data guid ) turn )
    ? == r REM_SENT { ( __api_rem_stop id turn ) } {}
    ^ ( __web_rem_sent resp r )
}

// POST /web/remote/:id/mcp {op: "list" | "add" | "remove", name, server}
// — the MCP dialog of a remote session: the agent (ncode) does it, asking
// its user first when it should, and pushes its servers as `mcp`.
@ __web_remote_mcp HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    ?? ( __api_body_json req ) {
        T j → {
            : String op ( __api_str j `op` `` )
            : s ops ( string_data op )
            ? | | != 0 ( nurl_str_eq ops `list` ) != 0 ( nurl_str_eq ops `add` ) != 0 ( nurl_str_eq ops `remove` ) {} {
                ^ ( response_text 400 `{"error":"op must be list, add or remove"}\n` )
            }
            : String name ( string_trim ( __api_str j `name` `` ) )
            : Json server ?? ( json_obj_get j `server` ) { T v → ( json_clone v ) F → ( json_null ) }
            ? & != 0 ( nurl_str_eq ops `add` ) ! ( json_is_obj server ) { ^ ( response_text 400 `{"error":"add needs a server"}\n` ) } {}
            ^ ( __web_rem_sent resp ( rem_mcp ( __rem_id ps ) ( string_data guid ) ops ( string_data name ) server ) )
        }
        F _ → { ^ ( response_text 400 `{"error":"invalid JSON body"}\n` ) }
    }
}

// POST /web/remote/:id/close — the browser disconnects the agent: the
// session closes (ncode stops mirroring it) and its transcript stays.
@ __web_remote_close HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i r ( rem_end ( __rem_id ps ) ( string_data guid ) F )
    ? == r REM_NONE { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ( weblog `a browser disconnected a remote session` )
    ^ ( __web_json resp `{"ok":true}` )
}

// DELETE /web/remote/:id — the browser disconnects the agent and deletes
// the session, its transcript with it.
@ __web_remote_delete HttpRequest req Params ps → HttpResponse {
    ? ( __api_authed req ) {} { ^ ( __web_unauth ) }
    : HttpResponse resp ( response_new 200 )
    : String guid ( __web_guid req resp )
    : i r ( rem_end ( __rem_id ps ) ( string_data guid ) T )
    ? == r REM_NONE { ^ ( response_text 404 `{"error":"no such session"}\n` ) } {}
    ? == r REM_FAIL {
        ( weblog `a remote session could not be deleted: the history refused` )
        ^ ( response_text 500 `{"error":"the session could not be deleted (it is closed) — try again"}\n` )
    } {}
    ( weblog `a browser deleted a remote session` )
    ^ ( __web_json resp `{"ok":true}` )
}

// Whether an Accept-Encoding takes gzip: listed (or `*`), and not with
// q=0 (RFC 9110 §12.5.3).
@ __web_accepts_gzip s a → b {
    : String all ( string_from a )
    : i n ( string_len all )
    : ~ b got F
    : ~ i from 0
    ~ <= from n {
        : ~ i to from
        ~ & < to n != ( string_get all to ) 44 { = to + to 1 }
        // one coding: its name, then its parameters
        : String item ( string_trim ( string_substr all from - to from ) )
        : i semi ( nurl_str_find ( string_data item ) `;` )
        : String name0 ( string_trim ( string_substr item 0 ? < semi 0 ( string_len item ) semi ) )
        : String name ( string_new )
        : ~ i c 0
        ~ < c ( string_len name0 ) {
            : i ch ( string_get name0 c )
            ( string_push_char name ? & >= ch 65 <= ch 90 + ch 32 ch )
            = c + c 1
        }
        : b isgz != 0 ( nurl_str_eq ( string_data name ) `gzip` )
        : ~ b zero F
        ? >= semi 0 {
            : String ps ( string_new )
            : ~ i j + semi 1
            ~ < j ( string_len item ) {
                : i ch ( string_get item j )
                ? != ch 32 { ( string_push_char ps ? & >= ch 65 <= ch 90 + ch 32 ch ) } {}
                = j + j 1
            }
            // q=0, q=0., q=0.0, q=0.000
            ? ( string_starts_with ps `q=0` ) {
                = zero T
                : ~ i z 3
                ? & < z ( string_len ps ) == ( string_get ps z ) 46 { = z + z 1 } {}
                ~ < z ( string_len ps ) {
                    ? != ( string_get ps z ) 48 { = zero F } {}
                    = z + z 1
                }
            } {}
        } {}
        ? | isgz != 0 ( nurl_str_eq ( string_data name ) `*` ) {
            // (gzip by name decides; * only when gzip is not named)
            ? isgz { ^ ! zero } {}
            = got ! zero
        } {}
        = from + to 1
    }
    ^ got
}

// Where the page finds mermaid.js: versioned, so a browser may keep it.
@ __web_mermaid_path → String {
    : String p ( string_from `/assets/mermaid-` )
    ( string_push_str p ( mermaid_version ) )
    ( string_push_str p `.min.js` )
    ^ p
}

// GET /assets/:name — mermaid.js for the page, fetched by the server the
// first time (src/assets.nu). Open like the page itself: a <script src>
// carries no bearer token, and the library is public.
@ __web_asset HttpRequest req Params ps → HttpResponse {
    : String want ( __web_mermaid_path )
    : ~ b ok F
    ?? ( params_get ps `name` ) {
        T v → {
            : String full ( string_from `/assets/` )
            ( string_push_str full ( string_data v ) )
            = ok != 0 ( nurl_str_eq ( string_data full ) ( string_data want ) )
        }
        F → {}
    }
    ? ok {} { ^ ( response_text 404 `no such asset\n` ) }
    : ~ b gz F
    ?? ( header_get . req headers `Accept-Encoding` ) {
        T a → { = gz ( __web_accepts_gzip ( string_data a ) ) }
        F → {}
    }
    ?? ( asset_mermaid ( __api_cfg_root ) gz ) {
        T b → {
            : HttpResponse resp ( response_new 200 )
            ( response_set_header resp `Content-Type` `text/javascript; charset=utf-8` )
            ( response_set_header resp `Cache-Control` `public, max-age=31536000, immutable` )
            ( response_set_header resp `Vary` `Accept-Encoding` )
            ( response_set_header resp `X-Content-Type-Options` `nosniff` )
            ? gz { ( response_set_header resp `Content-Encoding` `gzip` ) } {}
            ( response_set_body_bytes resp b )
            ^ resp
        }
        F m → {
            ( weblog ( string_data m ) )
            : HttpResponse resp ( response_text 503 ( string_data m ) )
            ( response_set_header resp `Cache-Control` `no-store` )
            ^ resp
        }
    }
}

// GET / — the web chat app for a browser (Accept: text/html), or the
// ollama-compatible status line for a programmatic client, so existing
// tooling that probes `/` is undisturbed.
@ __api_root HttpRequest req Params ps → HttpResponse {
    : ~ b wants_html F
    ?? ( header_get . req headers `Accept` ) {
        T a → {
            ? >= ( nurl_str_find ( string_data a ) `text/html` ) 0 { = wants_html T } {}
        }
        F → {}
    }
    ? wants_html {
        : HttpResponse resp ( response_new 200 )
        // `/?nl_client=ID` moves a browser's session here: the page then
        // takes the parameter off the address bar
        : String moved ( __web_query req `nl_client` )
        ? ( __web_guid_ok moved ) {
            : String sc ( string_from `nl_client=` )
            ( string_push_str sc ( string_data moved ) )
            ( string_push_str sc `; Path=/; Max-Age=34560000; SameSite=Lax; HttpOnly` )
            ( response_set_header resp `Set-Cookie` ( string_data sc ) )
            ( weblog `a browser took over a session by its link` )
        } {
            : String _g ( __web_guid req resp )
        }
        ( response_set_header resp `Content-Type` `text/html; charset=utf-8` )
        : String page ( string_replace ( string_from ( webui_html ) ) `@MERMAID_SRC@` ( string_data ( __web_mermaid_path ) ) )
        ( response_set_body_str resp ( string_data page ) )
        ^ resp
    } {}
    ^ ( response_text 200 `nurllama is running\n` )
}

// Serve on `host:port`. Single worker: the decode loop owns the device,
// so serialisation is structural rather than a lock. `model` (may be
// empty) is the default: the web UI chats with it, and an /api request
// that names no model of its own falls back to it.
@ api_serve String root s host i port s model i ctx → i {
    : NlConfig cfg @ NlConfig {
        ( string_from model ) ( string_from host ) port
        ( string_from `open` ) ( string_new ) ( string_new ) ctx ( string_from `f16` ) ( string_new ) ( string_new ) ( string_new ) F
    }
    : i rc ( api_serve_cfg root cfg )
    ^ rc
}

// Serve with a full wizard config: a default model for the web UI, an
// optional bearer token, and the conversation-history database.
@ api_serve_cfg String root NlConfig cfg → i {
    ( api_set_root root )
    ( locked_set [NlConfig] g_api_nlcfg @ NlConfig {
        ( string_clone . cfg model ) ( string_clone . cfg host ) . cfg port
        ( string_clone . cfg auth ) ( string_clone . cfg token ) ( string_clone . cfg models_dir ) . cfg ctx ( string_clone . cfg kv )
        ( string_clone . cfg gpus ) ( string_clone . cfg split ) ( string_clone . cfg mtp ) . cfg preload
    } )
    = g_api_auth ? ( nurl_str_eq ( string_data . cfg auth ) `token` ) 1 0
    = g_api_loopback ( __api_host_loopback ( string_data . cfg host ) )
    ( __api_set_token ( string_data . cfg token ) )
    ( __api_set_model ( string_data . cfg model ) )
    // The history before the port: a second server on this NURLLAMA_HOME
    // (the database's lock) fails here, before it serves anything.
    : String hdir ( hist_dir root )
    : String herr ( hist_open hdir )
    ? > ( string_len herr ) 0 {
        ( nurl_eprintln ( string_data herr ) )
        ^ 1
    } {}
    // the remote sessions the history keeps, back before anyone can ask
    : i _rr ( rem_restore )
    // the web chat's MCP servers (each starts when a chat first wants it)
    ( mcp_load root )

    : HttpApp a ( http_app_new )
    // several workers: the log, the model list and a download's progress
    // answer while a generation streams (g_api_gen keeps the model one
    // request's at a time)
    // remote agents long-poll (/remote/:id/poll), each holding a worker:
    // REM_POLLERS of them at most, the rest are the browsers' and the API's
    ( http_app_workers a 16 )
    // (an upload is one request: the body cap is the file cap)
    ( http_app_body_max a WEB_UPLOAD_MAX )
    ( http_app_get a `/` \ HttpRequest rq Params ps → HttpResponse { ^ ( __api_root rq ps ) } )
    ( http_app_get a `/api/tags` \ HttpRequest rq Params ps → HttpResponse { ^ ( __api_tags rq ps ) } )
    ( http_app_post a `/api/show` \ HttpRequest rq Params ps → HttpResponse { ^ ( __api_show rq ps ) } )
    ( http_app_get a `/v1/models` \ HttpRequest rq Params ps → HttpResponse { ^ ( __oai_models rq ps ) } )
    ( http_app_get a `/v1/models/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __oai_model rq ps ) } )
    ( http_app_get a `/web/session` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_session rq ps ) } )
    ( http_app_get a `/web/settings` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_settings rq ps ) } )
    ( http_app_post a `/web/settings` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_set_settings rq ps ) } )
    ( http_app_get a `/web/conversations` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_conversations rq ps ) } )
    ( http_app_get a `/web/conversations/:id/messages` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_messages rq ps ) } )
    ( http_app_delete a `/web/conversations/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_delete rq ps ) } )
    ( http_app_post a `/web/conversations/:id/branch` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_branch rq ps ) } )
    ( http_app_get a `/web/conversations/:id/tokens` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_tokens rq ps ) } )
    ( http_app_post a `/web/uploads` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_upload rq ps ) } )
    ( http_app_get a `/web/uploads/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_upload_get rq ps ) } )
    ( http_app_get a `/web/api-sessions` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_api_sessions rq ps ) } )
    ( http_app_get a `/web/api-sessions/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_api_session rq ps ) } )
    ( http_app_post a `/web/chat` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_chat rq ps ) } )
    ( http_app_post a `/remote/open` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_open rq ps ) } )
    ( http_app_post a `/remote/:id/push` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_push rq ps ) } )
    ( http_app_get a `/remote/:id/poll` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_poll rq ps ) } )
    ( http_app_post a `/remote/:id/close` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_close rq ps ) } )
    ( http_app_post a `/remote/:id/reopen` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_reopen rq ps ) } )
    ( http_app_get a `/remote/:id/files/:fid` \ HttpRequest rq Params ps → HttpResponse { ^ ( __remote_file rq ps ) } )
    ( http_app_post a `/web/remote/pair` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_pair rq ps ) } )
    ( http_app_get a `/web/remote` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remotes rq ps ) } )
    ( http_app_get a `/web/remote/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote rq ps ) } )
    ( http_app_post a `/web/remote/:id/stop` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_stop rq ps ) } )
    ( http_app_post a `/web/remote/:id/say` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_say rq ps ) } )
    ( http_app_post a `/web/remote/:id/answer` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_answer rq ps ) } )
    ( http_app_post a `/web/remote/:id/close` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_close rq ps ) } )
    ( http_app_post a `/web/remote/:id/mcp` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_mcp rq ps ) } )
    ( http_app_get a `/web/mcp` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_mcp rq ps ) } )
    ( http_app_post a `/web/mcp` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_mcp_add rq ps ) } )
    ( http_app_delete a `/web/mcp/:name` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_mcp_delete rq ps ) } )
    ( http_app_delete a `/web/remote/:id` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_remote_delete rq ps ) } )
    ( http_app_get a `/assets/:name` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_asset rq ps ) } )
    ( http_app_get a `/favicon.svg` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_favicon ) } )
    ( http_app_get a `/favicon.ico` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_favicon ) } )
    ( http_app_get a `/web/models` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_models rq ps ) } )
    ( http_app_post a `/web/model` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_set_model rq ps ) } )
    ( http_app_get a `/web/hf/files` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_hf_files rq ps ) } )
    ( http_app_post a `/web/pull` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_pull rq ps ) } )
    ( http_app_get a `/web/pull` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_pull_status rq ps ) } )
    ( http_app_get a `/web/log` \ HttpRequest rq Params ps → HttpResponse { ^ ( __web_log rq ps ) } )
    ( http_app_stream a \ TcpConn c HttpRequest rq → b { ^ ( __api_stream_hook c rq ) } )

    : String msg ( string_from `nurllama serving on http://` )
    ( string_push_str msg ( string_data . cfg host ) )
    ( string_push_char msg 58 )
    ( string_push_int msg . cfg port )
    ( weblog ( string_data msg ) )
    ? > ( string_len . cfg model ) 0 {
        ? . cfg preload { ( __api_warm_start ( string_clone . cfg model ) ) } { ( weblog `the model is loaded at the first request` ) }
    } {}
    : i rc ( http_app_listen a ( string_data . cfg host ) . cfg port )
    ( __api_unload )
    ( hist_close )
    ^ rc
}
