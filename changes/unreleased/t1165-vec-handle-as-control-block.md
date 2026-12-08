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
  program function (`@__nurl_fn.F`) with a loop (a `~` or an iteration
  `~ x xs`) that borrows a Vec or String by value (neither takes it over, `sink`, nor keeps it, nor may
  grow it: a push writes the header a loop would read) is written as two
  definitions:
  - `F.ctl`, its body, takes each such handle as the block itself,
    `i8* nonnull dereferenceable(24) align 8`, maps the zero block back to
    null at entry and rebuilds the handle, so the body is the one it always
    was. Where each loop is entered it states the blocks dereferenceable
    again (`llvm.assume` with a `dereferenceable` bundle per block): from
    LLVM 21 on, a parameter's `dereferenceable` holds at entry only, for
    any function that may free (one that can panic drains the recover
    journal). So without that statement clang 23, the pinned toolchain,
    left the second and third Vec's header reads in the loop. With it,
    LICM lifts them out of every loop, and the vectoriser can widen the
    loop;
  - `F`, `alwaysinline` and what every call names, maps a null block to the
    zero block and calls `F.ctl`. In the whole module it is `linkonce_odr`
    as well, so no copy of it is left once it is inlined.

  Call sites do not change, and a function with no loop keeps the handle,
  where a pointer would buy nothing. `inout` handles, closures, exports
  (`&`, `--keep`), `alwaysinline` functions, `simd` tiers, every
  function of a module without `main`, and a program's own `String` or
  `Vec` of the library's layout (its one pointer may point at anything)
  are unchanged. Against main, in
  instructions (cachegrind, clang 23.1.5):
  - the plasma kernel (a frame buffer and two tables read in one loop):
    −11.5% with the buffer borrowed, −16.0% with it `inout`;
  - blake2b −0.11%, csv_table_pipeline −0.11%;
  - sha512 +0.10%: LTO's argument promotion turns the one block that
    `__sha512_transform` only reads into a load at each call, which costs
    a reload and a register move in its caller's loop;
  - every other bench within ±0.01%; geomean of the 31 benches whose work
    is fixed −0.004%. pq, pq_compare, stdlib_hotpath and crypto_hotpath
    size their runs by time, so their counts do not compare.
- **Only the data pointer's read states that the block is there**
  (AGORA-1165). Every read of a Vec's control block carried an
  `llvm.assume` with a `dereferenceable` bundle (AGORA-857), and each
  costs every later LLVM pass that asks what is known of a value. Only the
  data pointer's read needs it (it is sunk past a bounds check); a length
  is read ahead of the check it feeds, and a block a looping function
  borrows is now dereferenceable as its parameter. With this change as a
  whole, against main (clang 23.1.5):
  - clang -O2 on the benches' IR: −0.37% in all (geomean −0.42%);
  - on nurl-cert's IR: −0.13%, with this change's reader in it;
  - nurlc compiling itself (the same input): +0.16% instructions. Its own
    code is +0.025%; the rest is libc's `strcmp` on the same 35 million
    calls, landing on other alignments. CPU time is within noise (+0.15%
    over 25 interleaved runs, sd 4%);
  - peak memory unchanged;
  - nurl-cert's `.text` +0.78% (same source): each call into a split
    function maps a null block to the zero block where the handle is not
    known non-null.
  - nurl-cert's Phase D reader copies each line once (its comment and
    trailing attachments are taken off in one pass, `__ll_strip_line`,
    into a buffer of exactly the line's size, which a block keeps), and
    asks whether it is blank without another copy. `nurl-cert tv --sums`
    on nurlc's own IR (4153 functions), against the reader before this
    change's checks were added: 1.7% fewer instructions (callgrind), and
    peak RSS 177.3 MB vs 185.0 MB (-4.2%). On nurl-cert's own IR: 5.7%
    fewer instructions.

### Changed

- **Program-internal definitions** (AGORA-1165, inside a program's own
  module only). A looping `@__nurl_fn.F` that borrows a Vec or String is
  emitted as `@__nurl_fn.F` plus its body `@__nurl_fn.F.ctl`. Both are
  outside the supported source API: no NURL source can name them. In the
  whole-module IR, `F.ctl` has default linkage, so another LLVM module
  linked with it could name it, as it could any `@__nurl_fn.` symbol. A
  library (a module with no `main`) and every export are unchanged, so no
  source code or linked object changes.
  - Migrated in the same change:
    - nurl-cert's Phase D reader (`packages/nurl-cert/src/llvm_ir.nu`)
      reads `F.ctl`'s parameters and `F`'s arguments back to the handle.
      It accepts only the exact crossing lines nurlc writes, and leaves
      any function with another shape `unsupported` (`formal/CLAIM.md`,
      Phase D). The order it checks is the one within a parameter (its
      `.vz`, `.vh` and `insertvalue` lines, in that order) and within a
      call argument; the order across parameters is not checked: each
      parameter's rebuild is read on its own, so rebuilds of several
      parameters may interleave or come in another order than the
      parameters' (nurlc writes them one after another, in parameter
      order). For the loop-entry statement it checks the contents (each
      rebuilt block, 24 bytes, in the order the rebuilds begin, at their
      `.vz` lines), not where or how often it stands, and drops it after the rebuild. What the statement says
      holds at every point of the body, whose blocks are borrowed for the
      whole call.
    - `tv_own_defs` (`tv_core.nu`) takes `F.ctl` as a definition of `F`,
      checked and called with `F`'s summary, as it does a `simd` tier.
    - The TV selftest (`tools/ncore/tv/selftest.sh`, part 0b, with
      `tools/ncore/tv/vec_borrowed_in_a_loop_through_its_block.nu`)
      validates the module as written and as its handle form, and checks
      that selected corruptions of the crossing are refused (among them
      the null map, its test and its argument, a body that keeps the zero
      block, a block named before or past its rebuild or never rebuilt, a
      loop-entry statement of another size, a block stated twice in one
      bundle (a repeat of the exact statement after the rebuild is read),
      a crossing under a name nurlc does not write, a block handed to its
      body untraced, the body called under its quoted name or with a blank
      before its arguments, and a large struct handed on without the
      `byval` its wrapper's header gives it). The same fixture with the
      struct parameter named `vc0` validates: its `%vc0.bv` is a
      parameter, not a crossing's register.
      `tools/ncore/tv/vec_block_beside_a_large_struct.nu` checks that a
      function whose loop runs beside a by-memory struct parameter
      validates split: its wrapper hands the body each parameter exactly
      as its header writes it.
      `tools/ncore/tv/vec_block_beside_a_sink.nu` checks that a body
      called twice with a String the function takes over is refused: a
      mismatch under the body's bare name; unsupported under its quoted
      name, its quoted name with an escaped `.` (`\2E`), or with a blank
      before its arguments. A release helper called under its quoted
      name or with a blank leaves its function unsupported too.
  - New gate: `compiler/tests/vec_ctl_param_ir.sh`, run by `build.sh`.
    It has a looping case for five of the exclusions: a sink, one that
    grows its Vec, a read-only `inout` Vec, a `--keep` function and a
    closure each keep the handle with a loop in their body. The
    `alwaysinline` and `simd` exclusions have no looping case there. Its
    -O2 check counts header reads in every loop inside `blend`'s row
    loop, not only the deepest. It is a heuristic: a loop's depth is read
    from the order of the blocks and their back branches, and a header
    read is a load from a block parameter or from an address made of one
    by any chain of GEPs.

### Fixed

- **nurl-cert checks each definition of a function against what the core IR records for that function** (AGORA-1165). Phase D looked the function's sinks, lends, forgets, protected temporaries and arm bindings up under the LLVM definition's own name. A `simd` tier (`F.base`, `F.x86v3`, `F.x86v4`) and the new `F.ctl` body found none of them, so a temporary the core IR never moves could be handed on in such a body without a mismatch. Each definition is now looked up under its function (`tv_def_of`), and only a suffix after a whole function name counts: a source function named `ctl`, `base`, `x86v3` or `x86v4` (`__nurl_fn.ctl`) is its own, while its body `__nurl_fn.ctl.ctl` is its. The TV selftest refuses a `.ctl` body that hands a protected temporary to a sink (it validated before), and the same hand-on in a function named `ctl`.
- **nurl-cert refuses a global named as nurlc never writes one** (AGORA-1165). LLVM reads `@"F"`, with its `\\` and `\XX` escapes, as the same symbol as `@F`, and `@F (…)` as a call of `F`. Phase D read such a call under another name: one matched no summary, destructor or `.ctl` body and was read as a call of an unsummarized callee, which borrows what it is passed, so a split function that handed a String it takes over to its body twice under `@"F.ctl"` validated. A function whose body names a global quoted, or a callee with a blank before its argument list, and a `define` whose name is quoted or so parted, is now `unsupported` (`__ll_odd_global`): nurlc writes neither (none in its own IR's 4153 functions). A call that names a `.ctl` block and whose callee the reader cannot take is refused as well. The TV selftest refuses each spelling; the quoted ones validated before.
