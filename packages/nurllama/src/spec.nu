// packages/nurllama/src/spec.nu — the token stream of a generation, drawn
// speculatively when the model has a multi-token-prediction block.
//
//   : ~ Dec d ( dec_new m pos rng temp topk topp k )   after the prefill
//   ( dec_next d ) → i                                  the next token
//
// A step evaluates the last token handed out together with K drafts of the
// MTP block (qwen35's nextn layer: the main model's last hidden state and
// the token after it → the token after that), all in one batch, and keeps
// the drafts the main model agrees with plus the main model's own next
// token: 1 … K + 1 tokens for one batch of K + 1 positions. Greedy keeps a
// draft when it is the main model's argmax; sampling draws each position
// from the main model's distribution and keeps the draft when the draw IS
// it — the draft being a point mass, that is exactly the rejection rule of
// speculative sampling, so the tokens come from the main model's
// distribution as without drafts. A rejected draft's DeltaNet states are
// taken back from the step's per-position slots (llm_spec_rollback); the
// KV rows past it are overwritten later.
//
// A looped model drafts for itself: its layers at one loop, a chain with states
// of its own (llm_self_draft), guess what more loops will say. The chain has
// to read the prompt first, which takes as long as some tokens do; so it does
// that only once the reply has gone on for DEC_SELF_SHARE of the positions to
// read (and DEC_SELF_MIN): a short reply never waits for it, and a long one
// has it back soon.
//
// A DFlash model (dflash.nu) drafts a whole block at once in place of the MTP
// block's one token after another; the rest is the same.
//
// Without any of them (or K = 0) a step is one token, as ever. The prefill
// must have run with llm_mtp_fill on for the block's KV cache to hold the
// prompt.

$ `stdlib/core/vec.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/ext/env.nu`
$ `model.nu`
$ `sample.nu`
$ `lproc.nu`

: i DEC_SELF_SHARE 32
: i DEC_SELF_MIN 24

: Dec {
    Llm m
    Rng rng
    f temp
    i topk
    f topp
    i k  // drafts a step (0: one token a step)
    b df  // … and they are a DFlash model's, all at once (dflash.nu)
    i pos  // the position of `nxt`, the next to evaluate
    i nxt  // the last token handed out, not yet evaluated (-1: none yet)
    i d1  // the MTP block's first draft for the next step
    f p1  // its probability under the MTP block
    f pmin  // drafting stops after a draft less likely than this
    ( Vec i ) q  // the tokens of the last step not yet handed out
    i qi
    i steps
    i accepted
    i cut  // llm_draft_cut: the token ids a cut draft head covers
    i since_hi  // tokens handed out since the last one past `cut`
    i least  // the tokens a reply has at least: none of the first ends it
    i drawn  // tokens drawn so far
    // the request's logits adjustments (src/lproc.nu): when on, every token
    // is drawn on the host from its adjusted row — greedy too
    LProc p
    b asked  // how many a step drafts was asked for (NURLLAMA_DRAFT, --draft)
    b own  // drafts are the model's own at one loop …
    b up  // … and its chain has read the prompt
    f cost  // one such draft, in steps
    f tried  // of late: the drafts looked at …
    f took  // … and those that were right
}

// The MTP block's head runs cut (the first `cut` ids) while the text has
// gone LM_CUT_QUIET tokens without one past it: in English or code the
// cut head reads 40 % less and drafts the same tokens; in text that uses
// the rest of the vocabulary (Finnish, say) the full head comes back at
// the first such token.
: i LM_CUT_QUIET 64

@ __dec_cut Dec d → b { ^ >= . d since_hi LM_CUT_QUIET }

@ __dec_saw inout Dec d i t → v { = . d since_hi ? >= t . d cut 0 + . d since_hi 1 }

// The drafts a step for model m (NURLLAMA_DRAFT overrides; 0 is off). A
// dense block drafts 3: on a 27B qwen35 a verification of 4 positions
// costs ~1.35 single steps, of 3 ~1.25; ~2.3 of 3 drafts survive greedy,
// ~2 sampling. A MoE's verification reads every position's own experts —
// on Qwen4-35B-A3B (RTX 4090) 4 positions cost ~2.1 single steps — so it
// drafts 1 (~0.85 of it survives greedy: +30 % tokens a second, where 3
// drafts gain ~0).
@ dec_k_for Llm m → i {
    : i n ( __dec_k_env )
    : i bk ( llm_df_block m )
    ^ ? >= n 0 n ? > bk 0 - bk 1 ? ( llm_mtp_moe m ) 1 3
}

// NURLLAMA_DRAFT, -1 when it is not set (or no number).
@ __dec_k_env → i {
    ?? ( env_get `NURLLAMA_DRAFT` ) {
        T v → { ?? ( string_to_int v ) { T n → { ^ ? < n 0 -1 n } F _ → {} } }
        F → {}
    }
    ^ -1
}

// Did somebody ask for drafts — the command line's `k` (-1: it says nothing),
// else NURLLAMA_DRAFT?
@ dec_k_asked i k → b { ^ > ? < k 0 ( __dec_k_env ) k 0 }

// A step drafts no further than a draft the MTP block itself gives less
// than this probability (NURLLAMA_DRAFT_PMIN): the next one would hang on
// it, and each costs a pass of the block and its head.
@ dec_default_pmin → f {
    ?? ( env_get `NURLLAMA_DRAFT_PMIN` ) {
        T v → { ?? ( string_to_float v ) { T x → { ^ x } F → {} } }
        F → {}
    }
    ^ 0.0
}

// After the prefill of `pos` tokens: the logits row 0 holds the next
// token's distribution, the last evaluation's last h row its hidden state.
@ dec_new Llm m i pos Rng rng f temp i topk f topp i k → Dec {
    : b own ( llm_self_on m )
    : i bk ( llm_df_block m )
    : ~ i kk ? | | own > bk 0 ( llm_mtp_on m ) k 0
    : i most ? > bk 0 - bk 1 ( llm_mtp_max )
    ? > kk most { = kk most } {}
    ? < kk 0 { = kk 0 } {}
    : i cut ( llm_draft_cut m )
    ^ @ Dec { m rng temp topk topp kk > bk 0 pos -1 -1 1.0 ( dec_default_pmin ) ( vec_new [i] ) 0 0 0 cut LM_CUT_QUIET 0 0 ( lproc_off ) >= ( __dec_k_env ) 0 own F ? own ( llm_self_cost m ) 1.0 40.0 36.0 }
}

// The command line's --draft `k` (-1: it says nothing), before the first
// dec_next: its number holds as NURLLAMA_DRAFT's does.
@ dec_set_asked inout Dec d i k → v { ? >= k 0 { = . d asked T } {} }

// The request's logits adjustments, before the first dec_next.
@ dec_set_proc inout Dec d LProc p → v { = . d p p }

// At least `n` tokens before the turn may end, before the first dec_next.
@ dec_set_least inout Dec d i n → v { = . d least n }

// Is the reply too short to end with the token drawn next? Then it is drawn
// from its row without the tokens that end a turn, before top-k and top-p look
// at it: a row the device reduced serves as long as none of those is in it.
@ __dec_held inout Dec d → b {
    = . d drawn + . d drawn 1
    ^ <= . d drawn . d least
}

// `host`: the row is in host memory.
@ __dec_free Dec d i row b host → i {
    : ~ ( Vec f ) lg ? host ( llm_logits_row . d m row ) ( llm_logits_row_dl . d m row )
    ( lproc_no_end lg ( llm_eog_ids . d m ) )
    ^ ( sample_logits lg . d rng . d temp . d topk . d topp )
}

// The device's argmax of the row.
@ __dec_won inout Dec d i row → i {
    : b held ( __dec_held d )
    : i x ( llm_win_id . d m row )
    ^ ? & held ( llm_is_eog . d m x ) ( __dec_free d row F ) x
}

// A draw from the candidates the device kept of the row.
@ __dec_kept inout Dec d i row → i {
    : b held ( __dec_held d )
    // (a NaN row: the host's insertion keeps NaN candidates in its own order —
    // sample the row on the host, downloaded off the device)
    ? ( llm_topk_nan . d m row ) {
        ^ ? held ( __dec_free d row F ) ( sample_logits ( llm_logits_row_dl . d m row ) . d rng . d temp . d topk . d topp )
    } {}
    ? held {
        : ( Vec LmCand ) c ( llm_topk_row . d m row )
        : ~ i k 0
        ~ < k ( vec_len [LmCand] c ) {
            ? ( llm_is_eog . d m . ( vec_at [LmCand] c k ) id ) { ^ ( __dec_free d row F ) } {}
            = k + k 1
        }
    } {}
    ^ ( sample_topk_row . d m . d rng . d temp . d topp row )
}

@ __dec_draw inout Dec d i row → i {
    : b held ( __dec_held d )
    ? . . d p on {
        = . . d p hold held
        ^ ( lproc_draw . d p . d m . d rng . d temp . d topk . d topp row )
    } {}
    ^ ? held ( __dec_free d row T ) ( sample_row . d m . d rng . d temp . d topk . d topp row )
}

// The device's argmax serves a greedy step unless the logits are adjusted.
@ __dec_greedy Dec d → b { ^ & <= . d temp 0.0 ! . . d p on }

// A sampled step the device can serve its candidates for (logits_mode 4):
// the CUDA backend (on CPU the logits are already host memory), temp > 0,
// no logits adjustments, and top-k in the host insertion run's range
// (0 < topk ≤ llm_topk_max, below the vocabulary) — the same candidates
// the host would keep, reduced on the device instead of a full-vocabulary
// row downloaded for the host to scan. temp stays within [2e-270, 2e278]:
// outside it, dividing an f32 logit by temp in f64 can overflow to ±inf or
// underflow to 0, tying logits the raw order separates — the host's scaled
// comparisons would then keep different candidates than the device's raw
// pick, so such steps stay on the host path.
@ __dec_topkok Dec d → b {
    ^ & & & & & & & ( llm_topk_on_device . d m ) > . d temp 0.0 >= . d temp 2.0e-270 <= . d temp 2.0e278 > . d topk 0 <= . d topk ( llm_topk_max ) < . d topk ( llm_n_vocab . d m ) ! . . d p on
}

// How many drafts of its own a step is worth: with `a` of them right, d drafts
// give 1 + a + … + a^d tokens for d drafts and a verification, which costs
// DEC_SELF_VERIFY steps. 0: they gain less than DEC_SELF_GAIN over a step
// alone. (A number asked for holds.)
: f DEC_SELF_VERIFY 1.2
: f DEC_SELF_GAIN 1.02
// … and what they have to promise, at nine of ten right, for the chain to read
// the prompt at all: at two loops a draft costs two thirds of a step, and they
// are not worth it.
: f DEC_SELF_START 1.1

@ __dec_self_k Dec d f least → i {
    ? . d asked { ^ . d k } {}
    : f a / . d took . d tried
    : ~ i best 0
    : ~ f rate least
    : ~ f given 1.0
    : ~ f p 1.0
    : ~ i n 1
    ~ <= n . d k {
        = p * p a
        = given + given p
        : f x / given + DEC_SELF_VERIFY * # f n . d cost
        ? > x rate { = rate x = best n } {}
        = n + n 1
    }
    ^ best
}

// A step looked at `n` drafts and `ok` of them were right.
@ __dec_self_saw inout Dec d i n i ok → v {
    ? > . d tried 128.0 { = . d tried * . d tried 0.5 = . d took * . d took 0.5 } {}
    = . d tried + . d tried # f n
    = . d took + . d took # f ok
}

// The model's own chain, once the reply is long enough for it: it reads what
// there is up to `nxt`, then `nxt`. One that cannot leaves the drafts off.
@ __dec_self inout Dec d → v {
    ? & & . d own ! . d up > . d k 0 {} { ^ }
    ? == ( __dec_self_k d DEC_SELF_START ) 0 { = . d k 0 ^ } {}
    ? | < . d steps DEC_SELF_MIN < * . d steps DEC_SELF_SHARE . d pos { ^ } {}
    : ( Vec i ) one ( vec_new [i] )
    ( vec_push [i] one . d nxt )
    ? ( llm_self_fill . d m . d pos ) { = . d d1 ( llm_self_draft . d m one 0 1 . d pos ) } { = . d d1 -1 }
    ? < . d d1 0 { = . d k 0 ^ } {}
    = . d p1 ( llm_win_prob . d m 0 )
    = . d up T
}

@ dec_next inout Dec d → i {
    ? < . d qi ( vec_len [i] . d q ) {
        : i t ( vec_at [i] . d q . d qi )
        = . d qi + . d qi 1
        ( __dec_saw d t )
        ^ t
    } {}
    : Llm m . d m
    ? < . d nxt 0 {
        // the first: from the prefill's logits; the MTP block pairs the
        // prompt's last h row with it for the first draft
        : i t0 ( __dec_draw d 0 )
        = . d nxt t0
        ? & & > . d k 0 ! . d own ! . d df {
            : ( Vec i ) one ( vec_new [i] )
            ( vec_push [i] one t0 )
            = . d d1 ( llm_mtp_draft_c m one 0 1 - . d pos 1 - ( llm_last_count m ) 1 ( __dec_cut d ) )
            = . d p1 ( llm_win_prob m 0 )
        } {}
        ( __dec_saw d t0 )
        ^ t0
    } {}
    ( __dec_self d )
    // drafts this step: K, fewer at the end of the context
    : ~ i kk ? . d own ? . d up ( __dec_self_k d DEC_SELF_GAIN ) 0 . d k
    // (drafts that do not pay: none for the rest of the reply)
    ? & & . d own . d up == kk 0 { = . d k 0 } {}
    : i room - - ( llm_n_ctx m ) . d pos 1
    ? > kk room { = kk room } {}
    ? <= kk 0 {
        // (greedy: the argmax on the device — one id back, not a 248k-float
        // logits row for the host to scan)
        : ~ i t1 0
        ? ( __dec_greedy d ) {
            : ( Vec i ) one1 ( vec_new [i] )
            ( vec_push [i] one1 . d nxt )
            ( llm_eval_argmax m one1 0 1 . d pos )
            = t1 ( __dec_won d 0 )
        } {
            ? ( __dec_topkok d ) {
                // (sampled: the device reduces the row to its top-k
                // candidates — k pairs back, not a 248k-float row)
                : ( Vec i ) one2 ( vec_new [i] )
                ( vec_push [i] one2 . d nxt )
                ( llm_eval_topk m one2 0 1 . d pos . d topk )
                = t1 ( __dec_kept d 0 )
            } {
                ( llm_eval m . d nxt . d pos )
                = t1 ( __dec_draw d 0 )
            }
        }
        = . d pos + . d pos 1
        = . d nxt t1
        = . d steps + . d steps 1
        ( __dec_saw d t1 )
        ^ t1
    } {}
    // nxt, d1 … dkk
    : ~ ( Vec i ) seq ( vec_with_cap [i] + kk 1 )
    ( vec_push [i] seq . d nxt )
    ? . d df {
        : ( Vec i ) dr ( llm_df_draft m . d nxt . d pos )
        ? > kk ( vec_len [i] dr ) { = kk ( vec_len [i] dr ) } {}
        ( vec_extend_range [i] seq dr 0 kk )
    } { ( vec_push [i] seq . d d1 ) }
    : ~ i j ? . d df kk 1
    : ~ f pl . d p1
    ~ < j kk {
        ? < pl . d pmin { = kk j } {
            : ( Vec i ) prev ( vec_new [i] )
            ( vec_push [i] prev ( vec_at [i] seq j ) )
            ( vec_push [i] seq ? . d own ( llm_self_draft m prev 0 1 + . d pos j ) ( llm_mtp_draft_c m prev 0 1 - + . d pos j 1 -1 ( __dec_cut d ) ) )
            = pl ( llm_win_prob m 0 )
            = j + j 1
        }
    }
    : b greedy ( __dec_greedy d )
    : b tok ( __dec_topkok d )
    ? greedy { ( llm_eval_argmax m seq 0 + kk 1 . d pos ) } {
        ? tok { ( llm_eval_topk m seq 0 + kk 1 . d pos . d topk ) } { ( llm_eval_rows m seq 0 + kk 1 . d pos ) }
    }
    // the main model's token at each position, while it agrees with the drafts
    : ~ i acc 0
    : ~ i bonus -1
    ~ < bonus 0 {
        : ~ i x 0
        ? greedy { = x ( __dec_won d acc ) } {
            ? tok { = x ( __dec_kept d acc ) } { = x ( __dec_draw d acc ) }
        }
        ? & < acc kk == x ( vec_at [i] seq + acc 1 ) { = acc + acc 1 } { = bonus x }
    }
    // (a rollback the device could not do leaves states no later step can
    // trust: stop rather than go on from them)
    ? < acc kk {
        ? ( llm_spec_rollback m . d pos acc + kk 1 ) {} { ( nurl_panic `nurllama: the device failed taking back a rejected draft's states` ) }
    } {}
    ? . d own { ( __dec_self_saw d ? < acc kk + acc 1 kk acc ) } {}
    // the MTP block catches up on the kept positions with their true h; its
    // last row drafts the next step's d1
    : ~ ( Vec i ) cu ( vec_with_cap [i] + acc 1 )
    = j 1
    ~ <= j acc { ( vec_push [i] cu ( vec_at [i] seq j ) ) = j + j 1 }
    ( vec_push [i] cu bonus )
    ? . d df { ( llm_df_feed m + acc 1 . d pos ) } {
        // (the model's own chain has read the drafts but the last already)
        : i had ? < acc kk acc - kk 1
        = . d d1 ? . d own ( llm_self_draft m cu had - + acc 1 had + + . d pos 1 had ) ( llm_mtp_draft_c m cu 0 + acc 1 . d pos 0 ( __dec_cut d ) )
        ? & . d own < . d d1 0 { = . d k 0 } {}
        = . d p1 ( llm_win_prob m 0 )
    }
    = . d pos + + . d pos acc 1
    = . d nxt bonus
    = . d steps + . d steps 1
    = . d accepted + . d accepted acc
    : i first ( vec_at [i] cu 0 )
    = . d q cu
    = . d qi 1
    ( __dec_saw d first )
    ^ first
}
