// model_test.nu — M2 unit tests: version kernel over iforest, decision
// conventions, contamination pinning, batch report parity, determinism.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/rng.nu`
$ `src/prep.nu`
$ `src/model.nu`
$ `src/score.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ pline s x → v {
    ( nurl_print x )
    ( nurl_print `\n` )
}

@ check b cond s label → v {
    ? cond {
        ( nurl_print `ok ` )
        ( pline label )
        = g_pass + g_pass 1
    } {
        ( nurl_print `FAIL ` )
        ( pline label )
        = g_fail + g_fail 1
    }
}

// 200 2-D points near the origin + 8 far-away outliers (deterministic).
// Outliers occupy the LAST 8 row indices (200..207).
@ make_data → ( Vec f ) {
    : Rng g ( rng_seed 7 )
    : ( Vec f ) data ( vec_with_cap [f] 416 )
    : ~ i k 0
    ~ < k 200 {
        ( vec_push [f] data - * ( rng_u01 g ) 2.0 1.0 )
        ( vec_push [f] data - * ( rng_u01 g ) 2.0 1.0 )
        = k + k 1
    }
    = k 0
    ~ < k 8 {
        ( vec_push [f] data + 8.0 ( rng_u01 g ) )
        ( vec_push [f] data + 8.0 ( rng_u01 g ) )
        = k + k 1
    }
    ^ data
}

@ test_cfg f contamination f margin → VerCfg {
    ^ @ VerCfg { ( string_from `test` ) 0 0 0 0 100 256 contamination margin T }
}

// ── Outlier separation, margin rule, report parity ────────────────────

@ test_batch_outliers → v {
    : ( Vec f ) data ( make_data )
    : VerCfg cfg ( test_cfg -1.0 0.1 )
    : BatchReport rep ( anomaly_batch data 208 2 cfg )

    ( check == . rep total_rows 208 `batch: total_rows` )

    // Every injected outlier (rows 200..207) must be flagged...
    : ~ i outliers_hit 0
    : i nh ( vec_len [i] . rep anomaly_indices )
    : ~ i k 0
    ~ < k nh {
        ?? ( vec_get [i] . rep anomaly_indices k ) {
            T idx → { ? >= idx 200 { = outliers_hit + outliers_hit 1 } {} }
            F _ → {}
        }
        = k + k 1
    }
    ( check == outliers_hit 8 `batch: all 8 injected outliers flagged` )
    // ...with few false positives (allow < 5% of the normals).
    ( check < - . rep anomaly_count 8 10 `batch: few false positives` )
    ( check . rep has_anomalies `batch: has_anomalies` )

    // anomaly_percentage = count / total * 100.
    : f want / * # f . rep anomaly_count 100.0 208.0
    ( check < ( float_abs - . rep anomaly_percentage want ) 0.000001 `batch: percentage parity` )

    // Outlier scores are far more negative than a typical normal score.
    : ~ f df_norm 0.0
    ?? ( vec_get [f] . rep scores 0 ) { T x → { = df_norm x } F _ → {} }
    : ~ f df_out 0.0
    ?? ( vec_get [f] . rep scores 207 ) { T x → { = df_out x } F _ → {} }
    ( check < df_out df_norm `batch: outlier df below normal df` )
    ( check <= df_out -0.1 `batch: outlier crosses the margin` )

}

// ── Determinism: fixed seed ⇒ identical scores ────────────────────────

@ test_determinism → v {
    : ( Vec f ) data ( make_data )
    : VerCfg cfg1 ( test_cfg -1.0 0.1 )
    : VerCfg cfg2 ( test_cfg -1.0 0.1 )
    : BatchReport r1 ( anomaly_batch data 208 2 cfg1 )
    : BatchReport r2 ( anomaly_batch data 208 2 cfg2 )
    : ~ b same T
    : i n ( vec_len [f] . r1 scores )
    ? == n ( vec_len [f] . r2 scores ) {} { = same F }
    : ( Slice f ) a ( slice_from_vec [f] . r1 scores )
    : ( Slice f ) b2 ( slice_from_vec [f] . r2 scores )
    : ~ i k 0
    ~ < k n {
        ? == ( slice_at [f] a k ) ( slice_at [f] b2 k ) {} { = same F }
        = k + k 1
    }
    ( check same `determinism: two trainings give byte-identical scores` )
}

// ── Contamination pinning ─────────────────────────────────────────────
//
// With contamination = c and margin = 0, offset_ sits at the 100*c
// percentile of training score_samples, so ~c of the training rows come
// out with decision_function < 0.

@ test_contamination → v {
    : ( Vec f ) data ( make_data )
    : VerCfg cfg ( test_cfg 0.05 0.0 )
    : BatchReport rep ( anomaly_batch data 208 2 cfg )
    // 5% of 208 ≈ 10.4 — allow slack for score ties around the cut.
    ( check >= . rep anomaly_count 6 `contamination: >= 6 of 208 flagged` )
    ( check <= . rep anomaly_count 16 `contamination: <= 16 of 208 flagged` )

    // auto ⇒ offset pinned at exactly -0.5.
    : ( Vec f ) data2 ( make_data )
    : VerCfg cfg2 ( test_cfg -1.0 0.0 )
    : Scaler sc ( scaler_fit data2 208 2 )
    ( scaler_apply_matrix sc data2 208 2 )
    : VerModel vm ( anom_train_version data2 208 2 cfg2 )
    ( check == . vm offset -0.5 `contamination: auto offset = -0.5` )
}

// ── Rows where they are ───────────────────────────────────────────────

// One value per row: are they the same, to the bit?
@ same_values ( Vec f ) a ( Vec f ) c → b {
    ? != ( vec_len [f] a ) ( vec_len [f] c ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [f] a ) {
        ? != ( vec_at [f] a k ) ( vec_at [f] c k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A forest over the windows of a matrix, or over its tail, is the one over a
// copy of those rows, and so is every decision of it. `rows` of 2 columns,
// windows of 5 rows that start 3 apart; more of them than one thread scores.
@ test_views i rows → v {
    : ( Vec f ) data ( vec_with_cap [f] * rows 2 )
    : ~ i r 4711
    : ~ i k 0
    ~ < k * rows 2 {
        = r % + * r 1103515245 12345 2147483648
        ( vec_push [f] data / # f % / r 65536 2000 100.0 )
        = k + k 1
    }
    : VerCfg cfg ( test_cfg 0.1 0.0 )

    : i nwin + / - rows 5 3 1
    : ( Vec f ) copied ( vec_with_cap [f] * nwin 10 )
    = k 0
    ~ < k nwin { ( vec_extend_range [f] copied data * k 6 10 ) = k + k 1 }
    : IfRows wins @ IfRows { 0 6 nwin }
    : VerModel a ( anom_train_version copied nwin 10 cfg )
    : VerModel c ( anom_train_version_at data wins 10 cfg )
    ( check == . a offset . c offset `views: a forest of windows has the copy's offset` )
    ( check ( same_values ( anom_decisions a copied nwin 10 ) ( anom_decisions_at c data wins ) ) `views: and its decisions` )
    ( check ( same_values ( iforest_score_rows_at . a forest copied @ IfRows { 0 10 nwin } 1 ) ( iforest_score_rows_at . c forest data wins 4 ) ) `views: on one thread or four` )

    : i from / rows 3
    : ( Vec f ) tail ( vec_new [f] )
    ( vec_extend_range [f] tail data * from 2 * - rows from 2 )
    : IfRows last ( anom_rows from - rows from 2 )
    : VerModel e ( anom_train_version tail - rows from 2 cfg )
    : VerModel g ( anom_train_version_at data last 2 cfg )
    ( check & == . e offset . g offset ( same_values ( anom_decisions e tail - rows from 2 ) ( anom_decisions_at g data last ) ) `views: a forest of the last rows is the copy's` )

    // (rows that the data does not hold are no points: no information)
    : ( Vec f ) past ( iforest_score_rows_at . g forest data @ IfRows { * - rows 2 2 2 4 } 1 )
    ( check & & != ( vec_at [f] past 1 ) 0.5 == ( vec_at [f] past 2 ) 0.5 == ( vec_at [f] past 3 ) 0.5 `views: rows past the end score 0.5` )
    : ( Vec f ) before ( iforest_score_rows_at . g forest data @ IfRows { 2 -2 4 } 1 )
    ( check & & & != ( vec_at [f] before 0 ) 0.5 != ( vec_at [f] before 1 ) 0.5 == ( vec_at [f] before 2 ) 0.5 == ( vec_at [f] before 3 ) 0.5 `views: and rows before the start` )
    // (enough of them for the accelerated path, which does not take them)
    : ( Vec f ) mostly ( anom_decisions_at g data @ IfRows { * - rows 1 2 2 200 } )
    ( check & != ( vec_at [f] mostly 0 ) ( vec_at [f] mostly 1 ) == ( vec_at [f] mostly 1 ) - -0.5 . g offset `views: nor does an accelerator read others for them` )
}

@ main → i {
    ( test_batch_outliers )
    ( test_views 300 )
    ( test_views 15000 )
    ( test_determinism )
    ( test_contamination )
    : String summary ( string_from `model_test: ` )
    ( string_push_int summary g_pass )
    ( string_push_str summary ` passed, ` )
    ( string_push_int summary g_fail )
    ( string_push_str summary ` failed` )
    ( pline ( string_data summary ) )
    ? > g_fail 0 { ^ 1 } {}
    ^ 0
}
