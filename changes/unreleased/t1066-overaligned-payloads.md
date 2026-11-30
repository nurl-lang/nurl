### Fixed

- **A value aligned above 8 is read where it is, with the alignment its storage has** (AGORA-1066). Two layout assumptions broke for a type holding a `v128`, a `v256` or a `v512`, in safe code nurlc accepted:
  - **Payload offset.** `Shared`, `Locked` and `RwLocked` read their value at a fixed 8 bytes into the block (`rcbox_ptr`); `arc_ptr` and `rc_ptr` used a fixed 16 and 24. LLVM puts the value at the header's size rounded up to the value's alignment, so a `( Locked T )` of a struct with a `v128` read its lock out of padding and faulted. All three now add the field's own offset, `( mem_offset_of [( RcBox T )] value )` — a new compile-time builtin, the byte offset of a struct's field by its layout, as `Z` is its size — which folds to the same 8, 16 or 24 (the same machine code) for every type aligned to 8 or less.
  - **Access alignment.** Every NURL storage place is aligned to 16, but a load or store of a type holding a `v256` or `v512` claimed that type's 32 or 64. In an AVX body that licensed an aligned move (`vmovaps`), which faulted on a buffer ≡ 16 mod 32: a `Vec` of `v512` pushed from a `simd` function, a `Box`, `Rc`, `Arc`, `Deque`, `HashMap` or channel of such a struct. nurlc now writes `align 16` on every such access, in function bodies and in every glue thunk it emits (drop, clone, journal, closure-environment, option and enum-payload glue). Pointer and scalar accesses keep their natural alignment. An access to a type aligned to 16 or less is unchanged. An aggregate aligned above 16 is read from storage field by field (each leaf with at most 16) and rebuilt with `insertvalue`. Read whole, LLVM 18's InstCombine turns `extractvalue` of the load into a load of the field written with the field type's own alignment (32 for a v256), and the claim is lost. A type counts as aligned above 16 whatever order the types holding it were declared or instantiated in: a struct noted before the wide struct it holds is listed when that struct is.
- **The packed `Vec` layout refuses an element it cannot align.** `vec_with_cap_packed` and `vec_split_off_packed` keep elements 24 bytes into a block. They now state "aligned to at most 8" with `( mem_align_at_most [A] 8 `op` )`, a new compile-time check, so an over-aligned element is a compile error where the routine is instantiated, not a fault at run time.

### Added

- **`tools/fuzz/holes/check.sh` runs a probe's default build** when the probe has a `// check: default-build` line. A fault the sanitizer's allocator hides (it aligns blocks differently from malloc) is a HOLE there too.
- **`compiler/tests/wide_align_ir.sh`**, run in `build.sh`'s checks, reads the IR of every wide-value glue kind. No access to a type aligned above 16 may be left without an alignment, and no pointer or scalar access may claim 16.
- **Formal B12** (`formal/B/Layout.lean`) gives the B cell models their addresses:
  - a payload sits at its header rounded up to its alignment: an alignment of at most 8 is enough for that to be the fixed offset whatever the header, and an alignment above the header's size moves it;
  - on 16-aligned blocks the claimed alignment holds for a payload, every buffer element and every field inside them;
  - the packed layout meets it exactly for alignments up to 8.

### Known issues

- A recursive generic that takes a wide-vector struct by value, called from a `simd` body, crosses feature sets with mismatched calling conventions: `btree_set` of a `v256` struct faults. Tracked as AGORA-1092.
