### Performance

- **A loop over several Vecs that a function borrows reads their headers
  once** (AGORA-1165). A `( Vec T )` or `String` handle is the struct
  `{ i8* }` holding its control block, which is null in the empty states. A
  loop reads a Vec's data pointer and length through the block, with null
  mapped to a zero block. Nothing told LLVM that a parameter's block was
  there. So a header read placed after a bounds check (a panic edge leaves
  the loop, which makes the read "conditionally executed") stayed in the
  loop: one reload per iteration and per Vec, for every Vec but the first.
  Now, when the module is written and every ownership summary is final, a
  program function (`@__nurl_fn.F`) with a loop that borrows a Vec or
  String by value (neither takes it over, `sink`, nor keeps it, nor may
  grow it: a push writes the header a loop would read) is written as two
  definitions:
  - `F.ctl`, its body, takes each such handle as the block itself,
    `i8* nonnull dereferenceable(24) align 8`, maps the zero block back to
    null at entry and rebuilds the handle, so the body is the one it always
    was, and LICM lifts the header reads out of every loop;
  - `F`, `alwaysinline` and what every call names, maps a null block to the
    zero block and calls `F.ctl`. In the whole module it is `linkonce_odr`
    as well, so no copy of it is left once it is inlined.

  Call sites do not change, and a function with no loop keeps the handle,
  where a pointer would buy nothing. `inout` handles, closures, exports
  (`&`, `--keep`), `alwaysinline` functions, `simd` tiers and every
  function of a module without `main` are unchanged. Against main, in
  instructions (cachegrind): the plasma kernel (a frame buffer and two
  tables read in one loop) −19.8% with the buffer borrowed, −13.2% with it
  `inout`; blake2b +0.22% (register allocation where the split body is
  inlined into its caller's loop) and sha512 +0.06%; every other bench
  binary unchanged; geomean of 33 −1.08%.
- **Only the data pointer's read states that the block is there**
  (AGORA-1165). Every read of a Vec's control block carried an
  `llvm.assume` with a `dereferenceable` bundle (AGORA-857), and each
  costs every later LLVM pass that asks what is known of a value. Only the
  data pointer's read needs it (it is sunk past a bounds check); a length
  is read ahead of the check it feeds, and a block a looping function
  borrows is now dereferenceable as its parameter. With this change as a
  whole, against main: clang -O2 on the benches' IR −0.84% in all
  (geomean −0.49%), on nurl-cert's −0.91%; nurlc +0.05% compiling
  nurl-cert; peak memory unchanged. No bench binary runs an instruction
  more for it.

### Changed

- **Program-internal definitions** (AGORA-1165, inside a program's own
  module only). A looping `@__nurl_fn.F` that borrows a Vec or String is
  emitted as `@__nurl_fn.F` plus its body `@__nurl_fn.F.ctl`. Nothing
  outside the module can name these functions: a library (a module with no
  `main`) and every export are unchanged, so no source code or linked
  object changes.
  - Migrated in the same change:
    - nurl-cert's Phase D reader (`packages/nurl-cert/src/llvm_ir.nu`)
      reads `F.ctl`'s parameters and `F`'s arguments back to the handle.
      It accepts only the exact lines nurlc writes, in order, and leaves
      any function with another shape `unsupported` (`formal/CLAIM.md`,
      Phase D).
    - `tv_own_defs` (`tv_core.nu`) takes `F.ctl` as a definition of `F`,
      checked and called with `F`'s summary, as it does a `simd` tier.
    - The TV selftest (`tools/ncore/tv/selftest.sh`, part 0b, with
      `tools/ncore/tv/vec_borrowed_in_a_loop_through_its_block.nu`)
      validates the module as written and as its handle form, and checks
      that each corrupted line of the crossing is refused.
  - New gate: `compiler/tests/vec_ctl_param_ir.sh`, run by `build.sh`.
