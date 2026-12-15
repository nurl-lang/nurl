### Performance

- **A range-versioned nest inlines the small leaves it calls, and bounds a wrapped index** (AGORA-1276). A loop that called a function of the program's was not copied: the call would have kept the copy's checks, and only the caller knows its arguments' ranges. gameoflife's `neighbours ( Vec i ) cur i cx i cy` reads `cur` at a wrapped `cy ± 1`, `cx ± 1`, in range only because `step`'s counters keep `cx` in `[0, GW)` and `cy` in `[0, GH)`. Two changes close that gap:
  - **Leaf inlining.** A leaf is a function whose only calls are its Vec accesses and assumptions, at most 200 lines of IR, with one `ret`. Range versioning now inlines a leaf where its caller calls it, before writing the guard:
    - its scalar parameters become the call's arguments;
    - its borrowed Vec becomes the caller's slot it was read from;
    - its locals are renamed `.iK`, and its allocas move to the caller's entry block;
    - its `ret` becomes a branch to the call's continuation.

    LLVM inlined such a function anyway; now the caller's nest is versioned whole, and its guard bounds the leaf's indices by the caller's counters.
  - **Phi ranges.** A phi now has a range: each way's incoming value is ranged under the facts on the way into its block, an empty way is left out (`D.RangeVersion.iv_way`), and the ways meet in their hull (`iv_hull`). `? < x 0 + x W ? >= x W - x W x` thus lies in `[0, W - 1]`.

  The headless gameoflife twin goes 177.4 M → 118.7 M instructions, 1.038× its raw-pointer twin (it was 1.80× before AGORA-1276). Every other benchmark is within ±0.01 % with the same output. Split builds (`--split`) and functions of 64 KiB of IR or more inline nothing.

- **The journal and panic passes find calls with a memchr, not a memmem per line** (AGORA-1276). `__mp_compute` (which functions may panic) and `__jrnl_push_elidable` (whether a journal push can be dropped) searched for ` call ` with memmem, the second once on every line after every push. Both now use `__fold_find`, a memchr for the pattern's `c` and a compare. That pays for the leaf capture and the inlining above, and more: against the compiler before AGORA-1276's leaf inlining, a self-compile takes 0.26 % fewer instructions and nurllama 0.10 % fewer. The self-compile's output is byte-identical; nurllama's changes only because its leaves are inlined.
