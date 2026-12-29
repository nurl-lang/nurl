// packages/nurllama/src/lproc.nu — what a request does to the logits
// before a token is drawn, and what it wants back about the draw.
//
//   ( lproc_off )                                         → LProc   nothing
//   ( lproc_new presence frequency bias_id bias_v json obj_only gate ntop ) → LProc
//   ( lproc_draw p m rng temp topk topp row ) → i   the next token
//
// OpenAI's knobs, in the order they apply:
//   logit_bias          added to the token's logit (−100 bans it)
//   presence_penalty    taken off every token the reply has used
//   frequency_penalty   taken off per use
//   response_format     JSON: a token whose bytes cannot continue valid JSON
//                       (src/jsongram.nu) is never drawn; the end of the
//                       turn only once the value is whole, and at once then
// and logprobs: each drawn token's log-probability under the logits as
// adjusted (OpenAI's own), and the `ntop` likeliest alternatives.
//
// The draw is the plain sampler's (sample_logits) on the adjusted row; a
// JSON mask draws again without a refused token — rejection, so the draw
// is from the distribution restricted to valid tokens, exactly — and after
// LP_TRIES refusals filters the whole vocabulary once. `gate`: the reply
// starts inside a reasoning block (the prompt left it in <think>), and
// JSON applies from the block's close tag, `gate` itself (`</think>`,
// gemma4's `<channel|>`; "" — not gated).
//
// The state follows the tokens handed out, in order: src/spec.nu calls
// this once per token it hands out (a verified draft or the step's own
// token), so it holds under speculative decoding too.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/rng.nu`
$ `deps/tokenizer/src/tokenizer.nu`
$ `model.nu`
$ `sample.nu`
$ `jsongram.nu`

: i LP_TRIES 24

// One drawn token's log-probability, and the likeliest alternatives'.
: LpTok {
    i id
    f lp
    ( Vec i ) top_id
    ( Vec f ) top_lp
}

: LProc {
    b on
    b hold  // the token drawn next may not end the turn
    f presence
    f frequency
    ( Vec i ) bias_id
    ( Vec f ) bias_v
    ( Vec i ) seen_id  // the tokens used so far, and how often
    ( Vec i ) seen_n
    b json
    JG g
    String gate  // the close tag waited for before JSON applies ("" = none)
    String tail  // the last bytes while gated
    ( Vec i ) eog
    i ntop  // logprobs: -1 none, else the alternatives each
    ( Vec LpTok ) lps
}

@ lproc_off → LProc {
    ^ @ LProc { F F 0.0 0.0 ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) F ( jg_new F ) ( string_new ) ( string_new ) ( vec_new [i] ) -1 ( vec_new [LpTok] ) }
}

@ lproc_new f presence f frequency ( Vec i ) bias_id ( Vec f ) bias_v b json b obj_only s gate i ntop → LProc {
    : b on | | | | != presence 0.0 != frequency 0.0 > ( vec_len [i] bias_id ) 0 json >= ntop 0
    ^ @ LProc { on F presence frequency bias_id bias_v ( vec_new [i] ) ( vec_new [i] ) json ( jg_new obj_only ) ( string_from ? json gate `` ) ( string_new ) ( vec_new [i] ) ntop ( vec_new [LpTok] ) }
}

@ __lp_is_eog LProc p i id → b {
    : ~ i k 0
    ~ < k ( vec_len [i] . p eog ) { ? == ( vec_at [i] . p eog k ) id { ^ T } {} = k + k 1 }
    ^ F
}

// log Σ exp(lg) (stable).
@ __lp_lse ( Vec f ) lg → f {
    : i n ( vec_len [f] lg )
    : ~ f mx -1.0e30
    : ~ i k 0
    ~ < k n { : f v ( vec_at [f] lg k ) ? > v mx { = mx v } {} = k + k 1 }
    : ~ f sum 0.0
    = k 0
    ~ < k n { : f v ( vec_at [f] lg k ) ? > v -1.0e29 { = sum + sum ( exp - v mx ) } {} = k + k 1 }
    ^ + mx ( float_log sum )
}

// The record of drawing `id`: its log-probability and the `ntop` best.
@ __lp_record LProc p ( Vec f ) lg i id → LpTok {
    : f lse ( __lp_lse lg )
    : ~ ( Vec i ) ti ( vec_new [i] )
    : ~ ( Vec f ) tv ( vec_new [f] )
    : i n ( vec_len [f] lg )
    : ~ i k 0
    ~ < k n {
        : f v ( vec_at [f] lg k )
        : i nc ( vec_len [i] ti )
        : ~ b take F
        ? & > v -1.0e29 > . p ntop 0 {
            ? < nc . p ntop { = take T } { ? > v ( vec_at [f] tv - nc 1 ) { = take T } {} }
        } {}
        ? take {
            : ~ i at nc
            ~ & > at 0 > v ( vec_at [f] tv - at 1 ) { = at - at 1 }
            ( vec_push [i] ti k )
            ( vec_push [f] tv v )
            : ~ i j - ( vec_len [i] ti ) 1
            ~ > j at {
                : b _1 ( vec_set [i] ti j ( vec_at [i] ti - j 1 ) )
                : b _2 ( vec_set [f] tv j ( vec_at [f] tv - j 1 ) )
                = j - j 1
            }
            : b _3 ( vec_set [i] ti at k )
            : b _4 ( vec_set [f] tv at v )
            ? > ( vec_len [i] ti ) . p ntop {
                : ?i _5 ( vec_pop [i] ti )
                : ?f _6 ( vec_pop [f] tv )
            } {}
        } {}
        = k + k 1
    }
    : ~ i q 0
    ~ < q ( vec_len [f] tv ) { : b _7 ( vec_set [f] tv q - ( vec_at [f] tv q ) lse ) = q + q 1 }
    ^ @ LpTok { id - ( vec_at [f] lg id ) lse ti tv }
}

// The record of the k-th token drawn (a copy).
@ lproc_lp_at LProc p i k → LpTok {
    : LpTok x ( vec_at [LpTok] . p lps k )
    ^ @ LpTok { . x id . x lp ( vec_clone [i] . x top_id ) ( vec_clone [f] . x top_lp ) }
}

// Every token's bytes, decoded once per vocabulary (a byte-level piece's
// decode is ~12 µs: 3 s for a 248k vocabulary, too slow to repeat for every
// token a mask has to weigh). Kept for the vocabulary last used — the key
// is its size and a few pieces — taken out and put back around a use.
: LpVocab {
    String key
    ( Vec ( Vec u ) ) bytes
}

@ __lp_vocab0 → ( Locked LpVocab ) { ^ ( locked_new [LpVocab] @ LpVocab { ( string_new ) ( vec_new [( Vec u )] ) } ) }

: ( Locked LpVocab ) g_lp_vocab ( __lp_vocab0 )

// The vocabulary's identity: the opened model's serial (llm_serial) — the
// decoded bytes depend on the whole tokenizer (pieces, token types, mode),
// and one opening is one tokenizer; another opening, even of the same
// file, decodes afresh.
@ __lp_vocab_key Llm m → String {
    : ~ String key ( string_from `model#` )
    ( string_push_int key ( llm_serial m ) )
    ^ key
}

@ __lp_vocab_take Tok t i n String key → LpVocab {
    : ~ LpVocab v ( locked_take [LpVocab] g_lp_vocab )
    ? ( nurl_str_eq ( string_data key ) ( string_data . v key ) ) { ^ v } {}
    : ~ ( Vec ( Vec u ) ) all ( vec_with_cap [( Vec u )] n )
    : ~ i k 0
    ~ < k n { ( vec_push [( Vec u )] all ( tok_piece t k ) ) = k + k 1 }
    ^ @ LpVocab { ( string_clone key ) all }
}

// Whether a token with bytes `bs` may be drawn under the JSON mask: while
// reasoning (gated) anything may, but the bytes after the close tag it
// completes must already be JSON.
@ __lp_ok_bytes LProc p i id ( Vec u ) bs → b {
    ? > ( string_len . p gate ) 0 {
        // (no end while reasoning: the reply owes a JSON answer)
        ? ( __lp_is_eog p id ) { ^ F } {}
        : ~ String tail ( string_clone . p tail )
        : ~ ( Vec u ) rest ( vec_new [u] )
        : ~ b closed F
        : ~ i q 0
        ~ < q ( vec_len [u] bs ) {
            : u c ( vec_at [u] bs q )
            ? closed { ( vec_push [u] rest c ) } {
                ( string_push_char tail # i c )
                ? ( string_ends_with tail ( string_data . p gate ) ) { = closed T } {}
            }
            = q + q 1
        }
        ? closed {} { ^ T }
        ^ ( jg_accepts . p g rest )
    } {}
    ? ( __lp_is_eog p id ) { ^ ( jg_complete . p g ) } {}
    ? ( jg_complete . p g ) { ^ F } {}
    ? == 0 ( vec_len [u] bs ) { ^ F } {}
    ^ ( jg_accepts . p g bs )
}

// Mask every token at or above `cut` that may not be drawn; T when one may.
@ __lp_mask_from inout LProc p Llm m Tok t inout ( Vec f ) lg f cut → b {
    : i n ( vec_len [f] lg )
    : ~ LpVocab vv ( __lp_vocab_take t n ( __lp_vocab_key m ) )
    : ~ b any F
    : ~ i k 0
    ~ < k n {
        ? >= ( vec_at [f] lg k ) cut {
            ? ( __lp_ok_bytes p k ( vec_at [( Vec u )] . vv bytes k ) ) { = any T } { : b _0 ( vec_set [f] lg k -1.0e30 ) }
        } {}
        = k + k 1
    }
    ( locked_restore [LpVocab] g_lp_vocab vv )
    ^ any
}

// The same for one token, its bytes decoded on the spot.
@ __lp_ok LProc p Tok t i id → b { ^ ( __lp_ok_bytes p id ( tok_piece t id ) ) }

// The tokens `ends` taken out of a row of logits, at any temperature.
@ lproc_no_end inout ( Vec f ) lg ( Vec i ) ends → v {
    : ~ i k 0
    ~ < k ( vec_len [i] ends ) {
        : i e ( vec_at [i] ends k )
        ? & >= e 0 < e ( vec_len [f] lg ) { : b _s ( vec_set [f] lg e / -1.0 0.0 ) } {}
        = k + k 1
    }
}

// The token after `row`'s logits, the request's adjustments applied; the
// state moves on with it.
@ lproc_draw inout LProc p Llm m Rng rng f temp i topk f topp i row → i {
    : ~ ( Vec f ) lg ( llm_logits_row m row )
    : i n ( vec_len [f] lg )
    : ~ i k 0
    ~ < k ( vec_len [i] . p bias_id ) {
        : i id ( vec_at [i] . p bias_id k )
        ? & >= id 0 < id n { : b _1 ( vec_set [f] lg id + ( vec_at [f] lg id ) ( vec_at [f] . p bias_v k ) ) } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [i] . p seen_id ) {
        : i id ( vec_at [i] . p seen_id k )
        : f pen + . p presence * . p frequency # f ( vec_at [i] . p seen_n k )
        : b _2 ( vec_set [f] lg id - ( vec_at [f] lg id ) pen )
        = k + k 1
    }
    : Tok t ( llm_tok m )
    : ~ i pick 0
    ? | . p json . p hold {
        ? == 0 ( vec_len [i] . p eog ) { = . p eog ( llm_eog_ids m ) } {}
    } {}
    // (a model with no end-of-generation id gets no JSON mask: the server
    // refuses response_format for it; nothing here may index an empty list)
    : b masked & . p json > ( vec_len [i] . p eog ) 0
    // (a JSON value that is whole has nothing to go on with: it may end)
    ? & . p hold ! & masked ( jg_complete . p g ) { ( lproc_no_end lg . p eog ) } {}
    ? & & masked == 0 ( string_len . p gate ) ( jg_complete . p g ) {
        // the value is whole: the turn ends now, on its likeliest end
        = pick ( vec_at [i] . p eog 0 )
        = k 1
        ~ < k ( vec_len [i] . p eog ) {
            : i e ( vec_at [i] . p eog k )
            ? > ( vec_at [f] lg e ) ( vec_at [f] lg pick ) { = pick e } {}
            = k + k 1
        }
    } {
        ? masked {
            // The mask comes before the filters (top-k keeps the k best
            // VALID tokens, top-p walks valid mass) and before logprobs are
            // normalised: every token within reach of the draw — 30 nats of
            // the best at its temperature, the rest weighs under 1e-13 — is
            // checked first. A plain draw needs no such pass: rejection
            // from the unfiltered distribution is already exact.
            ? >= . p ntop 0 {
                // logprobs: the whole row, reasoning included — they are
                // normalised over exactly the tokens that may be drawn
                : b _l ( __lp_mask_from p m t lg -1.0e29 )
            } {
                : b exact | & > topk 0 < topk n & > topp 0.0 < topp 1.0
                ? & exact == 0 ( string_len . p gate ) {
                    : f mx ( vec_at [f] lg ( sample_argmax lg ) )
                    : f cut - mx * 30.0 ? > temp 0.0 temp 1.0
                    : b _w ( __lp_mask_from p m t lg cut )
                } {}
            }
            : ~ b got F
            : ~ i tries 0
            ~ & ! got < tries LP_TRIES {
                = pick ( sample_logits lg rng temp topk topp )
                ? ( __lp_ok p t pick ) { = got T } { : b _3 ( vec_set [f] lg pick -1.0e30 ) }
                = tries + tries 1
            }
            ? got {} {
                // the likeliest tokens are not JSON here: every token is
                // weighed once, the refused ones taken out
                : b any ( __lp_mask_from p m t lg -1.0e29 )
                ? any { = pick ( sample_logits lg rng temp topk topp ) } {
                    // (nothing can continue: end the turn)
                    = pick ( vec_at [i] . p eog 0 )
                }
            }
        } { = pick ( sample_logits lg rng temp topk topp ) }
    }
    ? >= . p ntop 0 { ( vec_push [LpTok] . p lps ( __lp_record p lg pick ) ) } {}
    // the state moves on
    ? | != . p presence 0.0 != . p frequency 0.0 {
        : ~ b found F
        = k 0
        ~ & ! found < k ( vec_len [i] . p seen_id ) {
            ? == ( vec_at [i] . p seen_id k ) pick {
                : b _5 ( vec_set [i] . p seen_n k + ( vec_at [i] . p seen_n k ) 1 )
                = found T
            } {}
            = k + k 1
        }
        ? found {} { ( vec_push [i] . p seen_id pick ) ( vec_push [i] . p seen_n 1 ) }
    } {}
    ? . p json {
        : ( Vec u ) bs ( tok_piece t pick )
        ? > ( string_len . p gate ) 0 {
            // reasoning: JSON starts after its close tag (what follows it in
            // the same token is the JSON's first bytes)
            : ~ i q 0
            ~ < q ( vec_len [u] bs ) {
                : i c # i ( vec_at [u] bs q )
                ? > ( string_len . p gate ) 0 {
                    ( string_push_char . p tail c )
                    ? ( string_ends_with . p tail ( string_data . p gate ) ) { = . p gate ( string_new ) } {}
                    ? > ( string_len . p tail ) 64 { = . p tail ( string_substr . p tail - ( string_len . p tail ) 16 16 ) } {}
                } { : b _6 ( jg_feed . p g c ) }
                = q + q 1
            }
        } {
            ? ( __lp_is_eog p pick ) {} {
                : ~ i q 0
                ~ < q ( vec_len [u] bs ) { : b _7 ( jg_feed . p g # i ( vec_at [u] bs q ) ) = q + q 1 }
            }
        }
    } {}
    ^ pick
}
