// packages/nurllama/src/sample.nu — host-side sampling over the logits.
//
//   ( sample_greedy m )                → i   argmax
//   ( sample_next m rng temp topk topp ) → i softmax(T) → top-k → top-p → draw
//   ( sample_logits lg rng temp topk topp ) → i  the same over a row in hand
//
// temp ≤ 0 collapses to greedy. top-k ≤ 0 disables the k filter;
// topp ≥ 1 disables the nucleus filter. Deterministic under a seeded Rng.

$ `stdlib/core/vec.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/std/float.nu`  // exp
$ `stdlib/std/sort.nu`
$ `deps/gpu/src/gpu.nu`
$ `model.nu`

@ sample_greedy Llm m → i { ^ ( sample_greedy_row m 0 ) }

// The same over row `row` of an every-position evaluation (llm_eval_rows).
@ sample_greedy_row Llm m i row → i {
    : i n ( llm_n_vocab m )
    : ( Vec f ) lg ( llm_logits_row m row )
    : ~ i best 0
    : ~ f bv ( vec_at [f] lg 0 )
    : ~ i k 1
    ~ < k n {
        : f v ( vec_at [f] lg k )
        ? > v bv {
            = best k
            = bv v
        } {}
        = k + k 1
    }
    ^ best
}

// A token the draw may pick: its temperature-scaled logit and its id.
: SCand {
    f v
    i id
}

// Best first; equal logits in id order, so the draw is the same however
// the sort moved them.
@ __sm_by_logit SCand a SCand b → i {
    ? > . a v . b v { ^ -1 } {}
    ? < . a v . b v { ^ 1 } {}
    ^ ? < . a id . b id -1 ? > . a id . b id 1 0
}

@ sample_next Llm m Rng rng f temp i topk f topp → i { ^ ( sample_row m rng temp topk topp 0 ) }

// The same over row `row` of an every-position evaluation (llm_eval_rows).
@ sample_row Llm m Rng rng f temp i topk f topp i row → i {
    ? <= temp 0.0 { ^ ( sample_greedy_row m row ) } {}
    ^ ( sample_logits ( llm_logits_row m row ) rng temp topk topp )
}

// The argmax of a logits row (equal logits: the lowest id).
@ sample_argmax ( Vec f ) lg → i {
    : i n ( vec_len [f] lg )
    : ~ i best 0
    : ~ f bv ( vec_at [f] lg 0 )
    : ~ i k 1
    ~ < k n {
        : f v ( vec_at [f] lg k )
        ? > v bv { = best k = bv v } {}
        = k + k 1
    }
    ^ best
}

// The same draw over a logits row the caller holds (and may have changed:
// src/lproc.nu's penalties, bias and masks). temp ≤ 0: the argmax.
@ sample_logits ( Vec f ) lg Rng rng f temp i topk f topp → i {
    ? <= temp 0.0 { ^ ( sample_argmax lg ) } {}
    : i n ( vec_len [f] lg )

    // the max for a stable softmax
    : ~ f mx -1.0e30
    : ~ i k 0
    ~ < k n {
        : f v / ( vec_at [f] lg k ) temp
        ? > v mx { = mx v } {}
        = k + k 1
    }

    // The candidates. Only a filter needs them in order — top-k keeps the k
    // best, top-p walks them best first. top-k keeps its k best in one pass
    // (an insertion into a sorted run of k, rare once it fills: O(n), where
    // sorting a 248k vocabulary cost ~25 ms a token). top-p alone sorts only
    // the logits within 30 of the max (e^−30 a token: the rest of the
    // vocabulary holds under 10⁻⁷ of the mass). Without either, the draw
    // takes them as they come.
    : b ktop & > topk 0 < topk n
    : b ptop & > topp 0.0 < topp 1.0
    // (the insertion run is O(n·k) in the worst order: a large k sorts the
    // whole vocabulary once instead, O(n log n), and keeps its k best)
    : b kins & ktop <= topk 256
    : ~ ( Vec SCand ) c ( vec_with_cap [SCand] ? kins + topk 1 n )
    ? kins {
        = k 0
        ~ < k n {
            : f v / ( vec_at [f] lg k ) temp
            : i nc ( vec_len [SCand] c )
            ? | < nc topk > v . ( vec_at [SCand] c - nc 1 ) v {
                // the first kept one it beats (ties keep id order)
                : ~ i at nc
                ~ & > at 0 > v . ( vec_at [SCand] c - at 1 ) v { = at - at 1 }
                ( vec_push [SCand] c @ SCand { v k } )
                : ~ i j - ( vec_len [SCand] c ) 1
                ~ > j at {
                    ( vec_set [SCand] c j ( vec_at [SCand] c - j 1 ) )
                    = j - j 1
                }
                ( vec_set [SCand] c at @ SCand { v k } )
                ? > ( vec_len [SCand] c ) topk { : ?SCand _d ( vec_pop [SCand] c ) } {}
            } {}
            = k + k 1
        }
    } {
        = k 0
        ~ < k n {
            : f v / ( vec_at [f] lg k ) temp
            ? | | ktop ! ptop >= v - mx 30.0 { ( vec_push [SCand] c @ SCand { v k } ) } {}
            = k + k 1
        }
        ? | ktop ptop { ( sort_by [SCand] c \ SCand a SCand b → i { ^ ( __sm_by_logit a b ) } ) } {}
        ? ktop { : b _t ( vec_truncate [SCand] c topk ) } {}
    }
    ^ ( __sm_finish c mx rng topp ptop )
}

// The draw over a candidate list already in hand, best first: the stable
// softmax (mx the row's max), the top-p cut, the draw. Shared by
// sample_logits and the device top-k path (sample_topk_row) so both weigh
// and draw in the same order — the same bits for the same candidates.
@ __sm_finish ( Vec SCand ) c f mx Rng rng f topp b ptop → i {
    : i keep ( vec_len [SCand] c )

    // softmax over the kept prefix
    : ( Vec f ) w ( vec_with_cap [f] keep )
    : ~ f sum 0.0
    : ~ i a 0
    ~ < a keep {
        : f e ( exp - . ( vec_at [SCand] c a ) v mx )
        ( vec_push [f] w e )
        = sum + sum e
        = a + a 1
    }

    // top-p: walk the (sorted) prefix until cumulative mass ≥ topp
    : ~ i last keep
    ? ptop {
        : ~ f acc 0.0
        : ~ i b2 0
        = last 0
        ~ & < b2 keep < acc * topp sum {
            ?? ( vec_get [f] w b2 ) { T x → { = acc + acc x } F → {} }
            = b2 + b2 1
            = last b2
        }
        ? < last 1 { = last 1 } {}
    } {}

    // draw
    : ~ f psum 0.0
    = a 0
    ~ < a last {
        ?? ( vec_get [f] w a ) { T x → { = psum + psum x } F → {} }
        = a + a 1
    }
    : f r * ( rng_u01 rng ) psum
    : ~ f acc2 0.0
    : ~ i pick . ( vec_at [SCand] c 0 ) id
    : ~ b found F
    = a 0
    ~ & < a last ! found {
        ?? ( vec_get [f] w a ) { T x → { = acc2 + acc2 x } F → {} }
        ? >= acc2 r {
            = pick . ( vec_at [SCand] c a ) id
            = found T
        } {}
        = a + a 1
    }
    ^ pick
}

// The draw over a row whose top-k the device already reduced (llm_eval_topk,
// logits_mode 4): the same candidates, in the same order, as the host's
// insertion run would keep — each logit widened f32 → f64 exactly as
// llm_logits_row does and scaled by temp in f64, and mx the same max the
// host's full-row pass finds (the best candidate is the row's max, and
// f64 division is monotonic) — so the softmax, the top-p cut and the draw
// come out bit-identical to sampling the downloaded row.
@ sample_topk_row Llm m Rng rng f temp f topp i row → i {
    : ( Vec LmCand ) cands ( llm_topk_row m row )
    : i k ( vec_len [LmCand] cands )
    : ~ ( Vec SCand ) c ( vec_with_cap [SCand] k )
    : ~ f mx -1.0e30
    : ~ i j 0
    ~ < j k {
        : LmCand cd ( vec_at [LmCand] cands j )
        : f v / . cd lg temp
        ? > v mx { = mx v } {}
        ( vec_push [SCand] c @ SCand { v . cd id } )
        = j + j 1
    }
    ? > k 0 { ^ ( __sm_finish c mx rng topp & > topp 0.0 < topp 1.0 ) } {}
    // (no candidate: a row of NaN logits. The host path keeps its first topk
    // ids, fires the draw — one rng_u01 — and lands on id 0; consume the same
    // one draw so the rng state stays aligned with the host path)
    : f _r ( rng_u01 rng )
    ^ 0
}
