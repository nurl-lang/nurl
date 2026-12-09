### Fixed

- **The ownership engine sees the copy a return makes of what a call lent.** `^ ( g t )` copies the call's result on the runs where `g` lent out of a value this frame owns, and the function then answers per call. The engine still read the result as a lend of the argument, so it accepted a caller that handed back a view of a value it released. Example: `first` → `field` → `view`, where `view` returns `json_str_data` of an owned copy and the caller reads freed memory.
  - The core IR now records the copy as a call before the `ret`:
    - `nurl_strdup` (or `__nurl_ret_copy_v` for a type that holds views, which keeps what the argument held) where every run copies.
    - `__nurl_ret_copyif` where only some runs copy. Its summary is a new `mixed` result: a lend of the argument, owned by the caller on some calls.
  - A call result that is the caller's own on some calls, handed back as it is, now makes the function's own summary mixed too, in the engine and in `tools/ncore`.
- **A payload matched out of a call that answers per call is a second name of what the call lent.** `?? ( row h 0 ) { T p → ( vec_push p k ) }` over a `row` that now answers per call bound `p` as its own value with no link to the element it may lend, so a push into an element inside an `Arc`'s payload was accepted. The match keeps the call's alias, and `p` names the payload of each place the call may lend: a change through `p` is a change there.
- **Library functions with no raw memory keep their declared summaries.** Since such functions are checked as safe code (AGORA-1114), the engine re-derived their summaries from the body and lost what a declared summary says. A walked library function whose summary is declared is read by that declaration again.
- **`tools/ncore` follows both fixes above.** The checker read a safe library function's summary from its body since AGORA-1114, so a callee that grows a `Vec` of slices through `slice_at ( vec_at … )` ended nothing of the caller's view. It now answers such a call by the declared summary. A payload matched out of a call that answers per call keeps the call's alias, as in nurlc. That closes 17 new false accepts against the hole sweep (`arc_payload_*`, `*vec_of_slices*`).
- **A `sink` parameter whose summary keeps a held view at its root lends the whole value it consumes.** `opt_unwrap_or` on an option of a slice was refused as a partial lend.
- **Engine diagnostics in a library file selected by `$NURL_STDLIB`.** These printed only a bare `nurlc: cannot open 'stdlib/…'`: the engine read the source by the IR's `stdlib/…` name. It now reads the file that name stands for.

### Changed

- `compiler/tests/vec_ctl_param.nu`: `take` gives the `inout` holder's field an empty `Vec` again instead of leaving it a null handle. An `inout` parameter goes back whole (docs/MEMORY.md §2.12), and the engine refuses one that goes back with a field taken. A caller could otherwise push through the null handle. The program prints the same output.
- `compiler/tests/lib_safe_fn.sh` expects the engine's wording of the return-view rule.
- `diag_borrow_elem_lend_grow_after_a_swap_in_a_loop` now names line 14 as the cause: after the swap, the push at line 14 grows the buffer `d1` views. It used to name the swap at line 17.
