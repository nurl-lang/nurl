# formal — a mechanized proof of NURL's memory model

> **Status: A1, A2 and A3 are proven** (`A1.memory_safe`, `A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`, `A3.claim_full`, `A3.claim_made_full` — Lean 4, no `sorry`, only Lean's
> standard axioms — `./check.sh`). Phase B: each library piece it
> names has a model of its raw code with the memory-safety theorems proven
> (B1–B9 and B11–B27 in `B/`: `Vec`, `String`, `rcbox`, `HashMap`, `Arc`, channels,
> the cycle collector's criterion, allocation sizes, `std/rc.nu`'s `Rc`,
> a caller's closure that panics part-way through a library move, where a
> payload sits in its block with the alignment its accesses claim, `Box`, `Cell`, `Deque`, the symbol table, `MappedFile`, `RwLocked`, `PFile`'s I/O loops, the terminal's foreign hand-offs, SHA-256, ChaCha20-Poly1305, AES-GCM, ML-KEM, RSA's Montgomery arithmetic, the TLS socket hand-offs and `RawHand`).
> That is those pieces, not the library: [`B/COVERAGE.md`](B/COVERAGE.md)
> (generated) lists, for every library file with raw code, the functions a
> model names and the ones none does, and the files with no model at all.
> The models follow the library code by inspection, and the runtime's C is
> phase D's. Phase C: an executable checker is proven sound end to end
> for A1 programs (C0–C4, `C.checked_program_safe`) and for A2 programs
> (C5–C11, `C.checked_program_safe2`: every statement form a function body
> holds (`exit` by obligations, `C/A2Exit.lean`), closure packages, destructor glue, whole programs) and for A3's
> claim (C12, `C.checked_claim_made_full`: spawned functions and globals
> decided, memory safety, race freedom and no leak on every interleaving);
> nurlc's core IR reaches the checker (`packages/nurl-cert/src/tolean.nu`,
> compared with `elabIR` over the corpus; a bundle with `Elab.lean` has the
> kernel-built term), and a
> program's own certificate (C13, `C/Cert.lean`, `packages/nurl-cert`)
> states `M.safe` and `M.leak` about its term as kernel-checked theorems,
> and `M.race` too for a program that spawns threads (C14, `C/Cert3.lean`),
> and `N.cap`, which of its functions a run can enter (C16, `C/Caps.lean`,
> `C/Caps3.lean`, on `A2/Reach.lean` and `A3/Reach.lean`: a program with the
> same functions at those indices has the same runs).
> Phase D is proven for the drop-path model and wired into the certificate
> pipeline (D2–D4, AGORA-1017): `D/Path.lean` proves a CFG drop, read, sink,
> borrowed-parameter and panic-journal checker, which makes one pass over a
> function's blocks and edges against witnessed invariants, sound for every
> path to a return (`D.checkCFGs_sound`) and every finite run
> (`D.checkCFGs_prefix_sound`), `D/Tie.lean` relates the path model's operations to
> A2's frame and scope-end semantics one operation at a time (`tie_dropSlot`,
> `tie_exit_scopes`, `tie_panic_journal`, `tie_frame_end_no_leak`; `D/TieReg.lean` the
> same through the extractor's register slots, lent blocks and journal, `D/Sim.lean` through
> the sweep that ends each A2 step; for a function a certificate's
> `drops_embedded` records, `D/EmbSim.lean` composes them with its graph for each
> run of its body that ends normally, `D.Tie.FnEmb.Holds.sim`, AGORA-1100), and `nurl-cert` extracts
> `Drops.lean` from LLVM IR in pure NURL and checks `Cert.drops_safe` in
> the Lean kernel (`decide +kernel`). Until a phase
> below is marked done, the part of the guarantee in
> [`docs/MEMORY.md` §6.2](../docs/MEMORY.md) it covers rests on the
> compiler's tests (§6.6), not on a proof; and until phase C, the proof is
> about the rules, not about nurlc's implementation of them.

The goal is the statement in [`CLAIM.md`](CLAIM.md): every program the
compiler accepts outside the bodies of `unsafe` functions is memory-safe
and leak-free, data races and the panic path included — proven as a
theorem about the ownership rules, with the compiler's verdicts tied to
that theorem.

* **Visual Blueprint (GitHub):** [`BLUEPRINT.md`](BLUEPRINT.md) — Mermaid proof architecture, theorem dependency graph, `Eff.kills` invalidation lattice, and module index.
* **Interactive Explorer (`nurl-lang.org`):** [`nurl-lang.org/docs/formal-verification`](https://nurl-lang.org/docs/formal-verification) — interactive step-by-step memory & borrow-checker simulator, clickable theorem/module dependency graph, soundness-hole corpus explorer, and full Lean 4 proof browser.

```mermaid
flowchart LR
  Check["Compile-Time Check<br/>ProgOK P ∧ StmtT P ∅ [] s Δ"] --> Init["Empty Store<br/>emptyMem nv (Inv)"]
  Init --> StepOk["Normal Steps<br/>Preservation + Progress"]
  Init --> StepPanic["Panic Unwinding<br/>panic_unwind + Covers"]
  StepOk --> Safe["A2.memory_safe<br/>¬ Stuck P m' s'"]
  StepOk --> LeakOk["A2.no_leak_end<br/>∀ i, m'.alloc i = false<br/>∀ k, m'.blk k = none"]
  StepPanic --> LeakPanic["A2.no_leak_panic<br/>∀ i, m'.alloc i = false<br/>∀ k, m'.blk k = none"]
```

## Phases

The first round proves the rules themselves (A1–A3). The trusted base and
the implementation (B–D) follow once the rules have stopped moving.

| Phase | Scope | Status |
|---|---|---|
| **A1** | Core calculus: owned values, moves and drop flags, borrows and views, a `Vec` that reallocates (§2.10), `inout`, `sink`. Single-threaded, no panics. Soundness: progress and preservation. | **done** |
| **A2** | A1 plus structs and their fields, enum and option payloads, closures and trait objects (packages: code on an environment, called through an interface) with captures by handle and by name, panics with unwinding and `recover`, the drop journal — and **leak freedom**. Generics add nothing to the memory model (a template is instantiated before it is checked). | **done** — see below for what A2 does not model yet |
| **A3** | A2 plus threads: `Send` / `Sync`, `Arc`, `Mutex`, `Locked`, `RwLocked` and its frozen read guards (`% Frozen`, `% NotSend`), `Atomic`, channels, library handles (`SendCheck`), closures and trait objects across threads, module globals (`make`), M:N fibers, foreign functions marked `sync`. Data-race freedom against the LLVM / C11 memory model. | **done** (`A3.claim_full`, `A3.claim_made_full`). A fiber is a thread of the model (the scheduler only picks which thread steps); a foreign function's `sync` is its author's claim, outside the proof (`CLAIM.md`). What each milestone leaves out (deadlock freedom, phase-D obligations on the runtime): [`A3/DESIGN.md`](A3/DESIGN.md), [`CLAIM.md`](CLAIM.md) |
| **B** | The standard library's `unsafe` base proven to meet the semantic types it is given: `Vec`, `String`, `HashMap`, `Rc` and the cycle collector, `Arc`, channels. | **B1–B9 and B11–B27 done** (`B/`, on a block heap with provenance: ids never reused, `realloc` always a fresh id). **B1 `Vec`** (`B/Vec.lean`): `vec_push` with `__vec_grow_to` / `__vec_place` / `alloc_grow_cap`, `vec_get`, the in-bounds store, `vec_pop`, `vec_insert` / `vec_remove` with their shift loops, `vec_truncate`, `vec_swap`, `vec_reserve`, `vec_append`, `vec_free`. Every operation on a represented `Vec` succeeds, touches only its live block, keeps the representation, and changes the buffer as A1's `push` / `pushRealloc` does (`B.push_refines`). A borrowed view (`cap < 0`) reads the owner's cells, and its push detaches without writing or freeing the owner's block (`B.vpush_ok`). `__vec_release_from` drops exactly the released elements, in order, whatever their destructors do to the `Vec` (`B.releaseFrom_ok`, Agora #709). **B2 `String`** (`B/String.lean`): the NUL discipline over `Vec u`, kept by `_string_seal` and `string_push_bytes` on both paths, with the source bytes arriving whole from a block never written or freed (`B.pushBytes_ok`); `string_data` reads inside the live block (`B.data_ok`). **B3 `rcbox`** (`B/Rc.lean`, behind `Shared` and every library handle): the count is the handles held; the last release drops the value once and frees the block (`B.rcRelease_ok`). **B4 `HashMap`** (`B/Map.lean`): every slot index below `cap`; a probe's found slot holds the key and its insert slot is empty or a tombstone, so `map_set` never writes over an entry; the load factor leaves an empty slot, so the probe always answers (`B.set_probe_answers`); `__map_grow` moves every entry once (`B.grow_ok`); `__map_release` drops every entry once with the map honest at each destructor (`B.release_ok`, Agora #659). **B5 `Arc`** (`B/Arc.lean`): the value is dropped at the last strong release, the block freed at the last handle of either kind, and an upgrade succeeds exactly while the value lives (`B.arcDrop_ok`, `B.upgrade_ok`). The counts one atomic instruction at a time, any number of threads interleaved (`B/ArcSteps.lean`, AGORA-1065): a release that reads the count as 1 and then the weak word as exactly 1 (its bit "a `Weak` was made, ever" clear) is the only holder (`B.arc_sole`); no instruction of any operation touches a freed block (`B.arc_step_live`); at most one drop, by the last strong owner (`B.arc_drop_once`), and at most one free, exactly when the last holder goes (`B.arc_freed_iff`); with no operation in flight the strong count and the number in the weak word (the bit aside) are what the one-step model says (`B.arc_quiescent`: agreement at quiescent states, not a step-by-step refinement); the same for `rcbox`'s release (`B.rc_sole`, `B.rc_step_live`). Without that bit two loads cannot say it, in either order: the release it replaced frees a block under a live `Weak` (`B.old_two_loads_free_under_a_weak`), and the other order under a live strong handle (`B.no_bit_two_loads_free_under_a_strong`). **B6 `Channel`** (`B/Channel.lean`): the queue under the lock: over any run, the values the sends accepted are, in order, the ones received and then the ones still queued (dropped with the channel), each once; a refused send hands its value back to be dropped (`B.conservation`). **B7 the cycle collector's criterion** (`B/Cycle.lean`): after trial deletion, a white block has no outside handle and every handle on it is a white block's, so freeing the white blocks together leaves no handle into them (`B.collect_safe`); and the criterion is exact: the white blocks are the candidates that no chain of handles reaches from an outside handle or from a non-candidate (`B.white_iff`), so garbage whose ancestors are all candidates is white (`B.garbage_white`). The release with the destructors running (`B/CycleRelease.lean`, AGORA-1064): the counts are the handles again, the collector holds each garbage block until every value is dropped and takes each value once, and the program's code interleaves freely (it reads, clones, stores a clone, takes or replaces a value, upgrades a `Weak`, panics): no access reads a dropped value (`B.cr_access_live`), a block a handle or a `Weak` names is allocated (`B.cr_handle_live`, `B.cr_weak_live`), nothing reaches zero under the release (`B.cr_pinned`), one free, exactly when no holder is left (`B.cr_freed_iff`), and every value is dropped once, in the slot or in its taker's hands (`B.cr_values`). The candidates are enough (`B/CycleRoots.lean`, AGORA-1080): on a model of the mutator with the root buffer (a new handle, a handle cloned, moved into or out of a value, the two drops with `Rc_drop`'s filing test: the payload type can form a cycle and the block is not `DEAD`, and collections of some or all roots), every block that a handle names but no outside handle reaches is reached from a filed root or from a release in progress (`B.CcStep.inv`, `B.CcRun.inv`). With no release in progress every garbage block is reached from a filed root (`B.garbage_filed`), a collection of the whole buffer finds all of it white (`B.collect_frees_garbage`), and after it no garbage is left, as at context end (`B.collect_leaves_none`, `B.run_collect_leaves_none`); a collection keeps every live block live and leaves no release in progress (`B.collect_keeps_live`, `B.collect_quiet`). That the runtime's C takes exactly these steps, and its walks, are not checked. **B8 sizes** (`B/Size.lean`): `alloc_size` and `alloc_count_add` either panic or give the true product or sum, in `i64` range: a size never wraps (`B.allocSize_ok`); a push's or an append's growth, which checks nothing, cannot wrap either, its count being of memory that exists (`B.growTo_bytes_fit`, AGORA-1081), and `vec_reserve`'s refinement is over the checked model, its A2 form panicking where a check refuses (`B.vec_reserve_refines`). **B9 `Rc`** (`B/StdRc.lean`, `std/rc.nu`): with its `Weak` handles and the `rc_take` / `rc_restore` check-out: every operation through a held handle succeeds or panics, never reaching a freed block or reading an empty slot; a read, store or take panics exactly while the value is out; the last strong release drops the value exactly when it is there, and frees the block exactly when no `Weak` is left (`B.rcDrop_ok`, agora #795); the last `Weak` frees a block no strong handle names (`B.rcWeakDrop_ok`). With the collector's buffer beside it (`B/StdRcBuf.lean`, AGORA-1080): a buffered block is freed only when no strong handle, no `Weak` and no buffer entry is left; during a collection the last strong drop leaves the block to the collector, which frees it when it takes the entry off its buffer (`B.rcDropC_ok`, `B.rcWeakDropC_ok`, `B.ccUnbuffer_ok`, and `B.rcTakeB_ok`, `B.rcRestoreB_ok`, `B.rcUpgradeB_ok` with the buffer untouched). The strong handles hold one of `weak` together, given up after the value's drop; step by step, with that drop in the middle and a `Weak` the value holds on its own block released inside it (`B/StdRcSteps.lean`, AGORA-1064): the block is allocated throughout (`B.src_drop_live`), freed at most once and the value dropped at most once (`B.src_free_once`, `B.src_drop_once`). A packed `Vec` (elements in its control block) detaches the same way, never `realloc`ing an interior pointer (`B.packedPush_ok`). **B11 a caller's closure that panics part-way** (`B/Callback.lean`, `B/BTree.lean`, AGORA-1063): the library routines that call a comparator, a hash or a clone of the caller's while they move elements are run against any closure, which may panic at any call under a `recover`; at every call the container holds each of its elements exactly once, and its counts are right: `sort_by`'s insertion sort (`B.CB.insSort_perm`) and its merge of an appended tail, whose journaled record gives the unmerged right part back to the slots it left (`B.CB.merge_perm`); `__map_grow` / `__set_grow`, which install the new buffers only once every entry is in (`B.CB.grow_safe`); `map_clone_with`, whose slot is marked occupied only once its key and value are written (`B.CB.clone_ok`); and `btree_remove`, whose fix-ups keep a node's entries (`B.BT.fixup_flat`) and whose predecessor or successor leaves its subtree, by a descent that calls nothing, before it takes the found entry's slot (`B.BT.btreeRemove_safe`). **B12 layout and alignment** (`B/Layout.lean`, AGORA-1066): the cell models above have no addresses, so this one gives them theirs: the value behind an `h`-word header is at the header rounded up to its alignment: an alignment of at most 8 is enough for it to be the fixed `8 * h` the library used to add, whatever the header (`B.Layout.payloadOff_small`; an `Arc`'s 16-byte header also puts a 16-aligned value at 16), and an alignment above the header's size moves it to that alignment (`B.Layout.payloadOff_fixed_wrong`); on the 16-aligned blocks every storage place has, an access claims its type's alignment up to 16 and 16 above that, and that claim holds for a block's value (`B.Layout.payload_aligned`), every element of a buffer (`B.Layout.elem_aligned`) and every field inside either (`B.Layout.field_aligned`); the packed `Vec` layout's elements 24 bytes in meet it exactly for an alignment of at most 8 (`B.Layout.packed_aligned`, `B.Layout.packed_misaligned`), the condition `mem_align_at_most` checks. **B13 `Box`** (`B/Box.lean`, `stdlib/core/box.nu`): one owner per block; a read, a replacement and a release through a held handle succeed on a live block (`B.boxGet_ok`, `B.boxReplace_ok`); `box_set` / `box_replace` hand out exactly the old value once; `box_into` / `Box_drop` hand out the value and free the block, which no remaining handle names, and the heap refuses any read, replacement or release of it afterwards (`B.boxInto_ok`, `B.boxInto_then`); `box_clone`'s copy has a block of its own (`B.boxClone_ok`). **B14 `Cell`** (`B/Cell.lean`, `stdlib/core/cell.nu`): a count block whose `RawBlock` names the bytes, shared by every copy of the handle. The count is the handles held, and no two count blocks share a byte block. A byte read, a byte write and a zero fill through a held handle succeed, touch only that handle's own live block, and touch nothing for an offset outside `[0, bytes)` (`B.cellRead_ok`, `B.cellWrite_ok`, `B.cellZeroFill_ok`). A share names the same bytes (`B.cellShare_ok`). The last handle's drop frees the count block and the bytes, which no remaining handle names, and the heap refuses any read, write, share or drop of them afterwards (`B.cellDrop_ok`, `B.cellDrop_then`). `cell_clone`'s copy has blocks of its own holding the same bytes (`B.cellClone_ok`). The model takes as given that a `RawBlock` of `n > 0` bytes is never null (`raw_block` aborts on out of memory). **B15 `Deque`** (`B/Deque.lean`, `stdlib/std/deque.nu`): the ring buffer as a refinement of a list, element `i` in slot `(head + i) % cap` of the live buffer. On a represented deque every operation succeeds and represents the list it means. `deque_push_back` / `deque_push_front` give `es ++ [x]` / `x :: es` and never write over a live element, since no two elements share a slot (`B.DQ.ring_inj`, `B.DQ.pushBack_ok`, `B.DQ.pushFront_ok`). `__dq_ensure` copies every element once, in order, into the fresh block and frees the old one after the last copy (`B.DQ.ensure_ok`). `deque_pop_front` / `deque_pop_back` / `deque_get` answer the list's head, last and `es[idx]?` (`B.DQ.popFront_ok`, `B.DQ.popBack_ok`, `B.DQ.get_ok`). `Deque_clone` stopped after any `k` copies, as a panic in an element's `_clone` stops it (AGORA-1083), is a deque of exactly those `k` duplicates in a block of its own (`B.DQ.clone_prefix`, `B.DQ.clone_ok`). The buffer's release leaves no step reaching it (`B.DQ.free_ok`). The elements' release (`__dq_release`, `deque_clear`) is not modelled. **B16 the symbol table** (`B/SymTab.lean`, `stdlib/core/symtab.nu`): hash chains threaded through parallel `names` / `types` / `prev` arrays and a bucket array, related slot by slot to the list of entries, with the hash any function. `nurl_sym_new` represents the empty list (`B.ST.new_ok`). `__sym_find`'s walk visits only entries of its bucket, each below the last, so it stops, and answers exactly the index of the entry with the key, or -1 (`B.ST.find_ok`, `B.ST.find_absent`); `nurl_sym_get` answers the bound value or none (`B.ST.get_found`, `B.ST.get_absent`). `nurl_sym_def` on a bound key replaces that entry's value, handing the old one out once and allocating nothing (`B.ST.def_replace`); on a new key it appends, through `__sym_grow` (each entry copied once, only the old arrays freed, `B.ST.grow_ok`) and `__sym_rehash` (every entry relinked, `B.ST.rehash_ok`), and represents the list with the entry added (`B.ST.def_insert`). `nurl_sym_free` hands every entry out once and frees each array and the header once (`B.ST.free_ok`). **B17 `MappedFile`** (`B/Mmap.lean`, `stdlib/std/mmap.nu`): a file's bytes behind B5's `Arc`, either a mapping the runtime made or the buffer of a `Vec` they were read into. Each held count block stores an impl whose bytes are the first `n` cells of a live block, a mapping of exactly `n > 0` bytes with no buffer beside it, or nothing when `n = 0`; that block is no count block, and no two count blocks release the same one. `__file_map`'s mapping, `__mf_of_vec` over a `Vec` moved in, and a share keep that invariant (`B.mfMap_ok`, `B.mfOfVec_ok`, `B.mfOfEmpty_ok`, `B.mfShare_ok`). A checked read of `mapped_bytes` through a held handle is a byte of a live block inside `[0, n)` and the bounds panic outside it (`B.mfRead_ok`). The drop that is not the last frees nothing. The last frees the impl's one block, unmapped or freed with its `Vec` but never both, and frees no block another handle reads (`B.mfDrop_ok`, `B.mfDrop_then`). **B18 `RwLocked`** (`B/RwLock.lean`, `stdlib/std/rwlock.nu`): the lock, the count block's owners and the last owner's work as one machine, its steps (lock, clone, unlock, release, destroy, free) interleaved across threads in any order, like `B/ArcSteps.lean`. A guard owns the block and gives its lock up before its owner. The invariant is inductive (`B.RwStep.inv`, `B.RwRun.init_inv`). A write guard at rest is the only guard, with no acquisition under way, so a write races with nothing (`B.rw_write_alone`). A read guard at rest sees no writer (`B.rw_read_shared`). Every unlock gives up a lock held (`B.rw_unlock_held`). While anything holds the block, the lock is not destroyed and the block not freed (`B.rw_access_live`, `B.rw_step_live`). The lock is destroyed unheld, once, and only then freed (`B.rw_destroy_unheld`, `B.rw_once`). A holder's second read guard, counted, and the panic of a holder asking to write are the runtime's C, phase D's. **B19 `PFile`'s I/O loops** (`B/PFile.lean`, `stdlib/std/pfile.nu`): `pfile_read_at`, `pfile_read_vec_at`, `pfile_read_vec_into` and `pfile_write_at` loop `nurl_pread` / `nurl_pwrite` through a raw data pointer. They are run against any kernel whose answer is at most the count asked, with any bytes. The read loop never stores outside `[base, base + n)`, which fits its buffer, and answers a count `got ≤ n` with every byte of `[base, base + got)` written and every other cell unchanged (`B.PF.rdLoop_ok`). So `pfile_read_at`'s count is within its slice and `pfile_read_vec_at`'s truncation succeeds (`B.PF.readAt_ok`, `B.PF.readVecAt_ok`). After `vec_reserve`'s room, `pfile_read_vec_into` never writes past the capacity, and its `vec_set_len` commits a length within it at which every cell below holds a byte, so no cell that was never written becomes an element (`B.PF.readVecInto_ok`). The write loop hands the kernel only ranges inside its slice, and stops (`B.PF.wrLoop_ok`), and so does `fs.nu`'s `__fd_write_all` over a whole `Vec` (`B.PF.fdWriteAll_ok`). The reads that call the kernel once and commit with `vec_set_len` meet the same (`B.PF.once_ok`): `file_read_chunk`, `tcp_read_chunk`, `tcp_read_into`, `udp_recv`, `udp_recv_from` and `__udp_recv_into_raw`. **B20 the terminal's foreign hand-offs** (`B/Term.lean`, `stdlib/std/term.nu`): for any bytes C stores, given the sizes the C interface promises (a `struct termios` of `nurl_native_sizeof`'s size, an 8-byte `struct winsize`, `read` answering at most the count asked). `term_raw_enable`'s `tcgetattr`, `cfmakeraw` and `tcsetattr` store and read only inside their two `sz`-byte buffers, and the state keeps `sz` written bytes (`B.TM.enable_ok`). `term_raw_disable` reads only written cells inside `saved` whatever length a callee left it (agora #159's length test), and restores on the state `enable` made (`B.TM.disable_ok`, `B.TM.enable_then_disable`). `__term_winsz`'s `ioctl` store fits its word and its answer is `-1` or a `u16` above 0 (`B.TM.winsz_ok`). `__term_getb`'s `read` store fits its byte (`B.TM.readByte_ok`). **B21 SHA-256's workspace** (`B/Sha256.lean`, `stdlib/std/hash_sha256.nu`): a stream keeps its state, a snapshot's state, the schedule, the 128-byte partial block and a snapshot's block in one 144-word `Vec`, reached by pointer arithmetic; a prepared HMAC key adds its midstates, the inner digest, HKDF's `T(i)` and the label head (244 words), and `hmac_sha256_pure` has a 120-word block of its own. Each region fits its block and no two overlap (`B.SHA.stream_layout`, `B.SHA.hmacKey_layout`, `B.SHA.hmacPure_layout`). From `blen < 64`, `__sha256_absorb` copies only into the first 64 bytes of the partial block and leaves `blen = (blen + n) % 64` (`B.SHA.absorb_ok`), and so does `__sha256_absorb_byte` (`B.SHA.absorbByte_ok`). `__sha256_finish_to`'s padding stays below its end of 64 or 128 bytes, inside the block's room, with the length after the `0x80` byte (`B.SHA.finish_ok`), and the same over the snapshot's block, which no other region the stream reads shares (`B.SHA.snapshot_ok`). `hmac_sha256_mac_in`'s test passes exactly the `at` whose 32 bytes are inside `out` (`B.SHA.macIn_range`). The compression function's arithmetic is not modelled. **B22 ChaCha20-Poly1305's raw ranges** (`B/ChaCha.lean`, `stdlib/std/chacha20poly1305.nu`): `__xor_scratch_at n` is 16-aligned and in `[n + 16, n + 31]` (`B.CC.scratchAt_ok`). `chacha20_xor_range`'s test passes exactly the ranges inside its input, and the keystream scratch fits the output's capacity apart from `[0, n)` (`B.CC.xorRange_guard`, `B.CC.xorRange_ok`). `__chacha20_xor_ptr`'s two-block and one-block passes access only below `n` (`B.CC.pairLoop_ok`, `B.CC.tailLoop_ok`). The in-place AEAD's 1728-byte workspace (keystream, one-time key, nonce, tag, Poly1305's tables and powers) and Poly1305's `st` are laid out without overlap, and `__pv_put_set` and `__poly_wide_key` index inside them (`B.CC.ws_layout`, `B.CC.st_layout`, `B.CC.putSet_ok`, `B.CC.powIdx_ok`). `chacha20poly1305_seal_in` and `chacha20poly1305_open_in` keep the workspace inside the room `vec_reserve` made and apart from the AAD, the data and the tag under check; the tag's append finds its room, so the buffer does not move under the pointer it copies from, and it writes apart from where it reads (`B.CC.sealIn_ok`, `B.CC.openIn_guard`, `B.CC.openIn_ok`). Under seal's length limit the block counter stays below `2^32`, never wrapping to the one-time key's block, and one byte more would (`B.CC.counter_ok`, `B.CC.counter_tight`). The cipher's and the MAC's arithmetic are not modelled. **B23 AES-GCM's raw ranges** (`B/Gcm.lean`, `stdlib/std/aes_gcm.nu`): `__gcm_core`'s 368-byte scratch holds the software path's cipher words, counter blocks, keystream, `E_K(J0)`, tag and GHASH state, or the hardware path's tag and tail keystream, and the in-place callers' nonce; each path's regions fit without overlap, and neither reaches the nonce (`B.GCM.sw_layout`, `B.GCM.hw_layout`). The software CTR pass touches only `[0, n)` and indexes inside its 64-byte keystream (`B.GCM.first_ok`, `B.GCM.batches_ok`). `aes_gcm_seal`'s tag append and `aes_gcm_seal_in`'s find their room, so the buffer does not move under the pointer they copy from, and write apart from where they read; `aes_gcm_open`'s and `aes_gcm_open_in`'s ranges lie inside their buffers, apart from the scratch (`B.GCM.seal_ok`, `B.GCM.open_ok`, `B.GCM.sealIn_ok`, `B.GCM.openIn_ok`). Under GCM's cap the data's counters stay below `2^32`, never wrapping to `J0`, whose block masks the tag; one byte more would (`B.GCM.counter_ok`, `B.GCM.counter_tight`). AES's and GHASH's arithmetic are not modelled. **B24 ML-KEM's raw indexing** (`B/Mlkem.lean`, `stdlib/std/mlkem.nu`): `__mlkem_ztab`'s stores land inside their layer's 128 of the table's 1152 cells, no two lanes of a layer on one cell, and every zeta it reads, the inverse layers' subtractions included, is below 128 (`B.MLK.ztab_ok`, `B.MLK.ztab_inj`, `B.MLK.ztabBm_ok`). `__rej_uniform` reads below `blen` and stores below `off + 256` (`B.MLK.rej_ok`). `__cbd` reads below `64 η` bytes and writes every one of the 256 coefficients and no other (`B.MLK.cbd2_ok`, `B.MLK.cbd2_onto`, `B.MLK.cbd3_ok`, `B.MLK.cbd3_onto`). `__enc_poly`'s stores fill `[base, base + 32 d)` exactly and its reads stay below `off + 256`, and `__dec_poly` reads only `[srcoff, srcoff + 32 d)` (`B.MLK.encPoly_ok`, `B.MLK.encPoly_cover`, `B.MLK.decPoly_ok`). So `__byte_encode`'s length covers only written bytes, and for a `d` it panics on it gives the room back first (`B.MLK.byteEncode_ok`). The transform's and the samplers' arithmetic are not modelled. **B25 RSA's Montgomery rows** (`B/RsaMont.lean`, `stdlib/std/rsa_mont.nu`): `__rm_mul_rows` zeroes `[0, n)` of its `2 n + 1`-limb scratch and `__rm_sqr_rows` `[0, n]` and `2 n - 1`; each row reads only limbs written before it, stores its carry word at a limb no earlier row's sum reached (and, squaring, never on `2 n - 1`), and after the rows `[0, 2 n)` is written, so the diagonal pass and `__rm_redc`, whose rows stay in `[0, 2 n)`, read only written limbs (`B.RM.mulRows_ok`, `B.RM.mulRows_done`, `B.RM.sqrRows_ok`, `B.RM.sqrRows_done`, `B.RM.redc_ok`). `__rm_mul_gen` indexes below `n`, reads only q digits already written, and writes a result limb over a digit no later column reads (`B.RM.mulGen_low`, `B.RM.mulGen_high`). The arithmetic is not modelled. **B26 TLS's socket hand-offs** (`B/Tls.lean`, `stdlib/std/tls.nu`), against any kernel that answers at most the count asked, as in B19: `_tls_sock_write` and `_tls_ktls_send` hand the kernel only ranges of their buffer and stop (`B.TLS.sockWrite_ok`); `_tls_sock_write2` hands `sendmsg` the rest of `head` with all of `body`, then the rest of `body`, every range inside its buffer, and stops (`B.TLS.wr2Step_ok`, `B.TLS.wr2_ok`), and so does `net.nu`'s `__tcp_write_pair_sync` (behind `tcp_write_all`, `tcp_write_all2`, `tcp_write_str`); `__tcp_write_pair_async`'s sends, a wait's repeat included, stay inside the same ranges (`B.TLS.wr2Step_ok`), its stopping being the reactor's timeout; `_tls_ktls_read_into`'s receive stays in the room `vec_reserve` made, its `vec_set_len` covers only written cells, and a control record's copy reads only the cells the receive wrote (`B.TLS.ktlsRead_ok`). **B27 a raw-pointer field handed over by a constant store** (`B/RawHand.lean`, AGORA-1153): under `--engine-rawwalk` a pointer read out of a struct's raw field ends at the struct's release; the engine accepts it past the release once a constant is stored into that field. Over an allocation map and a destructor that frees through the field alone: a null or no live block's address stored there leaves the read block allocated after the release (`B.RH.handover_ok`); storing the pointer back (`B.RH.storeBack_frees`), a join one path reaches without the store (`B.RH.oneArm_frees`), a destructor freeing through another field that aliases it (`B.RH.otherField_frees`) and a free between the read and the store (`B.RH.touched_frees`) each leave it freed, the conditions the engine checks (`rawf_handover_ok`, `rawf_can_hand`). That the engine reads the destructor's body rightly is the engine's, outside A2. Every part of B the README names is covered; the runtime's C (`nurl_vec_drop`, the collector's walks, the atomics and locks across threads) is phase D's |
| **C** | nurlc implements the rules: the compiler emits a certificate for each accepted program and a small verified checker validates it. | **C0 done** (`C/Check.lean`): the checker's first piece, executable functions over A1's calculus. `checkExpr` / `inferRhs` / `checkStmt` decide or compute `ExprT`, `RhsT` and `StmtT` for the straight-line statements (`skip`, `seq`, `letv`, `assign`, `push`, `free`, `frozen`), each proven sound, so a program they accept is memory-safe (`C.checked_memory_safe`); they run (`decide` accepts a push-then-free and refuses a view used after a realloc). **C1 done** (`C/Join.lean`): `ite` and `while`, with every context kept inside the program's variables (`Supported`), so a join is a comparison over that finite domain (`C.eq_of_agree`); `C.checkedS_memory_safe`. **C2 done** (`C/Sub.lean`): subsumption by certificate: a certificate (`Cert`) names the contexts each `sub` step used, as finite lists, and the checker decides `Weaker` (entry by entry, then `CtxWF`) over the domain (`C.weakerB_sound`, `C.checkedC_memory_safe`). **C3 done** (`C/Call.lean`): `CallT` decided (`C.callB_sound`). **C4 done** (`C/Prog.lean`): `FnOK` / `ProgOK` decided with one certificate per function, so for A1 the chain is complete: a program whose certificates the checker accepts never gets stuck (`C.checked_program_safe`). **C5** (`C/A2Expr.lean`): A2's `ExprT` decided (`C.checkExpr2_sound`), the first piece for A2. **C6** (`C/A2Rhs.lean`): A2's core right-hand sides (moves, copies, borrows, elements, views, `pop` / `remove`), with `NoPin` and `DtorSafe` decided over the finite domain (`C.inferRhs2_sound`). **C7** (`C/A2Stmt.lean`): A2's core statements (`skip`, `seq`, `letv`, `letcall`, `assign`, `unpair`, `ite`, `while`, `push`, `free`, `frozen`, `block`, `loop`) for any exits, `EndOK` decided (`C.checkStmt2_sound`). **C8** (`C/A2Data.lean`): struct and enum right-hand sides (`pair`, field and payload reads, `inl` / `inr`, `takel` / `taker`, `C.inferRhs2d_ok`). **C9** (`C/A2Call.lean`): A2's `CallT` decided, `NamesFree` and `CallDtorSafe` included (a call into through-changing code checked by its arguments' regions or, by route U, `CallThruOK`: `callThruOKB`, `C.callThruOKB_sound`, AGORA-1316), and `checkA2`: the statement checker with data forms and calls (`C.checkA2_sound`). **C10** (`C/A2Panic.lean`): `CtxWF` and `NameWF` decided over the domain, and `panic` in the checker: with the context unchanged, or, as an arm of an `ite`, into the other arm's context, its premises decided (`C.panicToB_sound`). **C5–C11 done for A2** (`C/A2*.lean`): `checkA2` decides A2's `StmtT` for every statement form a function body holds, `exit` included (`checkX`, `C/A2Exit.lean`: the exits carried as obligations on the exits context, discharged at the blocks they leave; a branch that ends in an exit takes the other branch's end, `exitToB`) (`catchR` is a run-time form only, out of the checker's domain; `sub` is used by the joins: C7w, `C/A2Weaker.lean`, decides A2's `Weaker` (`C.weaker2B_sound`) and joins an `ite` whose arms end apart, a binding moved on one path only, and a loop whose round ends weaker than it began, owners rotated by assignment, in a proposed context both ends are checked to weaken to), each side condition by a decider proven sound over the finite domain (`EndOK`, `KeepOut`, `ThruOKR`/`ThruOK`/`ThruV`, `HeldOK`, `DSelf`, `DropFnOK` with the glue destructors, `¬ ThruFn` by a checked-closed set); `fnOK2B` decides `FnOK`, `progOK2B` `ProgOK` and `ProgCodes` (closure packages' `CodeOK` included), and `C.checked_program_safe2` gives A2's memory safety for a program the checker accepts. **C12 done for A3** (`C/A3Prog.lean`): A3 types programs with A2's rules; `SpawnOK` (spawned functions as a list), `DeclsOK`, `ProgGlobs` and `globsAt` are decided, and `C.checked_claim_made_full` gives A3's claim in full for a checked program. **C7d** (`C/Dedup.lean`, AGORA-988): the checkers keep dependency lists free of duplicates. A push or a call drops the ones it makes by one `sub` step (`EntryWeaker.dedup2` / `dedup1`, with well-formedness decided), and reads the context once into a table over the domain. Re-pushing a slice no longer triples a list every round (`C/DedupWitness.lean`). The glue alternative of `DtorParamsOK` (an enum's or a closure's glue taking its `sink` parameter apart) is decided too (`glueSelfB`). **C7t** (AGORA-1075): a call is decided on the context's tree. `C.callB2T` asks `C.callB2` its verdict on the tree's own reads and builds the context after the call on the tree (`C.callPostT`, which is `A2.callPost`: `C.callPostT_get`); the duplicates a call makes are dropped at its result and its arguments only (`C.settleT`); and a right-hand side whose typing leaves the context as it is (a borrow, an element or a part lent, a view: `A2.RhsT.keeps_ctx`) keeps the tree. Before, each of them read the context back into a table over every variable of the function, and a function of N calls cost the kernel about N^2.4. A push and a change through a borrow build their context on the tree as well (AGORA-1078: `C.pushBT`, `C.editBB`, `C.editBVB`, with `C.pushArgT`); their checks walk the tree for the variable they are about and pass over a subtree whose root set lacks it (`C.allNaming`: `C.dtorSafeT`, `C.heldOKB`), and a kill that ends nothing leaves the tree as it stands (`C.killT`, which is `A2.kill`: `C.killT_get`). nurlc's core IR translated to A2 (`packages/nurl-cert/src/tolean.nu`; first a Python prototype, AGORA-975) and decided by this checker: every translated hole probe agrees with nurlc on safety but one (a move out of an `inout` parameter that is then assigned again, AGORA-1103, which the coverage run below names), and a construct the translation does not yet cover is reported, never guessed. **C13 done** (`C/Cert.lean`, AGORA-1019): the certificate of one program. `certOK2B` is the checker's whole verdict on a program and its entry, one boolean; `cert_safe`, `cert_leak_end` and `cert_leak_panic` give A2's `memory_safe`, `no_leak_end` and `no_leak_panic` for it. `packages/nurl-cert` (NURL; `nurl --certify`, `nurl verify`) writes a bundle whose `Claims.lean` states `M.safe` and `M.leak` about the program's own term, the verdict discharged by `decide +kernel` (the three standard axioms, checked by `#print axioms`); `docs/dev/CERTIFICATE.md` is the bundle's format. Every accepted program of `tools/ncore/certify/` is certified this way, every refused one gets no proved claim, and `verify` re-checks a bundle without nurlc (the tamper cases in `packages/nurl-cert/tests/nurl-cert_test.sh`). The translation was a trusted step then, and still is for a bundle without `Elab.lean` (the bundle's ledger says so; AGORA-1020). **C14 done** (`C/Cert3.lean`, AGORA-1020): a threaded program's certificate. `certOK3B` adds A3's conditions (the spawned functions, no module global) to `certOK2B`, and `cert3_safe`, `cert3_race` and `cert3_leak` give A3's claim on every interleaving from the entry. A closure literal takes the class its interface declares where it fits (`packClass`, `fitsB`), so a spawned closure is of class `send`. AGORA-1030: A2's `Expr.any` is a number the model does not track, any value (`Eval.any`). The translation writes every untracked number with it, so a certificate's model takes either arm of a condition on one (`C.ite_any_both`), and its claims cover every run whatever the program's numbers. AGORA-1029 (`C/Elab.lean`): `elabIR` builds the term from the core IR's words in the kernel (numbers, buffers and views, closures, structs and options, destructor frames, channels; `C.Elab.elabIR3` for threads; `docs/dev/CERTIFICATE.md` lists the subset, which holds every certify program), and the certificate of such a program also proves that its term is that one (`Cert.elab`), so nurl-cert's translator is not trusted for it: its ledger names the core IR's words and each encoding of it instead. **C15** (`C/Complete.lean`, `C/Complete3.lean`, AGORA-1015, AGORA-1035): a conditional certificate, for a program whose translation leaves functions out. Each such function is a stub with its real signature, callees and `hasThru`; `C.certOK2BA` and `C.certOK3BA` decide the rest, and `C.cert_safe_cond`, `C.cert3_safe_cond` and their leak and race twins give the claims for every completion of the program (`C.Completes`) whose assumed functions are well-typed (`C.AssumedOK`, one ledger row each; `C.Elab.elabIRCond`, `C.Elab.elabIR3Cond` build its term). |
| **D** | Code generation preserves the semantics: drop insertion, drop flags and the panic journal, by translation validation. | **D0–D4 done for the LLVM drop-path model (AGORA-1017).** **D0 / D0b / D0c / D0d / D1** run in pure NURL (`packages/nurl-cert/src/llvm_ir.nu`, `tv_core.nu`, `tv.nu`; `nurl-cert tv`, `nurl-cert tvir`, `tools/ncore/tv.sh`; no Python on the certification path): an LLVM IR reader, the core IR's binding, temporary and one-arm move protection, and a worklist over each function's blocks that computes the block invariants without enumerating paths (`joins_each_freeing_a_different_vec.nu`, 2^22 paths, in milliseconds) and fails closed: what it cannot read makes the function `unsupported`, with the reason. **D2** (`formal/D/Drops.lean`): single-path drop-flag model (`D.checkA`, `D.validated_safe`). **D3** (`formal/D/Path.lean`): the CFG model, D2's operations plus `lent`, `sink`, `dropForce`, `read`, `jpush`, `jforget` and `panicPt`, and `unreachable` blocks (`Block.isRet`); `D.checkCFG` checks the worklist's invariants in one pass over blocks and edges, and is proven sound for every path to a return (`D.checkCFG_sound`, `D.checkCFGs_sound`) and every finite run (`D.checkCFG_prefix_sound`, `D.checkCFGs_prefix_sound`). A block is stepped with its slots in a radix tree (AGORA-1082: `D.stepAbsT`, with the groups the slots carry as a bit set of each subtree, `D.grpsT`), which is the list's step (`D.stepBlockF_eq`; a block of fewer than 8 operations, or whose group numbers may pass 2^16, keeps the list, `D.stepBlockH`), so `D.checkCFGs` decides `D.checkCFG` (`D.checkCFGF_eq`) while a read or a write costs the kernel the slot number's bit length, where the list cost it the number of slots and an `off` of a group's last holder their square. An edge's subsumption keeps the pairing of the two states' groups as bit sets (AGORA-1098: `D.subAbsF`, `D.pairBits`), a pair one bit and the pairing's one-to-one test linear in its pairs, where the list cost it their square; it is `D.subAbs` (`D.subAbsF_eq`). **D4** (`formal/D/Tie.lean`): D3's operations related to A2's frame, scope-end and panic semantics, one operation at a time; for a function with an embedding record (`Cert.drops_embedded`) composed with its graph over every run of its body that ends normally, not one that panics (`D/EmbSim.lean`, `D.Tie.FnEmb.Holds.sim`, AGORA-1100, under the program's typing, an A2 invariant of the run and the relation at the start), and otherwise the correspondence between a graph and its A2 body is the extractor's, trusted (AGORA-1072) (`FrameRel`, `frees_eq_clearIds`, `tie_dropSlot`, `tie_letv_new`, `tie_letv_unowned`, `tie_letv_move`, `tie_free`, `tie_sink_handover`, `tie_sink_jop`, `tie_assign_new`, `tie_exit_scopes`, `tie_panic_journal`, `tie_panic_accepted`, `tie_frame_end_no_leak`). **Certificate and `B.bind`**: `nurl-cert certify` saves `Program.ll`, and `Drops.lean` when Lean proves `Cert.drops_safe` (`decide +kernel`) for the extracted functions; it records per function `binary` (`proved-path-model`, `validated` or `unsupported`) and `binary_reason`, per M claim `binary_status` and `effective_status`, and the `llvm-path-extractor` ledger row. `nurl.sh --certify` and `nurl-cert verify --binary` bind `Program.ll` to the object (`hashes.object`, `build: { cc, flags, nurlc_flags }`, every host). `tools/ncore/tv/selftest.sh` seeds codegen mistakes, each caught and each refusal refuted in the kernel too (`D.refutesPre_no_witness`, `D.refutesRet_no_witness`, `D.refutesKeep_sound`: `nurl-cert tv --refute-lean`, AGORA-1056), and checks every positive control in Lean's kernel when `lean` and the built `formal/` library are there (a standalone run without them skips that check and says so; CI requires it with `NURL_TV_REQUIRE_LEAN=1`). |
| **F** | The functional model (AGORA-1022): what a program computes, as a pure Lean model of each function, derived with a proof that it is the program's. | **F1 (the deep layer and the generated model) done for numbers, structs, options, texts and `Vec`s**: `F/Ops.lean` is the operator table of `docs/spec.md` §6.1 over `BitVec` (wrapping `+ - *`; checked `/ %` and shifts with their panics; signed and unsigned comparisons; conversions), each rule checked by `decide` on the cases §6.1 names; `F/Expr.lean` gives A2's expressions their values (`F.VExpr`), erased to the very `A2.Expr` the translator emits (`F.VExpr.erase`), and every number the evaluator computes is one A2's `Eval` allows (`F.VExpr.eval_sound`); `F/Eval.lean` is a total evaluator with fuel (`F.run`: a store, a panic with its reason and store, an exit, out of fuel, or stuck) for bindings of numbers, of structs and enums built from them, of texts and of `Vec`s of those (`F/Rhs.lean`: `F.VRhs`: built, read by field or index, matched, pushed and popped, a scope's end freeing what it owns, A2's own right-hand sides with a deterministic choice of A2's rule, `F.VRhs.eval_sound`; a fresh text from bytes, `F.VRhs.text`; a view of an owned text or `Vec`, `F.VRhs.view`, whose bytes are read through `F.dataOf`; a lent enum's payload, `F.VRhs.getl`; the length of a lent `Vec` through its handle, `F.nodeOf`), prints as events (`F.VStmt.outs`, `F/Out.lean`: `F.runO`, `F.runO_fst`), assignments, `if`, `while`, sequences, `panic`, blocks, loops and exits (the translator's `break`, `continue` and early `^`), and calls of the program's functions (`F.VProg`; a call unfolds as A2's does, `F.callStmtV_erase`; `in`, `sink` and `inout` parameters). **What the agreement proves, and what it does not**: a run the evaluator computes from a swept store whose only blocks are literals' static texts (`F.SInv`, `F.Good`; AGORA-1252: a literal bound as its static text, `F.VRhs.slit`, read through its block, `F.staticData`, and freed by the sweep A2 makes after every step, which the evaluator computes, `F.sweepS`, after the steps that drop a slot that may refer to a block, and only of what it referred to, `F.sweepL`, `F.sweepL_eq` (every other step keeps every block reached, `F.Swept`; a function's run leaves the blocks of the store it was given as they were, `F.Frame`), and which is A2's on these stores, `F.sweepS_eq_sweepD`, `F.sweepS_eq_sweep`) that ends in a store, a panic or an exit is a run of `A2.Steps` of the erased statement to the same store, the same panic (whose store A2 then sweeps) or the same exit (`F.run_agree`, `F.run_ok_steps`, `F.run_panic_steps`); a run that is out of fuel or stuck proves nothing, and the run is one of those A2 allows, not all of them. A checked operator (`/ %` and shifts) in a binding's or an assignment's right-hand side is covered: the erasure puts its panic point before the statement (`F.guard`), so the model gives that statement's value or its panic. A checked operator in an `if` or `while` condition is not: `F.run` is stuck there (`F.VExpr.checks`), so the model gives neither a result nor a panic for that term; so is a print whose operand panics. So A2's theorems hold of the evaluator's runs, their statements unchanged (`F.run_no_leak`, `F.run_panic_no_leak`). A2 itself is not untouched: this branch changed its vector and text rules for F (AGORA-1117: a fresh `Vec` holds any list of numbers, `A2.NewEls`, and a static text holds its bytes), and A2's theorems were proved again over the new rules; F reuses those theorems, it does not restate them. `F/Test.lean` runs the evaluator in the kernel, each mutation with the value it computes. Generated per program by `nurl-cert` and checked by Lean's kernel (`tools/ncore/fmodel.sh`, with a mutation selftest and a run of each proved model against the program's binary): the certificate translator's own term in a values mode, `VP`, with `vp_erase` (`F.VProg.erase` of `VP` is the certificate's `P`); a readable `Model.<f>` per function and `model_main_eq`, the main run's result and output; `model_<f>_eq` for each other function whose parameters and result are numbers, for every argument (`F/Call.lean`: `F.EndsAs`, `F.FnRel`, `F.Frame`; `F/Loop.lean`: `F.loop_agree`, `F.Step`; recursion by induction on the fuel); and `main_defined`, the first F.defined (main's one run ends, and not with a panic). `nurl-cert certify --model` states the claim F.model in a bundle (Model.core, the values core IR, and Model.lean), and `nurl-cert verify` makes Model.lean again from Model.core and proves it again (docs/dev/CERTIFICATE.md §1c). Next: an index read or a view through a borrowed `Vec`, and a lent `Vec` that is nested in another value or held in a shared block (`F.nodeOf` finds one held at the top of an owned binding only); a checked operator in a condition; closures and trait objects, destructors, `recover` and threads in the evaluator (stuck there today, never guessing); F.defined's list of panic points and a proof per point for every argument. Floats are `not-claimed`. |

## Layout

```
formal/
  README.md        this file
  BLUEPRINT.md     visual architecture, Mermaid theorem/module graphs, and Eff.kills lattice;
                   its counts, A2 module graph and index, and crown theorems are
                   generated (node webdocs/scripts/gen-formal-data.mjs; CI checks)
  CLAIM.md         the theorem in words, its scope per phase, and the trusted base
  RULES.md         every ownership rule of docs/MEMORY.md → its formal rule and status
  corpus/map.tsv   generated, not committed (tools/fuzz/holes/map.sh, run by build.sh):
                   every hole probe → the formal rule that rejects it, or its phase,
                   and nurlc's verdict (rejected, or compiles and runs clean
                   under ASan/LSan: `tools/fuzz/holes/check.sh` finds 0 holes)
  rules/t<N>.md    RULES.md's change rows, one file per change (an ownership PR adds
                   its file, never a row of the table); tools/formal_rules.py writes
                   the table from them at release (rules/README.md)
  C.lean, C/       phase C: the verified checker (C0–C4: A1, C5–C11: A2, C12: A3, end to end;
                   C13: a program's certificate claims, C/Cert.lean;
                   C14: a threaded program's, C/Cert3.lean;
                   C15: a conditional certificate, a program with assumed functions,
                   C/Complete.lean, C/Complete3.lean;
                   C16: which functions a program's runs can enter, N.cap, C/Caps.lean,
                   C/Caps3.lean, on A2/Reach.lean and A3/Reach.lean)
  B.lean, B/       phase B: the unsafe base against the rules' types (B1: `Vec`, B2: `String`, B3: `rcbox`, B4: `HashMap`, B5: `Arc`, B6: `Channel`, B7: cycle collection, B8: sizes, B9: `Rc`, B10: the library-boundary summary table `B/Summaries.lean` + generated `B/SUMMARIES.md`: the rows that hold a refinement to the A2 step (`proved`, `B.Refines`, `B/Sim.lean`) (among them the runtime's text primitives `nurl_str_len`, `nurl_str_cat`, `nurl_str_cat3`, `nurl_str_cat4`, `nurl_strdup` over libc's `strlen`/`memcpy`: `B/StrRt.lean`; its comparisons `nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends`, `nurl_str_find` over `strcmp`/`strncmp`/`memcmp`/`strstr`: `B/StrCmp.lean`; AGORA-1164; the printers `nurl_print`, `nurl_println`, `nurl_eprint`, `nurl_eprintln`, their `_int` forms and `nurl_str_int`: `B/RtOut.lean`, AGORA-1169; `nurl_str_to_int`, NURL since AGORA-1170: `B/StrToInt.lean`) and the `assumed` ones (the host's canvas and audio calls, foreign functions of numbers alone: AGORA-1187, AGORA-1307), counted in `B/SUMMARIES.md`; AGORA-1072; B11: a caller's closure that panics part-way, `B/Callback.lean` and `B/BTree.lean`; B12: payload offsets and access alignment, `B/Layout.lean`)
  D.lean, D/       phase D: LLVM drop-path validation (D2: `D/Drops.lean` single-path model; D3: `D/Path.lean` CFG + panic-journal + read/sink/borrow checker `D.checkCFGs_sound`; D4: `D/Tie.lean` per-operation lemmas relating the path model to A2's frame/scope-end/panic semantics)
  F.lean, F/       the functional model (AGORA-1022): the operator table (`F/Ops.lean`), value
                   expressions over A2's store (`F/Expr.lean`), structs and options
                   (`F/Rhs.lean`), the evaluator and its agreement
                   with A2's steps (`F/Eval.lean`, `F/Safe.lean`), prints (`F/Out.lean`),
                   loops and calls for every argument (`F/Loop.lean`, `F/Call.lean`), what a
                   generated model rests on (`F/Model.lean`), the evaluator run (`F/Test.lean`)
  check.sh         builds the proof and checks it is complete: the kernel replays every
                   declaration, and the gate asks Lean which axioms the proof rests on
  Check.lean, Gate.lean   the gate: every constant of the seven libraries and everything it
                   reaches rests on Lean's three standard axioms (no hand-kept list)
  gate_tests/      scratch libraries the gate must refuse (run.sh, run by check.sh)
  lean-toolchain, lakefile.toml, A1.lean, A2.lean, A3.lean
  A1/              the A1 proof (Lean 4, core library only)
  A2/              the A2 proof, same layout, plus the modules below
  A3/              the A3 proof (threads and data-race freedom: `A3.claim_full`, `A3.claim_made_full`; `DESIGN.md`)
```

Every file is a Lean module (AGORA-1043): it starts `module`, imports with
`public import`, and puts its declarations in an `@[expose] public
section`, so a definition keeps its body for the kernel and nothing is
hidden. A module can only import modules, so a new file starts the same
way. A certificate's Lean check is a module too, and loads formal/'s
definitions and theorem statements but not their proofs (each is checked
when formal/ builds); a file that is not a module, such as `Check.lean`,
loads everything.

**The gate** (`check.sh`, AGORA-1070). "No `sorry`, no new axiom" is checked
by Lean, not by reading text. After the build, `leanchecker` replays every
declaration of every module through the kernel, so nothing is in the
environment that the kernel did not check (a declaration added with the
kernel's check switched off rests on no axiom, and only a replay finds it).
Then `Check.lean`'s `#formal_gate A1 A2 A3 B C D F` (`Gate.lean`) walks the
environment: every constant of the seven libraries, and everything it reaches,
must rest on `propext`, `Classical.choice` and `Quot.sound` only, or the
command fails and names the constants. An admitted step, a `native_decide`
and an axiom of the proof's own are all axioms there, whatever their names
and however Lean would print them. The walk starts from every declaration
each module stored: Lean keeps one body of two theorems with one name and
one statement, and the other is read too. The gate also fails if a source
file of the libraries is imported by nothing, if a module of the proof
imports anything but the proof, or if a declaration of the proof is
`unsafe`, `partial` or `opaque` (the replay skips those; the compiler's own
`_unsafe_rec` twin of a recursive definition, which no theorem can name, is
not the proof's). There is no list of theorems to keep: a
theorem is checked because it is in the environment. `check.sh` keeps a word
list over the sources as a second opinion, and runs the gate's own tests
(`gate_tests/`): scratch libraries with a `native_decide`, an axiom whose
printed list Lean breaks over several lines, a `sorry`, an unimported file, a
foreign import and an unchecked declaration, each of which must be refused.

What these documents say of the proof is part of the gate
(`#formal_docs`, in `Check.lean`): every name cited here, in `CLAIM.md`,
`RULES.md`, `BLUEPRINT.md` and the change rows (`rules/`) with its library's
prefix, such as `A2.memory_safe`, is a constant, a namespace or a module of
the proof, and every paragraph of a `lean` code block is text of the
sources, white space aside. A theorem renamed, or a definition that gained
an argument, fails the gate until the documents follow. A name written
without its library (`touch_seen`) is not checked; write the prefix where
the citation matters. A pattern (`A2.no_leak_*`) or a path is skipped, and
a block that is not the sources' text is not a `lean` block.

### A1 — the modules

| Module | Contents |
|---|---|
| `Syntax` | types, effects (`Eff`: none ≤ realloc ≤ drop ≤ replace) and what each ends (`Eff.kills`), statements, functions and their summaries |
| `Semantics` | the store (owned trees, borrowed handles `href`, views), every step, the call (`callStmt`: parameters bound, the body renamed apart and run in their scopes); a step that would touch freed or out-of-bounds memory has no rule, so it is *stuck* |
| `Typing` | flow-sensitive contexts: each binding's mode, liveness, what it borrows from (`path`) and what its value holds (`held`); `kill` ends what an effect on a root ends; the call checked against the callee's summary (`CallT`); `FnOK` checks a body against its summary |
| `Invariant` | what a well-typed configuration guarantees of memory (`MInv`, `Inv`) |
| `Basic`, `Ctx`, `Stability`, `Heap`, `Values`, `Frame`, `Rhs`, `Steps`, `TypingFacts`, `Wf` | the invariant through each kind of step |
| `Preservation`, `Progress` | the two halves of soundness, every rule |
| `Rename` | a callee's body, typed once against its own view of its parameters, is typed where a call places it |
| `Call`, `Bind`, `CallMem`, `CallInv` | the call step: typing of the expansion, the store after binding the parameters, the invariant |
| `Soundness` | `soundness`, `memory_safe` |

The theorem, `A1.memory_safe`: for a program whose functions all check
against their summaries (`ProgOK`), a source statement well-typed in the
empty context, run from the empty store, never reaches a stuck
configuration — every reachable one has finished or can step (a failed
bounds check steps to a panic, a safe stop).

### A2 — what it adds

The same modules under `A2/`, extended, and:

| Module | Contents |
|---|---|
| `Syntax`, `Semantics`, `Typing` | structs as pairs and enums as sums with field-precise paths (`projE`, `compE`); packages (`Val.pkg`: code, an environment it owns, the captures it holds by name) for closures and trait objects, built by `pack` (`CapsOK`) and called through an interface (`callc`, `Implements`); panics unwind to the nearest `recover` (`catchR`, `letrec`) through the drop journal |
| `Panic`, `Leak` | the panic path keeps the invariant; `no_leak_end`: when a program ends, normally or by panic, nothing it allocated is still live |
| `StepFrame`, `NameWf` | the invariant through the frames a panic unwinds; what contexts hold by name stays valid |
| `Closure` | a call through a package, opened: the environment bound as a borrowed parameter, the captures as `inout` arguments of their own; the context after the opened call says no less than after the call through the package |
| `Codes` | packages name code of their signature, through every step |
| `SrcKeep` | source typing keeps every binding with its mode and type, and an anchored borrowed parameter with its entry (`StmtT.ctxRel`): what a destructor's frame needs of its body, so `letd` takes no premise for it (`srcCase`) |
| `CAPTURES_DESIGN.md` | by-name captures: the rules a closure that changes a binding is under, and why each is what the renaming lemma needs |
| `SweepD`, `Settle` | Agora #610: the marking sweep (an unreached `Arc` of a destructor value, or (Agora #755) of a drained `Vec` of them, marked `dead`, its payload a root) keeps the invariant; Agora #831: a block cut off from the roots together with the blocks that still refer to it (`CutOff`: none reached from the roots, an orphan to be's payload included) is a top orphan and marked (`CutOff.top`, `sweepBlkD_marks`, `Mem.sweepD_marks_cut`); the same thread's reaps after it (`Settle`, part of every step of `Steps`) can always be taken and end |
| `DynCell` | values owned or not per call, as the calculus has them: an owner cell the caller provides (an `inout` option the callee fills when the value is fresh) and a borrow of its payload or of the argument; the per-call function checked against its summary (`pick_ok`) and a caller run safe and leak-free by the crown theorems (`main_safe`, `main_no_leak`) |
| `DYN_DESIGN.md` | why the owner cell, how it corresponds to nurlc's ownership bit, and what phase C / D must show of it |
| `RemoveLoopWitness` | AGORA-889: `vec_remove b i` of a number through a `vec_at` borrow at a general index, as a `while` loop of element sets one place down and the truncation, typed for every index `i` (the loop's body keeps its context, `LoopCtx`, `step_typed`), with memory_safe and no_leak_end applied (`main_safe i`, `main_no_leak i`). A witness program, not a rule |
| `TakeB` | AGORA-889: an element that owns memory moved out through a borrow (`Stmt.takeB`, `editSet`'s reverse): the owner's tree loses it in place (`HeapOK.editTake`, `MInv.editB_take`, typed as `editB`'s truncation), the new owner takes it (`takeB_outOwn`, `covers_takeB`; `takeB_pres` in `Preservation`). AGORA-897: the same for an element type that holds views (`StmtT.takeBV`: `MInv.editBV_take`, typed as `editBV`'s truncation; the element's views stay valid, `takeB_viewsOK`, `takeBV_out`; `takeBV_pres`). A rule of the calculus |
| `TakeBWitness` | AGORA-889: a String popped and one removed through a `vec_at` borrow of a `Vec` of `Vec`s of Strings, both kept and read (`Stmt.takeB`), typed and run safe and leak-free (`main_typed`, `main_safe`, `main_no_leak`). A witness program |
| `TakeBDWitness` | AGORA-900: a destructor value popped through a `vec_at` borrow of a `letd` `Vec` of `Vec`s of them and handed to its own `letd` first thing (`StmtT.takeB`, the typing's guarantee `A2.Dtor.takeB_typed`), typed on `DtorWitness`'s program and run safe and leak-free (`main12_typed`, `main12_safe`, `main12_no_leak`). A witness program |
| `TakeBVWitness` | AGORA-897: two views of a String's buffer, one popped and one removed through a `vec_at` borrow of a `Vec` of `Vec`s of views, both kept and read through their views (`StmtT.takeBV`), typed and run safe and leak-free (`main_typed`, `main_safe`, `main_no_leak`); AGORA-898: a closure whose environment is a view moved out the same way (`main2_typed`, `main2_safe`, `main2_no_leak`). A witness program |
| `PopWitness` | AGORA-888: a pop and a remove through a borrow, read as the steps the calculus has: the truncation to the last index (`Expr.dec`, a saturating decrement), the number read before it, and element sets one place down for a remove; through a `vec_at` borrow of a `Vec` of `Vec`s and through a cursor (an element `Vec` dropped), typed and run safe and leak-free (`main_safe`, `main_no_leak`) |
| `HandOver` | AGORA-885: nurlc's by-name hand-over of an owner's old value to the binding that reads it (`= o other`, then `= other …`), as an encoding: the reader is an owner cell and a borrow, and the hand-over a `take` into the cell. Straight-line (`main_safe`, `main_no_leak`) and decided at run time by a flag, nurlc's buffer test (`mainJ_safe c`, `mainJ_no_leak c`, for every value `c` of the condition). Two witness programs; no general translation yet |
| `HANDOVER_DESIGN.md` | the encoding against nurlc's drop flags and borrower list, what phase C / D must show of it, and the hand-overs it leaves out |
| `TakeWitness` | Agora #826: a take out of an `inout .replace` place (`RhsT.take`: the `Vec` moves out, the place keeps a fresh empty one and stays live), nurlc's hand-over of an `inout` handle parameter: the callee checked against its summary (`g_ok`), and a caller that reads its argument after the call run safe and leak-free (`main_safe`, `main_no_leak`) |
| `TAKE_DESIGN.md` | the take's step and typing, why its `Vec`'s elements hold no view, and how each part of the proof covers it |
| `THRU_LIFT_DESIGN.md` | why a through-changing callee called with an argument holding views was not typed (AGORA-932): the coarse lift, the kinds that do not compose, the provenance a move erases, and what typing it would take. Route U types such a call where the argument views memory the callee changes only inside its elements (`CallThruOK`, AGORA-937 B4; `THRU_STAGE3_DESIGN.md`) |
| `ExitWitness` | Agora #871, the early exits: a `break` out of a `while T` from inside a scope whose owned `Vec` the exit drops (`mainB_typed`, `breakB_steps`, `mainB_safe`, `mainB_no_leak`); a `continue`-shaped exit of a loop body's block, the loop left from its head (`mainC_safe`, `mainC_no_leak`); and a `^` from inside a scope of a callee, checked against its summary (`gR_ok`, `returnR_steps`), with its caller run safe and leak-free (`mainR_safe`, `mainR_no_leak`) |
| `GiveWitness` | AGORA-1058, an exit through an element's frame: for any store, a block left by an `exit` taken while element `n` of `v` is handed over to `x` ends with the element back in `v` at index `n`, `x` unbound and nothing freed (`exit_gives_back`: `Step.blockExit` leaves the frame, `Step.giveSkip` runs the give-back, the scope's end drops nothing) |
| `Count` | the count of a block's shares (AGORA-1077, item 1): `Mem.count m k`, the shares of block `k` the store counts in its owned slots' trees and its blocks' payloads (a lent share in a borrowed slot is not counted, as the runtime's borrow is not); a count above zero names a block of the store (`MInv.count_blk`, from `MInv.counted_blk`); a block reached through counted shares from an owned slot (`SReached`) has a count above zero (`MInv.count_pos`), so where every block is so reached, `dead` or `static`, a block is in the store exactly when its count is above zero or it is one of those (`MInv.count_iff`). That every block the sweep keeps is so reached is not proven: the sweep follows handles and views too, and A2 keeps a view stored in a tree valid through a share of its owner after an edit drops that share, a view nurlc ends (`A2/COUNT_DESIGN.md`) |
| `Layout` | Agora #879: a tree's addresses are its nodes' control blocks and buffers (`ctls_datas_perm`), and the control block of a node of any tree the store owns, a slot's or a block's payload, is not the buffer of a node of any tree it owns (`ctl_ne_data`, from `HeapOK` and `BlkOwn`): the fact nurlc's `nurl vec ctl` / `nurl vec elem` TBAA tags assert |

The theorems, `A2.memory_safe`, `A2.soundness`, `A2.no_leak_end` and
`A2.no_leak_panic` (`check.sh`'s gate checks the axioms of each, as of every constant of the proof).

An `inout` parameter may have any owning type — a `Vec`, a struct, an
enum, a closure (`paramOK`, `FnOK`) — and a field of a struct is replaced
in place: the struct is taken apart (`unpair`, which takes an `inout`
struct its bound lets the callee replace, as well as an owner) and
assigned again, so the replacement ends every borrow of the struct, not
only of the field — conservative, as the calculus is elsewhere. A summary
pair on an `inout` parameter with no handle of its own (a struct, an
enum, a closure) names a kind inside it (`kindFits`: `derive` makes a
handle dependency on such a root a view). These are where the 0.75.0
holes h295 (a parameter's copy passed `inout` to a function replacing one
of its fields: a copy is a borrow, never an `inout` argument,
`paramOK_inout`) and h297 (a closure replaced through an `inout`
parameter: `assign` to an `inout .replace` closure, whose slot is the
caller's) sit.

Values owned or not per call need no rule of their own. A result lent on
one path and fresh on another is, in the calculus, an owner cell and a
borrow. `DynCell` types it for a direct call. A call through a package,
which is how a trait method's result comes back, takes the cell as one
more `inout` argument the same way. A raw string that may be fresh is
the same shape over a `Vec` of bytes. That nurlc's ownership bit behaves
as the cell does is phase C / D (`A2/DYN_DESIGN.md`).

An owner's old value handed over to the binding that reads it by name
(`= o other`, then `= other …`) is the same encoding (`HandOver`, AGORA-885).
The reader is an owner cell and a borrow, and the hand-over is a `take` of
the old value into the cell (`A2/HANDOVER_DESIGN.md`).

What A2 does not model yet, each a planned refinement of the calculus
rather than a gap in what it proves:

- of the changes of elements through a borrow (`StmtT.editB`, Agora
  #295): those whose elements hold views (a pop or a remove through a
  borrow whose element is dropped, or is a number, is a truncation and
  element sets, `A2/PopWitness.lean`, AGORA-888; one whose element owns
  memory and is kept is `Stmt.takeB`, AGORA-889, also when its type
  holds views, AGORA-897), and the extra keeps nurlc allows beside such a
  change (two parts of one value, a whole copy beside a field viewer;
  `CLAIM.md`). A plain parameter its callee changes and a whole-handle
  copy read as `inout` and as the owner (`RULES.md`, phase C);
- a destructor run wherever a value of its type is dropped (a field, an
  element, a `sink` parameter at its callee's end, the old value of an
  `=`), not only at the end of the binding `letd` made (A2-drop.3, Agora
  #253; `CLAIM.md`, Destructors);
- `Rc` and its cycle collector, which are the standard library's `unsafe`
  base (phase B);

Leaving early (Agora #871) is in the calculus. A block (`Stmt.block`) is
what an `exit n` leaves: it jumps out of `n + 1` blocks in one step
(`ExitAt`, `Step.blockExit`), and every scope it leaves ends on the way,
its drops and destructors run as at the scope's own end. A `break` is an
`exit` of the block around its loop, a `continue` of the block around
the loop's body, and a `^` sets the result slot and exits the block that
is the function's body. `while T` is `Stmt.loop`, left only by its
exits. Typing carries the exits a statement may take (`StmtT`'s `Exits`
index): an `exit` is typed where every scope it leaves can end
(`Exits.under`, `Exits.underD`), and the block's end, its body's end,
says no more than the context each exit leaves from (`Exits.blk`,
`Weaker`). So a block's end is a join of its exits' states
and its body's, and a `while T`'s of its exits' only, as nurlc's
`bck_loop` has it (Agora #413, #453).

An element's hand-over takes exits too (AGORA-1058). A loop that changes
its element hands each one over (`withElem`): the element moves out to the
round's binding and back at its index after it. nurlc's element never
leaves its slot, so a `break`, a `continue` or an early `^` out of the
round leaves it in the container. The calculus gives it back on the way
out: the round runs in the element's frame (`Stmt.give`, inside the
binding's scope), an exit through the frame leaves it (`ExitAt.give`), and
its end puts the element back (`Step.giveSkip`, an `insert`) before the
scope ends. The body is typed at exits that give the element back first
(`Exits.give`: the push's premises where the exit is taken, as at the
body's end), so an exit taken after the element was moved away is refused
(`A2/GiveWitness.lean`: `exit_gives_back`; `C/GiveWitness.lean`).

The other frames that are not scopes take no exits: a `recover`
(`catchR`), a borrow's or a freeze's frame (`rbind`, `frozen`) and a
lock's check-out (`withLock`, `scopeL`) are typed with `Exits.none`. In
NURL source there is no exit that could cross one: each holds a call
(`recover f`, `locked_update a f`), or, at run time, a callee's body,
whose own exits are its body block's. The one way source put a jump across a call
frame was a `break` or `continue` in a closure literal written inside a
loop; nurlc emitted a branch to the enclosing function's loop label and
clang refused the module. nurlc now refuses it with a diagnostic, so its
rule is the calculus's (Agora #871, `compiler/tests/diag_break_in_closure_body.nu`).
nurlc's exits end the scopes they leave as `Step.blockExit` does,
innermost first, each destructor once
(`compiler/tests/exits_drop_each_scope_once.nu`). That nurlc's rules for
the exits agree with these in full is part of phase C.

### A3 — threads and data-race freedom

`A3/` imports A2 and runs its own step on each thread: a thread's view of
the configuration is the shared address space (`alloc`, `nid`, `blk`, `gl`) with the
thread's bindings. No A2 rule is copied.

| Module | Contents |
|---|---|
| `Defs` | configurations, a thread's view and its step (`TStep`), `spawn`, what a step touches (`Touch`), a race, and the claims (`MemorySafe`, `RaceFree`, `NoLeak`, `Claim`; `CellAdequate`, `ClaimFull`, the stated claim) |
| `Frame`, `Rel` | parts of the address space (`Split`, `minus`, `union`), owned addresses (`OwnedId`, `Avoids`), and `GhostRel`: equal but for the store a `recover` frame remembers |
| `Fresh`, `BorFree`, `Owned`, `Keep` | what one step does to the address space: it allocates only fresh addresses; borrowed slots hold no address; owned trees hold only owned or fresh addresses; another part is left as it was |
| `Restrict`, `Lift` | the frame lemmas: a step on the shared address space is a step on the thread's own part (`Step.restrict`), and back (`Step.lift`) |
| `Nid`, `Ghost`, `Thread` | A2's per-thread facts (`ThreadOK`) survive a later `nid` and a remembered store with more addresses live; A2's preservation, progress and no-leak as facts of one thread on its part |
| `Touch` | every address a thread's next step touches is in one of its own trees, or is a payload address its values reach, which it only reads (`A3.touch_seen`; a `sat` through a live view by its typing) |
| `Adequacy` | the footprint is the step's, for the address map (AGORA-1071): a step reads `alloc` only where `Touch` says, at fresh addresses and in the lock blocks' payloads (`A3.Step.adequate`: change it anywhere else and the step is still a step, to the same outcome), and changes it only in its write footprint or at fresh addresses (`A3.Step.writes`). Reads of a block's payload are `PayRead`'s |
| `NodeWrite` | the write flag where no bit of the address map changes (AGORA-1077): a step that leaves a node whose cells (its length, its buffer's address, what the buffer holds, an element's `Vec` by its address) no node at its control block had is a write of that control block and of its buffer, or allocates them (`A3.Step.node_writes`, from `A3.Step.cells`; a lock block's payload, the runtime mutex's, stays outside) |
| `PayRead` | what a step reads of a frozen payload, an `arc` block's or a literal's (AGORA-1077): change a block's payload, and every share's copy of it, keeping its addresses, and a step whose block footprint (`A3.BTouch`: `arc_get`, a `Vec` or a view's element found through a borrow into a payload, a global's read, the crossing checks, a lock scope's give-back) does not hold the block is still a step, to the same outcome (`A3.Step.rep`). No step writes such a payload while its block lives |
| `Config`, `Pres`, `SpawnPres`, `Assemble` | the configuration invariant (`CInv`: disjoint parts, A2's facts on each), its start, and that every step keeps it; `RaceFree` and `NoLeak` from it |
| `SpawnOld`, `SpawnNew` | a spawn: the spawner's side is the A2 run of `letv x (.var a) .skip; …; letv x 0 k` (the moved trees leave its part), and the new thread runs the body with its parameters' trees as its part |
| `Cell` | A3.5: confinement of library handles (`CellInv`: no two threads hold a share of one cell), kept by every step and by a spawn through `SendCheck`; no `CellRace` |
| `Make` | A3.6: the make phase (each global's `make` before `main`, `Made`, `make_ok`) and `A3.claim_made`: the claim from the program's global declarations, `GlobsOK` derived |
| `Claim` | `A3.claim : A3.Claim` (memory-safe, race-free, leak-free) |
| `LockDtorWitness` | Agora #755, `Locked D`: the check-out of a destructor payload gives it back at its end and on a panic (`scopeL_end_gives_back`, `scopeL_panic_gives_back`; Agora #805, for a typed frame the binding owns a `t` at the end and a `t` or nothing at every panic point: `scopeL_end_owns`, `scopeL_typed_end_gives_back`, `scopeL_typed_panic`; Agora #825: `StmtT.scopeL` carrying `x`'s liveness for every payload type, an `int` payload's `x` a plain integer binding: `frame_slot`, `release_cases`; that the block is there and checked out is `LockExcl`'s and `LockRoot`'s, Agora #808); Agora #837: a value of a type that holds no read guard and no view reaches no view (`noGuard_of_free`, `WFv.refers_noView`, `ArcIn.guard_hasGuard`), so a typed check-out's value passes the give-back's crossing check for every payload type holding no cell share, every destructor payload, shares included (`giveCheck_typed`, `giveCheck_typed_dtor`, `sendCheck_free`), the give-back lemmas above hold for those payloads with no `hasArc = false` premise (`giveable_of`, `release_cases`, `scopeL_typed_panic_give`), and no step of a typed frame is `Step.scopeLPD`'s (`scopeL_typed_panic_giveCheck`, `scopeL_typed_no_scopeLPD`); a witness made, updated through `locked_apply`, its last share dropped (`main_safe`, `main_no_leak`, `last_drop_reaps`, `A3.lockDtor_claim`); and `Locked (Vec D)`: a value pushed through the check-out, the share dropped, the reap draining the `Vec` (`mainV_safe`, `mainV_no_leak`, `last_dropV_reaps`, `reapV_drains`, `A3.lockVecDtor_claim`) |
| `LockArcDtorWitness` | Agora #803, `Locked D` where `D` holds a share (`Ty.lkPay` asks no cell share, where it asked no share): a give-back that fails its crossing check is no `Release` (`release_none`); at the check-out's end it panics with the lock held, the panic turns the frame into the value's destructor frame (`Step.scopeLPD`) and the frame's end calls the destructor, each step the only one (`scopeL_fail_end`, `scopeL_fail_frame`, `fail_frame_runs_dtor`, `fail_end_runs_dtor`): lemmas conditional on the failing check, which needs a read guard in the payload: nurlc's check, counting handle blocks only, never fails there, and since Agora #837 the model's types keep a guard out of every lock's payload (stricter than nurlc, which refuses a guard only where it crosses), so `Step.scopeLPD` is a defensive rule no typed reachable configuration takes (`A3.reach_no_scopeLPD`); a witness holding an `arc` share, made, updated through `locked_apply`, its last share dropped (`main_typed`, `main_safe`, `main_no_leak`, `main_no_leak_panic`, `last_drop_reaps`, `A3.lockArcDtor_claim`) |
| `RwDtorWitness` | Agora #804, `RwLocked D`: a read guard of a destructor payload is typed (`rwRead_dtor_typed`, `rwTryRead_dtor_typed`; Agora #837: of a type of its own, `Ty.rguard`, `% NotSend` in the types but for a spawn's parameter (refused at run time): refused in a lock's, a cell's, a channel's or an `Arc`'s payload, a global and a closure of any class but `any`, `guard_refused`, stricter than nurlc for a guard kept on its thread; a genuine `Arc` of a `(Locked U, U)` pair, `arc_pair_ok`, and a lock or an `Arc` of a `dropd` closure, `dropd_closure_ok`, are admitted): the guard's view lends the payload in place and owns nothing (`rwRead_view_lends`, `view_no_dtor`), and keeps its lock block reached while it lives (`view_keeps_lock`, `view_lock_not_cand`); Agora #831: a guard dropped after the lock's last share reaps the payload on the dropping thread, the lock block and the guard's unswept view cut off from the roots together (`view_cutOff`, `guard_drop_reaps`, `guard_drop_reaps_settle`, over `A2.CutOff` and the generalised `A3.TStep.last_drop_reaps`); a witness of an `RwLocked (Vec D)` made, read through a guard, its only share dropped while the guard is bound, then the guard (`main_typed`, `main_safe`, `main_no_leak`, `main_no_leak_panic`, `A3.rwDtor_claim`) |
| `ChanDtorWitness` | Agora #755, a channel of destructor values: its state a struct holding the queue under its glue (nurlc's `ChImpl`), one value sent and never received, the share dropped, the reap running the glue that drains the queue (`main_safe`, `main_no_leak`, `last_drop_reaps`, `reap_runs_glue`, `A3.chanDtor_claim`; Agora #805, the glue's frame steps starting the drain, element 0 to a frame of the elements' destructor: `A3.chanGlue_drains`, `glueV_drains`); a closed channel's send puts the value in a fresh lock block of its own (`closed_send_parks`), which (Agora #805) the step's marking sweep marks and the sender reaps (`A3.TStep.closed_send_reaps`, `closed_send_reaps_assign`, in `Keys`): a witness closes the channel, then sends (`mainC_safe`, `mainC_no_leak`, `A3.chanClosed_claim`, `A3.chanClosed_reaps`); and (Agora #805) one receives a destructor value, bound under the option's glue `ofnR` (`mainR_safe`, `mainR_no_leak`, `recv_runs_glue`, `ofnR_takes_payload`, `A3.chanRecv_claim`) |
| `Keys` | Agora #805: every share in a configuration a typed start reaches, in any slot (a dead borrow's too), payload or global, names a key below `nid` (`Step.keys`, `TStep.keys`, `reach_keys`); so the block a closed channel's send parks a destructor value in is marked by the step's sweep and reaped by the sending thread (`TStep.closed_send_reaps`, `reach_closed_send_reaps`; bound by `assign` too, `TStep.closed_send_reaps_assign`) |
| `LockExcl` | Agora #808, the check-outs' invariant over every reached configuration (`LockInv`, `reach_lockInv`, kept by every `TStep`): each `scopeL` frame's block a lock block of its type checked out (out, and since Agora #810 not taken: `Mem.taken` tells a block `locked_take` emptied, which only `locked_restore` fills, from one a `withLock` checked out), or gone, and the frame its only one, for every payload type (A3.2's mutual exclusion, `reach_lock_excl`); the block's state at a frame (`reach_frame_out`) |
| `LockRoot` | Agora #808, a check-out's root share outlives its body: a step leaves the slot of a binding its statement does not name that holds a share (`Step.keepSlot`, `Stmt.nm`; a package's by-name captures `inp` or a `Vec`, `CapShr`, `TypedAt.capShr`); each frame keeps a root on its thread and its block (`RootInv`, `reach_rootInv`, kept by every `TStep`; `reach_frame_root`, `reach_frame_live`, `reach_frame_checked_out`); the give-back lemmas over a `Reach` with no hypothesis on the block, for every payload type that holds no cell share (`reach_scopeL_end_gives_back`, `reach_scopeL_panic`; Agora #825: no `holdsDtor` premise; Agora #837: shares included), the give-back's crossing check passing and `Step.scopeLPD` never firing (`reach_scopeL_giveCheck`, `reach_no_scopeLPD`); a thread inside a check-out through a cell share holds an owner's share of the cell (`reach_frame_root_cell_owner`), and so (Agora #815) one inside any check-out of a cell's block (`reach_frame_cell_owner`, `reach_frame_cellOp`) |
| `Kinds` | Agora #815, no block is named by both a lock share and a cell share: a kind per key that every share in any slot (a dead borrow's too), payload or global agrees with (`CKinds`), kept by every step (`Step.kinds`, `TStep.kinds`: a constructor's fresh key, above every share, gets its share's kind) from a start whose globals agree (`GlobsKinds`, a field of `GlobsOK` since #815, left by the make phase, `make_ok`; `GlobsTyped`, what `GlobsOK` asked before, admits a start naming a key by both, `mix_globsTyped`, `mix_not_shareKind`, which `GlobsOK` refuses, `mix_not_globsOK`); `reach_shareKind`, `reach_shareKind_made`; a thread inside a check-out of a cell's block holds its cell share and an owner's share of the cell (`reach_frame_cell_owner`, `reach_frame_cellOp` in `LockRoot`, `CellOp`'s second case) |
| `ClaimFull` | Agora #818, the stated claim: `A3.claim_full : A3.ClaimFull`, `A3.claim` with race freedom adequate for cells (`CellAdequate`: every check-out of a cell's block is a `CellOp` of its thread, `reach_frame_cellOp`), and `A3.claim_made_full` (`A3.claim_made` with it, on every make's run too, `made_safe_full`). Stated beside `Claim`, not in its place, because `reach_frame_cellOp` builds on `Reap`, `Make` and the witnesses, which use `A3.claim` |
| `Mark`, `Reap` | Agora #755 item 1: the configuration's marking sweep (`Cfg.sweepD`, from every thread's slots and the globals) and the stepping thread's reaps (`CSettle`) that end `TStep.thread`; the parts, the invariant and race freedom over them (`CInv.thread_of`, `CInv.raceFree`); the reaps can always be taken and end (`reach_thread_total`); the thread that drops the last share reaps the payload (`TStep.last_drop_reaps`, since Agora #831 of a block cut off from the roots, `Cfg.sweepD_marks_cut`, so also where an unswept view still refers to it; `arcDtor_reaps`, `arcVecDtor_reaps`, `lockDtor_reaps`, `lockVecDtor_reaps`; `chanDtor_reaps` in `ChanDtorWitness`) |

The theorems, `A3.claim_full` and `A3.claim_made_full` (their axioms checked by `check.sh`'s gate): a program A2
types, whose spawned functions take only `sink` parameters of view-free
types, is memory-safe, race-free and leak-free on every interleaving, and
its race freedom is adequate for cells: every check-out of a cell's block is
a step on the cell (`A3.CellAdequate`), so every two threads changing one
library handle's state are a race, which there is none of:

```lean
def ClaimFull : Prop :=
  ∀ (P : Prog) (spawn : Nat → Bool) (G : Globs) (s : Stmt) (Δ : Ctx) (nv : Nat),
    ProgOK P → ProgCodes P → SpawnOK P spawn → GlobsOK P G →
    StmtT P .none (fun _ => none) [] s Δ → s.src = true → s.codesOK P → (∀ v ∈ s.vars, v < nv) →
    MemorySafe P spawn (Cfg.start G s nv) ∧ RaceFree P spawn (Cfg.start G s nv) ∧
      NoLeak P spawn (Cfg.start G s nv) ∧ CellAdequate P spawn (Cfg.start G s nv)
```

(`A3.claim` and `A3.claim_made` are the same without `CellAdequate`.)
`Arc`'s frozen payloads (A3.1), `Locked` and `Mutex` values (A3.2),
`RwLocked` values and `% NotSend` / `% Frozen` guards (A3.3), `Atomic` words and channels (A3.4),
library handles with `SendCheck` plus closures and trait objects across threads (A3.5), and module globals
initialized in the `make` phase before `main` (A3.6) are all covered (`A3/DESIGN.md` and `CLAIM.md` list the remaining minor refinements).

## Certificate coverage

How much of real NURL code a memory-safety certificate covers
(`packages/nurl-cert`, AGORA-1015). Each corpus's programs are certified
one at a time, and the table counts their own functions (not the standard
library's) by status, once each and by the source lines they span:
`proved`, `validated`, `conditional` (the program is accepted
conditionally: what is proved holds if its assumed functions follow their
summaries), `refused` (the checker refuses the program), `open`
(translated, but the program is not whole), `unsupported` (the translation
does not cover it, for the reason in the last table), `error` (certify
stopped with no verdict, mostly where the LLVM drop validation of Phase D
finds a mismatch with the code). Generated by
`packages/nurl-cert/tests/coverage.sh certify all --readme`, not edited by
hand. The tables below are from its last run, on 2026-11-27: programs
certified or translated since then (`chaotic-showcase`, `find`, `enigma`,
`uuidgen` and others; see `CHANGELOG.md`) still show their old status.

<!-- coverage:begin -->
### certify

| programs | accepted | refused | unsupported | error |
|---:|---:|---:|---:|---:|
| 114 | 75 | 39 | 0 | 0 |

| own functions | proved | validated | conditional | refused | open | unsupported | error |
|---|---:|---:|---:|---:|---:|---:|---:|
| by count (207) | 134 (64.7 %) | 0 (0.0 %) | 0 (0.0 %) | 72 (34.8 %) | 0 (0.0 %) | 1 (0.5 %) | 0 (0.0 %) |
| by lines (1031) | 687 (66.6 %) | 0 (0.0 %) | 0 (0.0 %) | 342 (33.2 %) | 0 (0.0 %) | 2 (0.2 %) | 0 (0.0 %) |

| functions | lines | why unsupported | e.g. |
|---:|---:|---|---|
| 1 | 2 | `operand vN/code` | `string_grown_by_a_field_of_a_moved_struct_refused.cert keep` |

### holes

| programs | accepted | refused | unsupported | error |
|---:|---:|---:|---:|---:|
| 4494 | 1503 | 785 | 2196 | 10 |

| own functions | proved | validated | conditional | refused | open | unsupported | error |
|---|---:|---:|---:|---:|---:|---:|---:|
| by count (14370) | 404 (2.8 %) | 0 (0.0 %) | 2564 (17.8 %) | 1759 (12.2 %) | 2464 (17.1 %) | 7165 (49.9 %) | 14 (0.1 %) |
| by lines (69146) | 2139 (3.1 %) | 0 (0.0 %) | 9617 (13.9 %) | 8976 (13.0 %) | 9340 (13.5 %) | 39011 (56.4 %) | 63 (0.1 %) |

| functions | lines | why unsupported | e.g. |
|---:|---:|---|---|
| 435 | 4141 | `a temporary, or a view of it, read after its drop` | `adv_double_forwarder.cert main` |
| 367 | 1001 | `type %{ i64*, i64 }` | `copied_slice_parameter_of_a_temporary_runs_clean.cert mk` |
| 341 | 1194 | `a destructor value handed back` | `arc_temporary_handed_back_or_replaced_runs_clean.cert mk` |
| 228 | 896 | `a closure inside a value (…)` | `arc_payload_handed_to_a_function_value_read_out_of_a_struct_that_grows_it.cert with` |
| 200 | 1556 | `type %Arc__App: a raw string held in a field of the standard library's type` | `arc_payload_changed_by_a_closure_parameter_called_on_it_is_refused.cert apply` |
| 184 | 948 | `a destructor value a call hands back` | `binding_moved_into_a_literal_whose_later_field_panics_is_dropped_runs_clean.cert flat` |
| 168 | 1373 | `a string literal held in a struct field` | `adv_index_panic_in_library.cert fill` |
| 142 | 478 | `a result owned or lent per call` | `arc_temporary_handed_back_or_replaced_runs_clean.cert g` |
| 139 | 719 | `a field as an argument (…)` | `another_value_of_the_receivers_type_taken_apart_in_its_destructor.cert drop__Holder` |
| 131 | 547 | `a capture of type { i1, %String }` | `borrowing_slot_capture_lent_a_closure_local_runs_clean.cert __closure_1` |
| 131 | 680 | `type %Tok: a raw string held in a variant` | `callee_handing_back_a_dup_of_a_bound_element_runs_clean.cert show` |
| 126 | 263 | `a destructor value as a sink or inout parameter` | `bound_closure_handed_back_reached_its_frame.cert eat` |
| 118 | 451 | `the place vN/buf where a variable is needed` | `bound_closure_handed_back_reached_its_frame.cert drop__Res` |
| 112 | 357 | `a closure bound from another binding` | `block_ending_in_a_call_bound_run_by_the_caller.cert mk2` |
| 92 | 186 | `the place vN/s where a variable is needed` | `arm_assign_block_call_lend.cert gets` |
| 90 | 358 | `type %N, recursive` | `cursor_capture_walked_through_a_nested_call_by_a_closure_runs_clean.cert nid` |
| 88 | 406 | `type %` | `arm_slice_local_or_block_argument_tail_releases_the_arm_locals_runs_clean.cert block_arg` |
| 73 | 4 | `a lending capture of type %Vec__u8` | `adv_double_forwarder.cert mk` |
| 69 | 256 | `an owner given a borrowed parameter's value` | `arm_local_struct_field_lent_by_the_tail_call_is_copied_runs_clean.cert pick` |
| 66 | 321 | `a borrowed result of type %Vec__str` | `clone_of_a_vec_of_views_lent_by_a_call.cert mkv` |
| 65 | 285 | `type %X, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `clone_hook_deep_copy_runs_clean.cert X_drop` |
| 64 | 115 | `a closure that changes x (…)` | `adv_double_forwarder.cert __closure_1` |
| 63 | 529 | `statement defer` | `closure_env_not_moved_into_a_shorter_lived_or_deferred_binding.cert deferred` |
| 61 | 250 | `a capture of type %W` | `adv_index_panic_in_library.cert __closure_1` |
| 60 | 358 | `the field vN/s moved or copied` | `arm_block_local_drop_struct_field.cert part` |
| 3552 | 21339 | 653 other reasons | |

209 of the 4703 programs have no bundle (nurl-cert stopped before the manifest: the program does not compile, or certify failed): aliased_and_underscore_named_structs_as_type_arguments_holding_an_rc_captured_by_a_thread, arc_of_a_library_handle_on_two_threads, arc_of_an_optional_rc_dropped_by_the_receiving_thread, arc_payload_bufreader_read_through_a_by_value_helper, arcweak_of_a_share_handle_upgraded_and_changed_on_another_thread, arcweak_of_an_arcweak_of_a_share_handle_upgraded_and_changed_on_another_thread, bare_variant_with_payload, borrowed_response_body_read_after_its_vec, box_ptr_field_copied, buffered_reader_state_built_by_hand, bytes_range_cc_past_its_vector, cast_int_to_string, chacha20_scalar_kernel_given_a_range_past_its_data, closure_capturing_by_reference_handed_to_a_parameter_a_fiber_runs, closure_capturing_by_reference_spawned_from_inside_a_callback, closure_handed_on_to_par_map_index_changing_its_capture_is_refused, closure_in_a_nested_struct_in_a_vec_in_an_arc_run_by_threads_is_refused, closure_in_a_struct_in_a_vec_in_an_arc_run_by_threads_is_refused, closure_in_a_struct_literal_kept_in_an_arc_grows_its_env, closure_in_an_arc_captures_a_library_handle and 189 more.

### examples

| programs | accepted | refused | unsupported | error |
|---:|---:|---:|---:|---:|
| 71 | 55 | 0 | 16 | 0 |

| own functions | proved | validated | conditional | refused | open | unsupported | error |
|---|---:|---:|---:|---:|---:|---:|---:|
| by count (483) | 127 (26.3 %) | 0 (0.0 %) | 98 (20.3 %) | 0 (0.0 %) | 129 (26.7 %) | 129 (26.7 %) | 0 (0.0 %) |
| by lines (7997) | 2154 (26.9 %) | 0 (0.0 %) | 1690 (21.1 %) | 0 (0.0 %) | 1909 (23.9 %) | 2244 (28.1 %) | 0 (0.0 %) |

| functions | lines | why unsupported | e.g. |
|---:|---:|---|---|
| 32 | 342 | `type %HttpApp, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `h3_server.cert HttpApp_share` |
| 27 | 230 | `an unsafe function, vouched for by the program and not proved` | `chaotic-showcase.cert ebox` |
| 4 | 43 | `call of __nurl_ret_copyif, not in the program` | `dchannel.cert open_int_chan` |
| 4 | 173 | `call of transport_open, not in the program` | `distributed_map.cert run_coordinator` |
| 4 | 33 | `closure type { { %HttpResponse (…)*, i8* } (…)*, i8* }: a nested or pointer type` | `h3_server.cert http_app_new` |
| 3 | 140 | `call of http_body_str, not in the program` | `http_basic.cert main` |
| 3 | 27 | `nurl_strdup of a (…)` | `dchannel.cert __closure_25` |
| 3 | 46 | `type %Fiber, with a destructor A2's translation does not see` | `h2c_server.cert accept_loop` |
| 2 | 86 | `a capture of type %Router` | `async_http_server.cert __closure_23` |
| 2 | 26 | `a capture of type %Vec__Regex` | `find.cert __closure_5` |
| 2 | 2 | `a lending capture of type %Vec__String` | `find.cert make_literal_matcher` |
| 2 | 43 | `call of nurl_path_type, not in the program` | `find.cert walk_dir` |
| 2 | 47 | `the field vN/head moved or copied` | `ws_deflate_echo.cert serve_one_connection` |
| 2 | 60 | `type %Arc__HttpDispatch: a raw string held in a field of the standard library's type` | `h3_server.cert __httpapp_route_and_static__fp84` |
| 2 | 2 | `type %MapCtl, with a destructor A2's translation does not see` | `dict_coder.cert tally_freqs` |
| 2 | 70 | `type %ServerStream, recursive` | `h3_server.cert __closure_77` |
| 2 | 39 | `type %{ i64*, i64 }` | `enigma.cert x__P` |
| 2 | 101 | `type %{ i8**, i64 }` | `dict_coder.cert encode` |
| 1 | 4 | `a borrowed result of type { %HttpResponse (…)*, i8* }` | `h3_server.cert __httpapp_with_alt_svc__fp84` |
| 1 | 1 | `a borrowed result of type { double (…)*, i8* }` | `chaotic-aggressor.cert compose` |
| 1 | 3 | `a capture of type %Metrics` | `static_server.cert __closure_19` |
| 1 | 12 | `a capture of type { %HttpResponse (…)*, i8* }` | `h3_server.cert __closure_73` |
| 1 | 5 | `a capture of type { double (…)*, i8* }` | `chaotic-aggressor.cert __closure_1` |
| 1 | 20 | `a closure handed to a sink or inout parameter of job_register` | `distributed_map.cert run_worker` |
| 1 | 14 | `a closure handed to a sink or inout parameter of server_new` | `static_server.cert main` |
| 22 | 675 | 22 other reasons | |

### tests

| programs | accepted | refused | unsupported | error |
|---:|---:|---:|---:|---:|
| 1217 | 465 | 167 | 580 | 5 |

| own functions | proved | validated | conditional | refused | open | unsupported | error |
|---|---:|---:|---:|---:|---:|---:|---:|
| by count (9165) | 319 (3.5 %) | 0 (0.0 %) | 1184 (12.9 %) | 1020 (11.1 %) | 2083 (22.7 %) | 4139 (45.2 %) | 420 (4.6 %) |
| by lines (109097) | 2905 (2.7 %) | 0 (0.0 %) | 15830 (14.5 %) | 17284 (15.8 %) | 17129 (15.7 %) | 52249 (47.9 %) | 3700 (3.4 %) |

| functions | lines | why unsupported | e.g. |
|---:|---:|---|---|
| 650 | 11207 | `an unsafe function, vouched for by the program and not proved` | `allocator.cert main` |
| 198 | 2233 | `type %HttpApp, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert HttpApp_share` |
| 112 | 1303 | `type %Db, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert Db_share` |
| 94 | 1556 | `type %Store, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert Store_share` |
| 87 | 617 | `a destructor value a call hands back` | `arm_join_verdict_drop.cert mismatch` |
| 81 | 375 | `a closure inside a value (…)` | `closure_beside_view_stored_through_borrow.cert main` |
| 73 | 884 | `call of thread_join, not in the program` | `arc_clone_shared_payload_threads.cert main` |
| 65 | 272 | `a destructor value handed back` | `arm_local_call_lend_ok.cert mkw` |
| 61 | 489 | `a closure parameter taken sink or inout` | `block_after_cond.cert __closure_1` |
| 60 | 388 | `a result owned or lent per call` | `box_arm_locals_dropped.cert f3` |
| 58 | 443 | `type %{ i64*, i64 }` | `alias_field_names.cert fl__len` |
| 56 | 548 | `type %HttpClient, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert HttpClient_share` |
| 52 | 632 | `raw text assigned from another binding` | `alias_join_nested.cert pick` |
| 50 | 560 | `call of __nurl_ret_copyif, not in the program` | `arm_assign_join_tail_lent.cert strings` |
| 48 | 473 | `statement defer` | `agg_join_return_slots.cert with_defer` |
| 46 | 334 | `a destructor value as a sink or inout parameter` | `box_drop_trait.cert drop__Box__i64` |
| 46 | 718 | `type %Exprs, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert Exprs_share` |
| 45 | 653 | `type %Arc__Vec__PgCol: a raw string held in a field of the standard library's type` | `net_sim_clients.cert pg_result_empty` |
| 40 | 310 | `type %Fiber, with a destructor A2's translation does not see` | `async_basic.cert main` |
| 40 | 204 | `type %TxnMgr, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `dst_flagship.cert TxnMgr_share` |
| 37 | 299 | `type %MapCtl, with a destructor A2's translation does not see` | `arc_payload_views_kept_in_containers_are_read.cert reads` |
| 36 | 777 | `type %PgConn, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `net_sim_clients.cert PgConn_share` |
| 34 | 579 | `a capture of type %Channel__i64` | `async_chan.cert __closure_1` |
| 33 | 1243 | `a literal string held in a Vec (…)` | `async_http_server_tls.cert openssl_selfsigned` |
| 33 | 638 | `a temporary, or a view of it, read after its drop` | `args_parser.cert main` |
| 2004 | 24514 | 541 other reasons | |

3 of the 1220 programs have no bundle (nurl-cert stopped before the manifest: the program does not compile, or certify failed): arity_strict_nary, cast_to_binding, struct_lit_int_field_clash.

### packages

| programs | accepted | refused | unsupported | error |
|---:|---:|---:|---:|---:|
| 52 | 2 | 4 | 37 | 9 |

| own functions | proved | validated | conditional | refused | open | unsupported | error |
|---|---:|---:|---:|---:|---:|---:|---:|
| by count (20031) | 1 (0.0 %) | 0 (0.0 %) | 25 (0.1 %) | 121 (0.6 %) | 1759 (8.8 %) | 16421 (82.0 %) | 1704 (8.5 %) |
| by lines (518734) | 4 (0.0 %) | 0 (0.0 %) | 465 (0.1 %) | 2561 (0.5 %) | 25219 (4.9 %) | 466615 (90.0 %) | 23870 (4.6 %) |

| functions | lines | why unsupported | e.g. |
|---:|---:|---|---|
| 2640 | 62964 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp26, which runs before main: not translated yet` | `nurllama.cert gguf_type_name` |
| 1774 | 43326 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp31, which runs before main: not translated yet` | `anomaly.cert Cli_share` |
| 1751 | 44140 | `not translated: the program is refused before its functions are: the global g_graph_ids is set at start by __graph_ids_start__fp13, which runs before main: not translated yet` | `objdet.cert pb_empty` |
| 1020 | 27064 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp20, which runs before main: not translated yet` | `map-anything.cert cuda_init` |
| 977 | 26217 | `not translated: the program is refused before its functions are: the global g_hub_progress is set at start by __hub_progress0__fp52, which runs before main: not translated yet` | `lingbot-map.cert hub_store_root` |
| 906 | 22953 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp22, which runs before main: not translated yet` | `f5tts.cert __wav_err__fp12` |
| 872 | 17055 | `not translated: the program is refused before its functions are: the global g_ag_flush_gate is set at start by __ag_flush_gate_blank__fp97, which runs before main: not translated yet` | `agora.cert Cli_share` |
| 758 | 19605 | `not translated: the program is refused before its functions are: the global g_uc_l is set at start by __uc_l_make__fp21, which runs before main: not translated yet` | `whisper.cert __wav_err__fp11` |
| 704 | 67287 | `not translated: the program is refused before its functions are: the global g_graph_ids is set at start by __graph_ids_start__fp31, which runs before main: not translated yet` | `yoloe-demo.cert pb_empty` |
| 576 | 15833 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp87, which runs before main: not translated yet` | `embed.cert HttpApp_share` |
| 460 | 23161 | `type %MapCtl, with a destructor A2's translation does not see` | `nproxy.cert ch_new` |
| 409 | 12283 | `not translated: the program is refused before its functions are: the global g_bx_name is set at start by __bx_name_start__fp10, which runs before main: not translated yet` | `nurlbox.cert __bx_name_start__fp10` |
| 302 | 5792 | `not translated: the program is refused before its functions are: the global g_rs is set at start by __rs0__fp52, which runs before main: not translated yet` | `ncode.cert openai_new` |
| 207 | 4437 | `not translated: the program is refused before its functions are: the global g_reg_cfg is set at start by __reg_cfg_start__fp99, which runs before main: not translated yet` | `registry.cert HttpApp_share` |
| 197 | 7766 | `an unsafe function, vouched for by the program and not proved` | `gguf.cert gguf_tensor_ptr` |
| 185 | 4234 | `not translated: the program is refused before its functions are: the global g_cuda_gs is set at start by __cuda_gs0__fp17, which runs before main: not translated yet` | `gpu.cert __cuda_gs0__fp17` |
| 166 | 3838 | `not translated: the program is refused before its functions are: the global g_mmd_ts is set at start by __mmds_no_set__fp98, which runs before main: not translated yet` | `mermaid-server.cert HttpApp_share` |
| 151 | 3009 | `not translated: the program is refused before its functions are: the global g_pki_cfg is set at start by __pki_cfg_start__fp90, which runs before main: not translated yet` | `pki-server.cert HttpApp_share` |
| 136 | 2412 | `type %InterpImpl, holding a value of a destructor type (…)` | `nwasm.cert __ctx_take__fp15` |
| 75 | 2081 | `not translated: the program is refused before its functions are: the global g_hub_progress is set at start by __hub_progress0__fp51, which runs before main: not translated yet` | `hub.cert hub_store_root` |
| 71 | 686 | `a closure parameter taken sink or inout` | `nproxy.cert __closure_29` |
| 71 | 1602 | `not translated: the program is refused before its functions are: the global g_uc_l is set at start by __uc_l_make__fp10, which runs before main: not translated yet` | `tokenizer.cert Tok_share` |
| 60 | 699 | `type %Db, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `nurldb.cert Db_share` |
| 52 | 1513 | `a destructor value as a sink or inout parameter` | `lsmdb.cert __sstw_close__fp16` |
| 52 | 1175 | `type %Cli, a handle of the program's own: a hook of it (…) runs where the core IR shows no call` | `psql.cert Cli_share` |
| 1849 | 45483 | 425 other reasons | |

Certified on Linux.
<!-- coverage:end -->

## How it relates to the rest of the repository

- [`docs/MEMORY.md`](../docs/MEMORY.md) stays the readable specification.
  Each rule in §2 gets a pointer to its formal counterpart in `RULES.md`
  as it is formalized.
- [`tools/fuzz/holes/`](../tools/fuzz/holes/) is the corpus the rules are
  checked against: every probe must be rejected by a named formal rule
  (each probe's `// map:` line, tabled in `corpus/map.tsv`; the A2 rows
  name the section of `docs/MEMORY.md`
  whose rule rejects them, as `RULES.md` maps sections to rules).
- Nothing here is compiled into nurlc or the standard library. Changes
  that touch only `formal/` do not run the compiler CI jobs (see
  `.github/workflows/ci.yml`, `macos-tests.yml`, `windows-tests.yml`).
