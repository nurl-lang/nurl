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
// JSON applies from its `</think>`.
//
// The state follows the tokens handed out, in order: src/spec.nu calls
// this once per token it hands out (a verified draft or the step's own
// token), so it holds under speculative decoding too.

$ `stdlib/core/vec.nu`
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
    f presence
    f frequency
    ( Vec i ) bias_id
    ( Vec f ) bias_v
    ( Vec i ) seen_id  // the tokens used so far, and how often
    ( Vec i ) seen_n
    b json
    JG g
    b gate  // waiting for </think> before JSON applies
    String tail  // the last bytes while gated
    ( Vec i ) eog
    i ntop  // logprobs: -1 none, else the alternatives each
    ( Vec LpTok ) lps
}

@ lproc_off → LProc {
    ^ @ LProc { F 0.0 0.0 ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) F ( jg_new F ) F ( string_new ) ( vec_new [i] ) -1 ( vec_new [LpTok] ) }
}

@ lproc_new f presence f frequency ( Vec i ) bias_id ( Vec f ) bias_v b json b obj_only b gate i ntop → LProc {
    : b on | | | | != presence 0.0 != frequency 0.0 > ( vec_len [i] bias_id ) 0 json >= ntop 0
    ^ @ LProc { on presence frequency bias_id bias_v ( vec_new [i] ) ( vec_new [i] ) json ( jg_new obj_only ) & json gate ( string_new ) ( vec_new [i] ) ntop ( vec_new [LpTok] ) }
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

// Whether token `id` may be drawn under the JSON mask.
@ __lp_json_ok LProc p Tok t i id → b {
    ? ( __lp_is_eog p id ) { ^ ( jg_complete . p g ) } {}
    ? ( jg_complete . p g ) { ^ F } {}
    : ( Vec u ) bs ( tok_piece t id )
    ? == 0 ( vec_len [u] bs ) { ^ F } {}
    ^ ( jg_accepts . p g bs )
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
    ? & . p json ! . p gate {
        ? == 0 ( vec_len [i] . p eog ) { = . p eog ( llm_eog_ids m ) } {}
        ? ( jg_complete . p g ) {
            // the value is whole: the turn ends now, on its likeliest end
            = pick ( vec_at [i] . p eog 0 )
            = k 1
            ~ < k ( vec_len [i] . p eog ) {
                : i e ( vec_at [i] . p eog k )
                ? > ( vec_at [f] lg e ) ( vec_at [f] lg pick ) { = pick e } {}
                = k + k 1
            }
        } {
            : ~ b got F
            : ~ i tries 0
            ~ & ! got < tries LP_TRIES {
                = pick ( sample_logits lg rng temp topk topp )
                ? ( __lp_json_ok p t pick ) { = got T } { : b _3 ( vec_set [f] lg pick -1.0e30 ) }
                = tries + tries 1
            }
            ? got {} {
                // the likeliest tokens are not JSON here: every token is
                // weighed once, the refused ones taken out
                : ~ b any F
                = k 0
                ~ < k n {
                    ? > ( vec_at [f] lg k ) -1.0e29 {
                        ? ( __lp_json_ok p t k ) { = any T } { : b _4 ( vec_set [f] lg k -1.0e30 ) }
                    } {}
                    = k + k 1
                }
                ? any { = pick ( sample_logits lg rng temp topk topp ) } {
                    // (nothing can continue: end the turn)
                    = pick ( vec_at [i] . p eog 0 )
                }
            }
        }
    } { = pick ( sample_logits lg rng temp topk topp ) }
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
        ? . p gate {
            // reasoning: JSON starts after its </think> (what follows it in
            // the same token is the JSON's first bytes)
            : ~ i q 0
            ~ < q ( vec_len [u] bs ) {
                : i c # i ( vec_at [u] bs q )
                ? . p gate {
                    ( string_push_char . p tail c )
                    ? ( string_ends_with . p tail `</think>` ) { = . p gate F } {}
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
