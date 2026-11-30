module

public import B.StdRc

@[expose] public section

/-!
# B9, step by step: an `Rc`'s last drop, with the value's drop in the middle (AGORA-1064)

`B/StdRc.lean` runs `Rc_drop` as one step that hands the dropped value out.
In the code the value is dropped in the middle of it: after the count
reached zero, and before the block's fate is decided. That drop runs
destructors and releases the handles the value held, and one of them can
be a `Weak` on the very block being released: the child's pointer back to
its parent that `docs/MEMORY.md` §7.7 recommends a `Weak` for.

This file is the machine of one block with those steps apart. A handle at
rest is a unit of `hs` (strong) or `ws` (`Weak`), wherever it is held:
inside the value being dropped too. The steps of `stdlib/std/rc.nu` and of
the runtime's `nurl__rc_finish`:

* `rc_clone`, `rc_downgrade`, `Weak_share`, `weak_upgrade`: one step each;
* `Rc_drop`: the count down. The handle that takes it to zero is in `dVal`
  (the value not dropped yet), then `dShare` (the value dropped, the
  strong handles' share of `weak` not given up yet), then gives the share
  up, and frees the block where that took `weak` to zero;
* `Weak_drop`: `weak` down, and the block freed where that took it to
  zero.

The steps of different handles interleave freely here. The code is one
thread, where they nest: a `Weak_drop` runs inside the value's drop. Every
nesting is an interleaving, so what holds of every run of this machine
holds of the code.

The invariant `SRcSt.Inv` is inductive (`SRcStep.inv`) and holds of a new
block. From it:

* `src_drop_live`: while a last drop is in flight, before or after the
  value's drop, the block is allocated. A `Weak` the value held, released
  in the middle, does not free it: the share is still there;
* `src_step_live`: no step is taken on a freed block;
* `src_get_live`: while a strong handle is at rest the value is there;
* `src_free_once`, `src_drop_once`, `src_freed_iff`: one free, one drop,
  and the block is freed exactly when no handle and no drop in flight is
  left.

`old_weak_in_value_freed_twice` is the layout this replaced, where `weak`
counted the `Weak` handles alone and the last strong drop asked `weak == 0`
after the value's drop: the value's own `Weak` frees the block in the
middle, and the drop frees it again.
-/

namespace B

/-- One `Rc` block (not in the collector's buffer), its handles and the
    drops in flight. -/
structure SRcSt where
  /-- the strong count -/
  cnt : Nat
  /-- the weak word: the `Weak`s and the strong handles' share -/
  weak : Nat
  /-- how many times the value has been dropped -/
  drops : Nat
  /-- how many times the block has been freed -/
  frees : Nat
  /-- strong handles at rest -/
  hs : Nat
  /-- `Weak` handles at rest (inside the value too) -/
  ws : Nat
  /-- last drops before the value's drop -/
  dVal : Nat
  /-- last drops after the value's drop, before the share is given up -/
  dShare : Nat
  /-- last drops whose share took `weak` to zero, before the free -/
  dFree : Nat
  /-- `Weak` drops that took `weak` to zero, before the free -/
  wFree : Nat

namespace SRcSt

/-- `rc_new`: count 1, weak 1 (the strong handles' share), one handle. -/
def init : SRcSt :=
  { cnt := 1, weak := 1, drops := 0, frees := 0, hs := 1, ws := 0, dVal := 0, dShare := 0, dFree := 0, wFree := 0 }

/-- Every holder of the block. -/
def holders (s : SRcSt) : Nat := s.hs + s.ws + s.dVal + s.dShare + s.dFree + s.wFree

end SRcSt

inductive SRcStep : SRcSt → SRcSt → Prop
  /-- `rc_clone` -/
  | clone (s : SRcSt) : 0 < s.hs → SRcStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- `rc_downgrade` -/
  | downgrade (s : SRcSt) : 0 < s.hs → SRcStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  /-- `Weak_share` -/
  | wClone (s : SRcSt) : 0 < s.ws → SRcStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  /-- `weak_upgrade`, the count not zero -/
  | upYes (s : SRcSt) : 0 < s.ws → 0 < s.cnt → SRcStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- `weak_upgrade`, the count zero: no handle -/
  | upNo (s : SRcSt) : 0 < s.ws → s.cnt = 0 → SRcStep s s
  /-- `Rc_drop`, not the last -/
  | dropMore (s : SRcSt) : 0 < s.hs → s.cnt - 1 ≠ 0 → SRcStep s { s with hs := s.hs - 1, cnt := s.cnt - 1 }
  /-- `Rc_drop`, the last: the count is zero, the value is next -/
  | dropLast (s : SRcSt) : 0 < s.hs → s.cnt - 1 = 0 →
      SRcStep s { s with hs := s.hs - 1, cnt := s.cnt - 1, dVal := s.dVal + 1 }
  /-- the value is dropped (what it held is released by steps of its own) -/
  | valDrop (s : SRcSt) : 0 < s.dVal →
      SRcStep s { s with dVal := s.dVal - 1, dShare := s.dShare + 1, drops := s.drops + 1 }
  /-- the share is given up and other holders are left -/
  | shareMore (s : SRcSt) : 0 < s.dShare → s.weak - 1 ≠ 0 →
      SRcStep s { s with dShare := s.dShare - 1, weak := s.weak - 1 }
  /-- the share is given up and it was the last of `weak` -/
  | shareLast (s : SRcSt) : 0 < s.dShare → s.weak - 1 = 0 →
      SRcStep s { s with dShare := s.dShare - 1, weak := s.weak - 1, dFree := s.dFree + 1 }
  /-- `Weak_drop`, other holders left -/
  | wDropMore (s : SRcSt) : 0 < s.ws → s.weak - 1 ≠ 0 → SRcStep s { s with ws := s.ws - 1, weak := s.weak - 1 }
  /-- `Weak_drop`, the last of `weak` -/
  | wDropLast (s : SRcSt) : 0 < s.ws → s.weak - 1 = 0 →
      SRcStep s { s with ws := s.ws - 1, weak := s.weak - 1, wFree := s.wFree + 1 }
  /-- the free, by the last drop -/
  | dFree (s : SRcSt) : 0 < s.dFree → SRcStep s { s with dFree := s.dFree - 1, frees := s.frees + 1 }
  /-- the free, by the last `Weak` -/
  | wFree (s : SRcSt) : 0 < s.wFree → SRcStep s { s with wFree := s.wFree - 1, frees := s.frees + 1 }

inductive SRcRun : SRcSt → SRcSt → Prop
  | refl (s : SRcSt) : SRcRun s s
  | step {s t u : SRcSt} : SRcRun s t → SRcStep t u → SRcRun s u

/-- While the block is not freed: the count is the strong handles at rest
    (`cnt`); `weak` is the `Weak`s at rest and one for the strong handles,
    held by them while one is left and by the last drop after, until it
    gives it up (`weak`). At most one last drop is in flight, with the
    count zero (`one`, `zero`). A holder about to free is the only holder
    (`freer`, `alone`); a freed block has none and a block not freed has
    one (`gone`, `kept`). The value is there exactly while a strong handle,
    or a last drop that has not dropped it, is (`valOf`, `ofVal`). One free
    and one drop at most. -/
structure SRcSt.Inv (s : SRcSt) : Prop where
  cnt : s.frees = 0 → s.cnt = s.hs
  weak : s.frees = 0 → s.weak = s.ws + (if 0 < s.hs then 1 else 0) + s.dVal + s.dShare
  one : s.dVal + s.dShare ≤ 1
  zero : 0 < s.dVal + s.dShare → s.hs = 0
  freer : s.dFree + s.wFree ≤ 1
  alone : 0 < s.dFree + s.wFree → s.holders = 1
  gone : s.frees ≠ 0 → s.holders = 0
  kept : s.frees = 0 → 0 < s.holders
  valOf : 0 < s.hs + s.dVal → s.drops = 0
  ofVal : s.drops = 0 → 0 < s.hs + s.dVal
  freeOnce : s.frees ≤ 1
  dropOnce : s.drops ≤ 1

theorem SRcSt.init_inv : SRcSt.init.Inv := by
  constructor <;> simp [SRcSt.init, SRcSt.holders]

/-- Every step keeps the invariant. -/
theorem SRcStep.inv {s t : SRcSt} (hi : s.Inv) (st : SRcStep s t) : t.Inv := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  cases st <;> (constructor <;> (try dsimp only [SRcSt.holders]) <;> grind)

theorem SRcRun.inv {s t : SRcSt} (hi : s.Inv) (r : SRcRun s t) : t.Inv := by
  induction r with
  | refl => exact hi
  | step _ st ih => exact st.inv ih

/-- Every state a run from a new block reaches satisfies the invariant. -/
theorem SRcRun.init_inv {t : SRcSt} (r : SRcRun SRcSt.init t) : t.Inv :=
  r.inv SRcSt.init_inv

/-- **The block is allocated all through its last drop**: before the
    value's drop, during it (a `Weak` the value held is released by a
    `Weak_drop` step in between), and until the share is given up. -/
theorem src_drop_live {s : SRcSt} (hi : s.Inv) (hd : 0 < s.dVal + s.dShare) : s.frees = 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  grind

/-- A `Weak_drop` while a last drop is in flight is not the last of
    `weak`: it frees nothing. -/
theorem src_weak_drop_in_drop {s : SRcSt} (hi : s.Inv) (hd : 0 < s.dVal + s.dShare) (hw : 0 < s.ws) :
    s.weak - 1 ≠ 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  grind

/-- No step is taken on a freed block. -/
theorem src_step_live {s t : SRcSt} (hi : s.Inv) (st : SRcStep s t) : s.frees = 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  cases st <;> grind

/-- While a strong handle is at rest the block is allocated and holds its value. -/
theorem src_get_live {s : SRcSt} (hi : s.Inv) (hh : 0 < s.hs) : s.frees = 0 ∧ s.drops = 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  grind

/-- While a `Weak` is at rest the block is allocated. -/
theorem src_weak_live {s : SRcSt} (hi : s.Inv) (hh : 0 < s.ws) : s.frees = 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  grind

/-- The block is freed at most once. -/
theorem src_free_once {s : SRcSt} (hi : s.Inv) : s.frees ≤ 1 := hi.freeOnce

/-- The value is dropped at most once. -/
theorem src_drop_once {s : SRcSt} (hi : s.Inv) : s.drops ≤ 1 := hi.dropOnce

/-- The block is freed exactly when no handle and no drop in flight is left. -/
theorem src_freed_iff {s : SRcSt} (hi : s.Inv) : s.frees = 1 ↔ s.holders = 0 := by
  obtain ⟨c, w, one, zero, freer, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [SRcSt.holders] at *
  grind

/-! ### `weak` counting the `Weak` handles alone

Before, `rc_new` set `weak` to 0, the last strong drop freed the block
where it read `weak == 0` after the value's drop, and a `Weak_drop` freed
it where it took `weak` to zero with the count already zero. -/

/-- The old layout's state. -/
structure OldRcSt where
  cnt : Nat
  weak : Nat
  frees : Nat
  hs : Nat
  ws : Nat
  /-- last drops before the value's drop -/
  dVal : Nat
  /-- last drops after the value's drop, before they read `weak` -/
  dRead : Nat

inductive OldRcStep : OldRcSt → OldRcSt → Prop
  | downgrade (s : OldRcSt) : 0 < s.hs → OldRcStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  | dropLast (s : OldRcSt) : 0 < s.hs → s.cnt - 1 = 0 →
      OldRcStep s { s with hs := s.hs - 1, cnt := s.cnt - 1, dVal := s.dVal + 1 }
  /-- a `Weak_drop` that takes `weak` to zero with the count zero: it frees -/
  | wDropFree (s : OldRcSt) : 0 < s.ws → s.weak - 1 = 0 → s.cnt = 0 →
      OldRcStep s { s with ws := s.ws - 1, weak := s.weak - 1, frees := s.frees + 1 }
  | valDrop (s : OldRcSt) : 0 < s.dVal → OldRcStep s { s with dVal := s.dVal - 1, dRead := s.dRead + 1 }
  /-- the last drop reads `weak == 0`: it frees -/
  | readFree (s : OldRcSt) : 0 < s.dRead → s.weak = 0 →
      OldRcStep s { s with dRead := s.dRead - 1, frees := s.frees + 1 }

inductive OldRcRun : OldRcSt → OldRcSt → Prop
  | refl (s : OldRcSt) : OldRcRun s s
  | step {s t u : OldRcSt} : OldRcRun s t → OldRcStep t u → OldRcRun s u

/-- A value that holds a `Weak` on its own block, in the old layout: the
    last strong drop takes the count to zero; the value's drop releases
    that `Weak`, which frees the block; the drop then reads `weak == 0` and
    frees it again. -/
theorem old_weak_in_value_freed_twice :
    ∃ t, OldRcRun { cnt := 1, weak := 0, frees := 0, hs := 1, ws := 0, dVal := 0, dRead := 0 } t ∧ t.frees = 2 := by
  refine ⟨{ cnt := 0, weak := 0, frees := 2, hs := 0, ws := 0, dVal := 0, dRead := 0 }, ?_, rfl⟩
  have r0 := OldRcRun.refl { cnt := 1, weak := 0, frees := 0, hs := 1, ws := 0, dVal := 0, dRead := 0 }
  have r1 := r0.step (OldRcStep.downgrade _ (by decide))               -- the Weak, kept in the value
  have r2 := r1.step (OldRcStep.dropLast _ (by decide) (by decide))    -- the last strong drop: count 0
  have r3 := r2.step (OldRcStep.wDropFree _ (by decide) (by decide) rfl) -- the value's drop releases the Weak: freed
  have r4 := r3.step (OldRcStep.valDrop _ (by decide))                 -- the value's drop is over
  exact r4.step (OldRcStep.readFree _ (by decide) rfl)                 -- weak == 0: freed again

end B
