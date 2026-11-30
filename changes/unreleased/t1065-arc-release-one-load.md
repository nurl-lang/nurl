### Security

- **An `Arc` is no longer freed under another thread's `ArcWeak`** (AGORA-1065). The last drop of an `Arc` skips the locked decrement when it finds itself the only owner of a block no `Weak` names. It decided that on two separate loads, `weak` and then the count. Between them another owner could make an `ArcWeak` and drop its strong handle: both loads then read 1, and the first thread freed the block while the second still held its `Weak`. The second thread's `arc_weak_upgrade`, or the drop of its `Weak`, then touched freed memory, in safe code that nurlc accepts:

  ```
  // thread A                       // thread B (owns a clone of the same Arc)
  ( arc_free [Pay] a )              : ( ArcWeak Pay ) w ( arc_downgrade [Pay] mine )
                                    ( arc_free [Pay] mine )
                                    ?? ( arc_weak_upgrade [Pay] w ) { … }
  ```

  Under ASan this was a heap-use-after-free or a double free within a few thousand rounds. Reading the count first does not help either: a `Weak` upgrades and is dropped between the loads, and the block is freed under the new strong handle.

  The weak word now carries one bit beside its number, "a `Weak` was made of this block, ever", set by `arc_downgrade` in the same compare-and-swap that counts its `Weak`, and never cleared. A release reads the count and then the weak word: a count of 1 and a weak word of exactly 1 mean one strong handle and no `Weak` ever, and since only an owner makes a `Weak` or another owner, nothing can appear after. Every access to the two words is a `seq_cst` operation, the loads too.

  - `stdlib/runtime_core.c`: `nurl_arc_release` (the count, then the weak word), `nurl_arc_downgrade`, `nurl_arc_weak_release`; `nurl_rc_release`'s load is `seq_cst` on every target (it was `acquire`, and a volatile read on Windows).
  - `stdlib/std/arc.nu` calls them; its API and the layout of `ArcImpl` are unchanged.
  - Proof: `formal/B/ArcSteps.lean` is the machine of one block with each atomic instruction that changes a word or decides a step (a compare-and-swap loop is the rounds that decide: a successful round, or the upgrade's load or failed round that finds the count zero and ends it with no handle) and any number of threads interleaved. Its invariant gives the sole-owner lemma for the two loads (`B.arc_sole`), no instruction on a freed block (`B.arc_step_live`), at most one drop, by the last strong owner, and at most one free, never under a holder and no state allocated with nobody holding it (`B.arc_drop_once`, `B.arc_freed_iff`); with no operation in flight the strong count and the number in the weak word (the bit aside) are what the one-step model `B/Arc.lean` says (`B.arc_quiescent`: agreement at quiescent states, not a step-by-step refinement). Without the bit, each order of the two loads has a run that frees under a handle (`B.old_two_loads_free_under_a_weak`, `B.no_bit_two_loads_free_under_a_strong`). The same machine for `rcbox`'s one-load release (`B.rc_sole`).
  - `tools/arc_race.sh` (CI): three owners of one block on three threads over the compiled primitives, optimised and under ThreadSanitizer.

  **Speed.** For an `Arc` no `Weak` was made of, the last drop is three loads (the weak word, the count, the weak word again) and still no locked instruction, where it was two; a drop that finds other owners reads the weak word and the count before its decrement, as before. A block a `Weak` was made of goes to the decrement after its first load of the weak word. One path costs more, the one that was wrong: the last strong drop of a block that had a `Weak` does the locked decrement (it used to take the shortcut when no `Weak` was left at that moment). `arc_downgrade` is one compare-and-swap where it was one add. No lock was added.

  **No source changes.** No program has to change.
