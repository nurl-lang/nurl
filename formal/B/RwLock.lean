module

public import B.Vec

@[expose] public section

/-!
# B18: `RwLocked`, the reader-writer lock (`stdlib/std/rwlock.nu`)

An `RwLocked` is `{ ( Shared ( RwLockedImpl A ) ) ctl }`: one count block
(`rcbox`, B3) holding the native lock (`RwLatchImpl`, a `RawBlock` that
`nurl_rwlock_init` set up) beside the value. Every copy of the handle is
an owner of the block, and so is every guard: `rw_read` / `rw_write` take
the lock through a handle they borrow (`nurl_rwlock_rdlock`,
`nurl_rwlock_wrlock`), then make the guard an owner (`shared_clone`). A
guard's drop gives the lock up first (`RGuard_drop`, `WGuard_drop`:
`nurl_rwlock_rdunlock`, `nurl_rwlock_wrunlock`) and its owner after, when
its `sink` parameter goes. The owner that takes the count to zero drops
the impl: `RwLatchImpl`'s drop destroys the lock (`nurl_rwlock_destroy`),
its `RawBlock` frees the lock's storage, the value is dropped, and the
count block is freed.

Threads run these steps interleaved in any order. This file is that
machine, like `B/ArcSteps.lean`: a state counts the handles at rest, the
guards at rest, the acquisitions between their lock and their clone (each
holds the handle it borrows, which its caller cannot drop meanwhile:
A3's borrow rule), the guard drops between their unlock and their
release, the lock's two words (readers, writer), the count, and what the
last owner has done. `rw_try_read` / `rw_try_write` that succeed are the
same steps as the blocking ones; when they fail nothing changes. Reads of
the value (`rguard_get`, `wguard_get`, `rw_get`) and writes
(`wguard_update`, `wguard_apply`, `rw_set`, `rw_update`, `rw_apply`) are
done through a guard at rest. The theorems say what such a state allows.

The invariant `RwSt.Inv` is inductive (`RwStep.inv`), holds of a new lock
(`RwSt.init_inv`) and so of every state a run reaches (`RwRun.init_inv`).
From it:

* `rw_write_alone`: while a write guard is at rest it is the only guard,
  and no other acquisition holds the lock: a write through it races with
  no read or write through another guard;
* `rw_read_shared`: while a read guard is at rest there is no write guard
  and no write acquisition: what readers read, nobody writes;
* `rw_unlock_held`: an unlock always gives up a lock its guard holds (an
  unlock of a lock not held is undefined behaviour in POSIX);
* `rw_access_live`: while anything holds the block (a handle, a guard, an
  acquisition, a guard drop) the lock is not destroyed and the block not
  freed, so every lock, unlock, clone, read and write touches live memory;
* `rw_destroy_unheld`: the lock is destroyed only when nobody holds it
  and nothing else is left that could touch it (destroying a held lock is
  undefined behaviour);
* `rw_once`: the lock is destroyed at most once, the block freed at most
  once, and only after the destroy.

A thread that asks again for a lock it holds for writing panics in the
runtime (`nurl_rwlock_*`). A holder's second read guard is counted there
rather than taken again. Both are the runtime's C, phase D's. Here, a
read lock is taken only while no writer holds the lock, which a counted
second read also meets. That the value a read guard lends is frozen is the
checker's rule (`% Frozen RGuard`, docs/MEMORY.md §6.5), not this file's.
-/

namespace B

/-- One `RwLocked` block and everyone using it. -/
structure RwSt where
  /-- handles at rest -/
  hs : Nat
  /-- read guards at rest -/
  rd : Nat
  /-- write guards at rest -/
  wr : Nat
  /-- `rw_read`s between `nurl_rwlock_rdlock` and their `shared_clone` -/
  pr : Nat
  /-- `rw_write`s between `nurl_rwlock_wrlock` and their `shared_clone` -/
  pw : Nat
  /-- guard drops between their unlock and their owner's release -/
  ug : Nat
  /-- the count word of the `rcbox` -/
  cnt : Nat
  /-- the lock's readers -/
  lr : Nat
  /-- the lock's writer: 1 held, 0 not -/
  lw : Nat
  /-- an owner whose release took the count to zero, before the destroy -/
  last : Nat
  /-- the lock destroyed, before the block's free -/
  dying : Nat
  /-- `nurl_rwlock_destroy`s done -/
  dead : Nat
  /-- frees of the block done -/
  frees : Nat

/-- `rw_new`: one handle, the count 1, the lock free. -/
def RwSt.init : RwSt :=
  ⟨1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0⟩

/-- Everything that holds the block. -/
def RwSt.holders (s : RwSt) : Nat := s.hs + s.rd + s.wr + s.pr + s.pw + s.ug

/-- One step of one thread. -/
inductive RwStep : RwSt → RwSt → Prop
  /-- `RwLocked_share`: `shared_clone` through a handle at rest -/
  | share (s : RwSt) : 0 < s.hs → RwStep s { s with hs := s.hs + 1, cnt := s.cnt + 1 }
  /-- `nurl_rwlock_rdlock` (or a `tryrdlock` that succeeds) through a
      borrowed handle: no writer holds the lock -/
  | rdlock (s : RwSt) : 0 < s.hs → s.lw = 0 → RwStep s { s with hs := s.hs - 1, pr := s.pr + 1, lr := s.lr + 1 }
  /-- `nurl_rwlock_wrlock` (or a `trywrlock` that succeeds): nobody holds it -/
  | wrlock (s : RwSt) : 0 < s.hs → s.lw = 0 → s.lr = 0 →
      RwStep s { s with hs := s.hs - 1, pw := s.pw + 1, lw := 1 }
  /-- `rw_read`'s `shared_clone`: the read guard, and the borrow ends -/
  | rdTake (s : RwSt) : 0 < s.pr → RwStep s { s with pr := s.pr - 1, hs := s.hs + 1, rd := s.rd + 1, cnt := s.cnt + 1 }
  /-- `rw_write`'s `shared_clone`: the write guard -/
  | wrTake (s : RwSt) : 0 < s.pw → RwStep s { s with pw := s.pw - 1, hs := s.hs + 1, wr := s.wr + 1, cnt := s.cnt + 1 }
  /-- `RGuard_drop`'s `nurl_rwlock_rdunlock` -/
  | rdUnlock (s : RwSt) : 0 < s.rd → RwStep s { s with rd := s.rd - 1, ug := s.ug + 1, lr := s.lr - 1 }
  /-- `WGuard_drop`'s `nurl_rwlock_wrunlock` -/
  | wrUnlock (s : RwSt) : 0 < s.wr → RwStep s { s with wr := s.wr - 1, ug := s.ug + 1, lw := 0 }
  /-- a guard's owner released (`Shared_drop`), not the last -/
  | gRel (s : RwSt) : 0 < s.ug → 1 < s.cnt → RwStep s { s with ug := s.ug - 1, cnt := s.cnt - 1 }
  /-- …the last: the count to zero -/
  | gLast (s : RwSt) : 0 < s.ug → s.cnt = 1 → RwStep s { s with ug := s.ug - 1, cnt := 0, last := s.last + 1 }
  /-- `RwLocked_drop` of a handle at rest, not the last owner -/
  | hRel (s : RwSt) : 0 < s.hs → 1 < s.cnt → RwStep s { s with hs := s.hs - 1, cnt := s.cnt - 1 }
  /-- …the last -/
  | hLast (s : RwSt) : 0 < s.hs → s.cnt = 1 → RwStep s { s with hs := s.hs - 1, cnt := 0, last := s.last + 1 }
  /-- the last owner drops the impl: `RwLatchImpl`'s drop destroys the lock -/
  | destroy (s : RwSt) : 0 < s.last → RwStep s { s with last := s.last - 1, dying := s.dying + 1, dead := s.dead + 1 }
  /-- …then the `RawBlock`, the value and the count block are freed -/
  | free (s : RwSt) : 0 < s.dying → RwStep s { s with dying := s.dying - 1, frees := s.frees + 1 }

/-- A run: any number of steps, of any threads, in any order. -/
inductive RwRun : RwSt → RwSt → Prop
  | refl (s : RwSt) : RwRun s s
  | step {s t u : RwSt} : RwRun s t → RwStep t u → RwRun s u

/-- What every reachable state satisfies. The count is everything that
    owns the block (`cnt`); the lock's readers are the read guards and the
    read acquisitions, its writer the write guard or acquisition
    (`readers`, `writer`), and there is at most one of those (`oneW`).
    While the count is above zero the last owner's work has not begun
    (`alive`); once begun nothing holds the block, the lock is free, and it
    goes destroy then free, once each (`over`, `seq`, `deadOf`, `freeOf`). -/
structure RwSt.Inv (s : RwSt) : Prop where
  cnt : s.cnt = s.hs + s.rd + s.wr + s.pr + s.pw + s.ug
  readers : s.lr = s.rd + s.pr
  writer : s.lw = s.wr + s.pw
  oneW : s.wr + s.pw ≤ 1
  excl : 0 < s.wr + s.pw → s.rd + s.pr = 0
  alive : 0 < s.cnt → s.last + s.dying + s.frees = 0 ∧ s.dead = 0
  over : s.cnt = 0 → s.last + s.dying + s.frees = 1
  seq : s.dead = s.dying + s.frees
  deadOf : s.dead ≤ 1

theorem RwSt.init_inv : RwSt.init.Inv := by
  constructor <;> simp [RwSt.init]

/-- Every step keeps the invariant. -/
theorem RwStep.inv {s t : RwSt} (hi : s.Inv) (st : RwStep s t) : t.Inv := by
  obtain ⟨c, rd, wr, ow, ex, al, ov, sq, dd⟩ := hi
  cases st <;> (constructor <;> dsimp only <;> grind)

/-- Every state a run reaches from one that satisfies the invariant does. -/
theorem RwRun.inv {s t : RwSt} (hi : s.Inv) (r : RwRun s t) : t.Inv := by
  induction r with
  | refl => exact hi
  | step _ st ih => exact st.inv ih

/-- Every state a run from a new lock reaches satisfies the invariant. -/
theorem RwRun.init_inv {t : RwSt} (r : RwRun RwSt.init t) : t.Inv :=
  r.inv RwSt.init_inv

/-- **No race on a write.** While a write guard is at rest it is the only
    guard, the lock is its alone, and no acquisition of either kind is
    under way: a write through it overlaps no read or write through any
    other guard. -/
theorem rw_write_alone {s : RwSt} (hi : s.Inv) (hw : 0 < s.wr) :
    s.wr = 1 ∧ s.pw = 0 ∧ s.rd = 0 ∧ s.pr = 0 ∧ s.lw = 1 ∧ s.lr = 0 := by
  have := hi.oneW; have := hi.excl (by omega); have := hi.readers; have := hi.writer; omega

/-- **Readers share, nobody writes.** While a read guard is at rest no
    write guard is, and no write acquisition holds the lock. -/
theorem rw_read_shared {s : RwSt} (hi : s.Inv) (hr : 0 < s.rd) : s.wr = 0 ∧ s.pw = 0 ∧ s.lw = 0 := by
  have := hi.excl; have := hi.writer; omega

/-- An unlock gives up a lock its guard holds: a read guard at rest is one
    of the lock's readers, a write guard at rest its writer. -/
theorem rw_unlock_held {s : RwSt} (hi : s.Inv) : (0 < s.rd → 0 < s.lr) ∧ (0 < s.wr → s.lw = 1) := by
  have := hi.readers; have := hi.writer; have := hi.oneW; omega

/-- **No access after the end.** While anything holds the block, the lock
    is not destroyed and the block not freed. Every step but the destroy
    and the free is taken by a holder, so each lock, unlock, clone, read
    and write touches live memory and a lock that still exists. -/
theorem rw_access_live {s : RwSt} (hi : s.Inv) (hh : 0 < s.holders) : s.dead = 0 ∧ s.frees = 0 := by
  have := hi.cnt; have := hi.alive; unfold RwSt.holders at hh; omega

/-- No step is taken on a freed block, and the only step taken on a
    destroyed lock is the free that follows its destroy. -/
theorem rw_step_live {s t : RwSt} (hi : s.Inv) (st : RwStep s t) :
    s.frees = 0 ∧ (s.dead = 0 ∨ t = { s with dying := s.dying - 1, frees := s.frees + 1 }) := by
  have := hi.cnt; have := hi.alive; have := hi.over; have := hi.seq
  cases st with
  | free hd => exact ⟨by omega, Or.inr rfl⟩
  | destroy hl => exact ⟨by omega, Or.inl (by omega)⟩
  | _ => exact ⟨by omega, Or.inl (by omega)⟩

/-- **The lock is destroyed unheld.** When the last owner destroys it, no
    reader or writer holds it and nothing is left that could take it. -/
theorem rw_destroy_unheld {s : RwSt} (hi : s.Inv) (hl : 0 < s.last) :
    s.lr = 0 ∧ s.lw = 0 ∧ s.holders = 0 ∧ s.dead = 0 := by
  have := hi.cnt; have := hi.alive; have := hi.over; have := hi.readers; have := hi.writer; have := hi.seq
  unfold RwSt.holders
  by_cases hc : s.cnt = 0
  · omega
  · omega

/-- **Once.** The lock is destroyed at most once and the block freed at
    most once, and only after the destroy. -/
theorem rw_once {s : RwSt} (hi : s.Inv) : s.dead ≤ 1 ∧ s.frees ≤ s.dead := by
  have := hi.seq; have := hi.deadOf; omega

end B
