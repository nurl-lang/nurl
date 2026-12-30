// anomaly/score.nu — bulk scoring, version training, and the stateless
// batch path, with the GPU path.
//
// Bulk scoring routes through the `gpu` package when profitable:
//
//   - `gpu_open` picks CUDA when a device is present, else the gpu
//     package's CPU backend (the same kernel compiled by the host C++
//     compiler and run under OpenMP). If neither is available — no GPU, no
//     C++ compiler — scoring silently stays on the pure-NURL loop, so a
//     bare machine behaves exactly like pre-GPU builds.
//   - Output is BIT-IDENTICAL across all three paths, by construction: the
//     kernel only walks the trees and accumulates f64 path lengths in the
//     same order as the pure loop, using per-leaf c(size) values
//     precomputed on the host by the very same `iforest_avg_path`; the
//     nonlinear finish (2^(-avg/c), the offset subtraction) runs in NURL
//     either way. IEEE-754 f64 adds in a fixed order give the same bits on
//     every backend — so backend choice can never change a verdict.
//
// `ANOMALY_GPU=0` disables the accelerator outright; `NURL_GPU=cpu` (a gpu
// package knob) forces its CPU backend on a CUDA machine. Batches under
// ANOM_GPU_MIN_ROWS rows skip the accelerator — upload latency would beat
// the win, and bit-equality makes the switch invisible.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `prep.nu`
$ `model.nu`
$ `deps/iforest/src/iforest.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/checked.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/sysinfo.nu`

// Below this many rows the pure loop wins on latency. Bit-equality of the
// paths makes the threshold unobservable in results.
: i ANOM_GPU_MIN_ROWS 128

// Batch verdict over a matrix (docs/service.md, /detect_anomalies): anomaly ⇔ predict == -1,
// i.e. decision_function < 0 (margin 0), matching the reference batch path.
: BatchReport {
    i total_rows
    i anomaly_count
    f anomaly_percentage
    ( Vec i ) anomaly_indices
    b has_anomalies
    ( Vec f ) scores
}

// ── GPU singleton ─────────────────────────────────────────────────────
//
// One GpuKit (device + kernel cache) per process, probed lazily on the first
// bulk call. The gpukit facade owns the device, the compiled `anomaly_paths`
// kernel (cached), and all the buffer marshalling. state: 0 = unprobed,
// 1 = ready, -1 = unavailable/disabled. The global — Locked, reached from
// every worker thread — owns the open kit (F = none) and drops it when
// anom_gpu_close lets it go.
: AgState {
    i state
    ? GpuKit kit
}

@ __ag_blank → ( Locked AgState ) { ^ ( locked_new [AgState] @ AgState { 0 @ ?GpuKit { F } } ) }

: ( Locked AgState ) g_ag ( __ag_blank )

@ __ag_state → i {
    : AgState a ( locked_take [AgState] g_ag )
    : i st . a state
    ( locked_restore [AgState] g_ag a )
    ^ st
}

@ __ag_set i state ? GpuKit kit → v { ( locked_set [AgState] g_ag @ AgState { state kit } ) }

// The path-walk kernel, in gpukit's checked subset. One thread per row
// (`gid`, which starts at `first + gid * step`: rows may overlap); per tree, descend by the same comparison the pure walker uses
// and accumulate depth + c(leaf) — nothing else, so the f64 sum is
// bit-identical to the host loop. Both children are read and one kept by
// a mask (`!(x < split)`: NaN goes right, as in the walker) — no branch on
// the data to mispredict.
@ __ag_kernel_body → s {
    ^ `long long base = first + gid * step;
double total = 0.0;
for (long long t = 0; t < n_trees; t++) {
    long long node = LD(roots, t);
    long long depth = 0;
    while (LD(feat, node) >= 0) {
        long long lo = LD(left, node);
        long long hi = LD(right, node);
        long long go = -(long long)!(LD(xs, base + LD(feat, node)) < LD(split, node));
        node = lo ^ ((lo ^ hi) & go);
        depth++;
    }
    total += (double)depth + LD(cleaf, node);
}
ST(out, gid, total);`
}

@ __ag_env_off → b {
    : s v ( getenv `ANOMALY_GPU` )
    ? == # i v 0 { ^ F } {}
    ^ == ( nurl_str_eq v `0` ) 1
}

// Probe once: open a GpuKit (CUDA, else the gpu package's CPU backend) and
// warm the kernel cache with `anomaly_paths`. Any failure parks the
// accelerator for the process.
//
// Every accelerated path enters through here, and the caller may be on
// any thread — `anomaly serve` scores and trains from a worker pool — so
// a live kit is bound to the calling thread before it is used: a CUDA
// context is current only on the thread that opened it, and a launch from
// another thread fails without one. gk_bind_thread is idempotent and
// costs a cuCtxSetCurrent.
@ __ag_ensure → b {
    : i st ( __ag_state )
    ? != st 0 {
        ? == st 1 { ^ ( gk_bind_thread ( __ag_kit ) ) } {}
        ^ F
    } {}
    ? ( __ag_env_off ) {
        ( __ag_set -1 @ ?GpuKit { F } )
        ^ F
    } {}
    : GpuKit kit ( gk_open 0 )
    ? ( gk_ok kit ) {} {
        ( gk_close kit )
        ( __ag_set -1 @ ?GpuKit { F } )
        ^ F
    }
    ? ( __ag_probe kit ) {} {
        ( gk_close kit )
        ( __ag_set -1 @ ?GpuKit { F } )
        ^ F
    }
    // the global holds one owner of it from here (anom_gpu_close lets it go)
    ( __ag_set 1 @ ?GpuKit { T ( GpuKit_share kit ) } )
    ^ T
}

// Compile and run the kernel once over an empty forest: the probe that it
// builds on this kit (and the kit's cache warmed for the real call).
@ __ag_probe GpuKit kit → b {
    : ~ GkCall c ( gk_call_new )
    : ( Vec f ) e0 ( vec_new [f] )
    : ( Vec i ) e1 ( vec_new [i] )
    ( __ag_bind c ( slice_from_vec [f] e0 ) ( slice_from_vec [i] e1 ) ( slice_from_vec [f] e0 ) ( slice_from_vec [i] e1 ) ( slice_from_vec [i] e1 ) ( slice_from_vec [f] e0 ) ( slice_from_vec [i] e1 ) @ IfRows { 0 0 0 } 0 0 )
    ^ ( gk_run_checked kit c `anomaly_paths` ( __ag_kernel_body ) 0 256 )
}

@ __ag_bind inout GkCall c ( Slice f ) xs ( Slice i ) feat ( Slice f ) split ( Slice i ) left ( Slice i ) right ( Slice f ) cleaf ( Slice i ) roots IfRows at i n_trees i n_out → v {
    ( gk_call_view_f c `xs` xs )
    ( gk_call_view_i c `feat` feat )
    ( gk_call_view_f c `split` split )
    ( gk_call_view_i c `left` left )
    ( gk_call_view_i c `right` right )
    ( gk_call_view_f c `cleaf` cleaf )
    ( gk_call_view_i c `roots` roots )
    ( gk_call_i64 c `first` . at first )
    ( gk_call_i64 c `step` . at step )
    ( gk_call_i64 c `n_trees` n_trees )
    ( gk_call_out_f c `out` ( vec_zeroed [f] n_out ) )
}

// One more owner of the live kit (only valid when g_ag_state == 1).
@ __ag_kit → GpuKit {
    : AgState a ( locked_take [AgState] g_ag )
    : ?GpuKit kit ?? . a kit { T k → @ ?GpuKit { T ( GpuKit_share k ) } F → @ ?GpuKit { F } }
    ( locked_restore [AgState] g_ag a )
    ?? kit {
        T k → { ^ k }
        F → { ( nurl_panic `anomaly: no GPU kit is open` ) }
    }
}

// Public view of the kit for sibling modules (aegpu.nu shares the device —
// __-prefixed functions are file-scoped). Only valid after anom_gpu_engine
// reported `cuda` or `cpu`.
@ anom_gpu_kit → GpuKit { ^ ( __ag_kit ) }

// Release the device + kernel cache (tests call this so leak checkers see a
// closed shop; a long-running service just keeps the singleton).
@ anom_gpu_close → v {
    ( __ag_set 0 @ ?GpuKit { F } )  // the global's owner, released here
}

// Which engine bulk scoring would use right now: `cuda`, `cpu` (the gpu
// package's host backend) or `none` (pure NURL loop).
@ anom_gpu_engine → s {
    ? ( __ag_ensure ) {
        ? ( gpu_is_cpu ) { ^ `cpu` } {}
        ^ `cuda`
    } {}
    ^ `none`
}

// ── Bulk raw scores ───────────────────────────────────────────────────

// Pure-NURL reference path: iforest_score per row.
// The pure path: iforest's batch scorer (c(leaf size) per node, not per
// leaf reached), over every core for a large matrix — bit-identical to
// scoring row by row, and within ~10 % of the OpenMP kernel on the same
// cores.
@ anom_scores_cpu VerModel vm ( Vec f ) scaled i n_rows i n_cols → ( Vec f ) {
    ^ ( iforest_score_rows_par . vm forest scaled n_rows ( sys_cpu_count ) )
}

// The rows of a matrix from row `from` on, for an isolation forest that takes
// them where they are.
@ anom_rows i from i n_rows i n_cols → IfRows { ^ @ IfRows { * from n_cols n_cols n_rows } }

// Map a path-length total to the iforest score, matching __score_ptr's
// arithmetic (and its degenerate branches) exactly.
@ __ag_total_to_score f total i n_trees f c_psi → f {
    ? <= n_trees 0 { ^ 0.0 } {}
    ? <= c_psi 0.0 { ^ 0.5 } {}
    : f avg / total # f n_trees
    ^ ( float_pow 2.0 - 0.0 / avg c_psi )
}

// Accelerated path. None when the accelerator is unavailable or any step
// fails (caller falls back; failures after a good probe are reported).
@ anom_scores_gpu VerModel vm ( Vec f ) scaled i n_rows i n_cols → ?( Vec f ) {
    ^ ( __ag_scores_at vm scaled ( anom_rows 0 n_rows n_cols ) )
}

@ __ag_scores_at VerModel vm ( Vec f ) scaled IfRows at → ?( Vec f ) {
    : i n_rows . at count
    ? ( __ag_ensure ) {} { ^ @ ?( Vec f ) { F } }
    : IForest fo . vm forest
    : i n_trees ( vec_len [i] . fo roots )
    : i n_nodes ( vec_len [i] . fo feature )
    ? || <= n_trees 0 <= n_nodes 0 { ^ @ ?( Vec f ) { F } } {}

    // Per-node c(size), precomputed with the same host function the pure
    // walker calls at each leaf — the kernel only ever adds these values.
    : ( Vec f ) cleaf ( vec_with_cap [f] n_nodes )
    : ~ i k 0
    ~ < k n_nodes {
        ( vec_push [f] cleaf ( iforest_avg_path ( vec_at [i] . fo size k ) ) )
        = k + k 1
    }

    // One checked launch over views of the forest and the matrix (nothing
    // copied on the host); the kernel is checked and compiled once.
    : GpuKit kit ( __ag_kit )
    : ~ GkCall c ( gk_call_new )
    ( __ag_bind c ( slice_from_vec [f] scaled ) ( slice_from_vec [i] . fo feature ) ( slice_from_vec [f] . fo split ) ( slice_from_vec [i] . fo left ) ( slice_from_vec [i] . fo right ) ( slice_from_vec [f] cleaf ) ( slice_from_vec [i] . fo roots ) at n_trees n_rows )
    : b ok ( gk_run_checked kit c `anomaly_paths` ( __ag_kernel_body ) n_rows 256 )
    : ( Vec f ) totals ( gk_call_take_f c `out` )

    ? ok {} {
        ( nurl_eprintln `anomaly: gpu scoring failed, falling back to the pure path` )
        ^ @ ?( Vec f ) { F }
    }

    // Finish on the host, byte-for-byte the pure walker's arithmetic.
    : ( Vec f ) out ( vec_with_cap [f] n_rows )
    : f cpsi . fo c_psi
    : ~ i r 0
    ~ < r n_rows {
        ( vec_push [f] out ( __ag_total_to_score ( vec_at [f] totals r ) n_trees cpsi ) )
        = r + r 1
    }
    ^ @ ?( Vec f ) { T out }
}

// Raw iforest scores for every row of an already-standardised matrix,
// through the best available engine. Bit-identical on all engines.
@ anom_scores VerModel vm ( Vec f ) scaled i n_rows i n_cols → ( Vec f ) {
    ^ ( __ag_scores vm scaled ( anom_rows 0 n_rows n_cols ) )
}

@ __ag_scores VerModel vm ( Vec f ) scaled IfRows at → ( Vec f ) {
    // (rows that the data does not hold score "no information" on the pure path;
    // the kernel would read others for them)
    ? & >= . at count ANOM_GPU_MIN_ROWS == ( iforest_rows_held scaled at . . vm forest n_cols ) . at count {
        : ?( Vec f ) got ( __ag_scores_at vm scaled at )
        ?? got {
            T out → { ^ out }
            F _ → {}
        }
    } {}
    ^ ( iforest_score_rows_at . vm forest scaled at ( sys_cpu_count ) )
}

// decision_function for every row: -score - offset, same expression as
// anom_decision.
@ anom_decisions VerModel vm ( Vec f ) scaled i n_rows i n_cols → ( Vec f ) {
    ^ ( anom_decisions_at vm scaled ( anom_rows 0 n_rows n_cols ) )
}

// …of the rows `at` of `scaled`: the tail of a matrix, or its windows.
@ anom_decisions_at VerModel vm ( Vec f ) scaled IfRows at → ( Vec f ) {
    : ( Vec f ) ss ( __ag_scores vm scaled at )
    : f off . vm offset
    : ~ i r 0
    ~ < r . at count {
        ( vec_put [f] ss r - - 0.0 ( vec_at [f] ss r ) off )
        = r + r 1
    }
    ^ ss
}

// ── Percentile (numpy 'linear' interpolation, for contamination) ──────

// q in [0,1] over an ASCENDING-sorted vector.
@ _an_percentile ( Vec f ) sorted f q → f {
    : i n ( vec_len [f] sorted )
    ? <= n 0 { ^ 0.0 } {}
    : ( Slice f ) dp ( slice_from_vec [f] sorted )
    ? <= n 1 { ^ ( slice_at [f] dp 0 ) } {}
    : ~ f pos * q # f - n 1
    ? < pos 0.0 { = pos 0.0 } {}
    : ~ i lo # i ( float_floor pos )
    ? >= lo - n 1 { ^ ( slice_at [f] dp - n 1 ) } {}
    : f frac - pos # f lo
    ^ + ( slice_at [f] dp lo ) * - ( slice_at [f] dp + lo 1 ) ( slice_at [f] dp lo ) frac
}

// ── Version training ──────────────────────────────────────────────────

// Train one version's forest over an ALREADY-STANDARDISED row-major matrix.
// `cfg.max_samples` is clamped to the row count; contamination < 0 = "auto"
// (offset pinned at -0.5), else offset_ is the 100*c percentile of the
// training set's score_samples — so `predict == -1` flags ~c of training.
@ anom_train_version ( Vec f ) scaled i n_rows i n_cols VerCfg cfg → VerModel {
    ^ ( anom_train_version_at scaled ( anom_rows 0 n_rows n_cols ) n_cols cfg )
}

// …over the rows `at` of `scaled`, which are not copied: the last days of the
// ring, or every window of 100 rows in it.
@ anom_train_version_at ( Vec f ) scaled IfRows at i n_cols VerCfg cfg → VerModel {
    : i n_rows . at count
    : ~ i samp . cfg max_samples
    ? > samp n_rows { = samp n_rows } {}
    : IForest fo ( iforest_train_at scaled at n_cols . cfg n_estimators samp ANOM_SEED )
    : ~ VerModel vm @ VerModel {
        ( string_from ( string_data . cfg vname ) )
        fo
        -0.5
        . cfg decision_margin
        n_cols
        T
    }
    ? >= . cfg contamination 0.0 {
        : ( Vec f ) raw ( __ag_scores vm scaled at )
        : ( Vec f ) ss ( vec_with_cap [f] n_rows )
        : ( Slice f ) rp ( slice_from_vec [f] raw )
        : ~ i r 0
        ~ < r n_rows {
            ( vec_push [f] ss - 0.0 ( slice_at [f] rp r ) )
            = r + r 1
        }
        ( sort_by [f] ss \ f a f b → i {
            ? < a b { ^ -1 } {}
            ? > a b { ^ 1 } {}
            ^ 0
        } )
        = . vm offset ( _an_percentile ss . cfg contamination )
    } {}
    ^ vm
}

// ── Batch (stateless) scoring ─────────────────────────────────────────

// Fit a scaler over the raw matrix, train one version on the standardised
// copy, then score every row. Anomaly ⇔ decision_function <= -cfg.margin
// (margin 0 reproduces the reference's predict == -1 batch rule).
@ anomaly_batch ( Vec f ) data i n_rows i n_cols VerCfg cfg → BatchReport {
    : Scaler sc ( scaler_fit data n_rows n_cols )
    : ( Vec f ) scaled ( vec_clone [f] data )
    ( scaler_apply_matrix sc scaled n_rows n_cols )
    : VerModel vm ( anom_train_version scaled n_rows n_cols cfg )

    : ( Vec f ) scores ( anom_decisions vm scaled n_rows n_cols )
    : ( Vec i ) hits ( vec_new [i] )
    : ( Slice f ) dfp ( slice_from_vec [f] scores )
    : ~ i r 0
    ~ < r n_rows {
        ? ( anom_is_anomaly vm ( slice_at [f] dfp r ) ) { ( vec_push [i] hits r ) } {}
        = r + r 1
    }

    : i n_hits ( vec_len [i] hits )
    : ~ f pct 0.0
    ? > n_rows 0 { = pct / * # f n_hits 100.0 # f n_rows } {}
    ^ @ BatchReport { n_rows n_hits pct hits > n_hits 0 scores }
}
