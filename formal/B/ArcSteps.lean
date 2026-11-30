module

public import B.Arc

@[expose] public section

/-!
# B5, interleaved: the counts of `Arc` and of `rcbox` one instruction at a time (AGORA-1065)

`B/Arc.lean` and `B/Rc.lean` run each library operation as one step. In the
runtime a release is several instructions with a decision between them, and
other threads run between any two of them. This file is the machine of one
block with those instructions as steps, any number of threads, and the
operations of `stdlib/std/arc.nu` interleaved freely. A step is an
instruction that changes a word or decides what its operation does next.
A compare-and-swap loop is modelled by the rounds that decide. In
`nurl_arc_downgrade` that is the round that succeeds (`ArcStep.downgrade`):
a round that fails, and the load before it, change nothing and decide
nothing. The upgrade (`nurl_atomic_i64_inc_if_live`) decides twice over:
its round that succeeds is `ArcStep.upYes`; a load, or a failed round,
that finds the count zero ends the upgrade with no handle, and that
decision is `ArcStep.upNo`, a step that changes nothing. Its other failed
rounds, and the loads that find the count above zero, retry: they change
nothing and decide nothing, so they are not steps here.

* `nurl_arc_share` (`arc_clone`): one `fetch_add` on the count;
* `nurl_arc_downgrade` (`arc_downgrade`): one compare-and-swap on the weak
  word that adds 1 to its number and sets its bit `made` ("a `Weak` was
  made of this block", never cleared); its failed rounds change nothing;
* `nurl_atomic_i64_inc_if_live` (`arc_weak_upgrade`): one compare-and-swap
  that succeeds while the count is not zero;
* `ArcWeak_share`: one `fetch_add` on the weak word;
* `nurl_arc_release` (`Arc_drop`): a load of the weak word; where it is
  exactly 1 (number 1, `made` clear) a load of the count; where that is 1 a
  second load of the weak word, and exactly 1 again answers 2: the caller
  drops the value and frees the block. (The first load only keeps a block
  a `Weak` was made of from being asked for its count; the answer rests on
  the two after it.) In every other case: a `sub_fetch` on the count, and
  the caller that takes it to zero drops the value and releases the strong
  handles' share of `weak`;
* `nurl_arc_weak_release` (`__arc_weak_release`, `ArcWeak_drop`): a load of
  the weak word; the number 1 answers "free"; otherwise a `sub_fetch`, and
  zero answers "free".

Every one of these is a `seq_cst` operation of the runtime's, so the runs
of the code are the interleavings of these steps: no access to the two
words is weaker than `seq_cst`.

A handle at rest is a unit of `hs` (strong) or `ws` (`Weak`). An operation
through a borrowed handle leaves the handle where it is, and each of those
is one step here: a clone, a downgrade, an upgrade, a `Weak`'s share. The
borrow rules (A3) give what the machine takes from them: a handle is
released by its one owner, which gives it up where the release begins
(`rStart`, `wStart`).

The invariant `ArcSt.Inv` is inductive (`ArcStep.inv`), holds of a new
block (`ArcSt.init_inv`) and so of every state a run reaches
(`ArcRun.inv`). From it:

* `arc_sole`: a release whose load of the count found 1, and that then
  finds `made` clear, is the only holder of the block: no other handle of
  either kind, no operation in flight. This is the lemma the two loads of
  AGORA-1065 did not have: without the bit, neither order of them gives it
  (`old_two_loads_free_under_a_weak`,
  `no_bit_two_loads_free_under_a_strong`);
* `arc_step_live`: no step is taken on a freed block, so no instruction of
  any operation reads or writes freed memory, and the block is freed at
  most once (`arc_free_once` bounds the frees; it does not say one happens);
* `arc_get_live`: while a strong handle is at rest the value is there;
* `arc_drop_once`: the value is dropped at most once, and a step that
  drops it is the holder's that took the last strong handle away;
* `arc_freed_iff`: the block is freed exactly when no handle and no
  operation is left: never under a holder, and no state has it allocated
  with nobody holding it;
* `arc_quiescent`: with no operation in flight the strong count and the
  number in the weak word are what `ArcInv` says of them (`count` the
  strong handles, `weak` the `Weak`s plus one while a strong handle is
  left), the value is there exactly while a strong handle is, and the
  block is allocated exactly while a handle is. The bit beside the number
  is this machine's alone (`made`): once set it stays, also after the last
  `Weak` goes, where `ArcInv`'s word is the number alone.

These are safety statements about every state a run reaches. A run may
stop anywhere: nothing here says an operation in flight finishes (a
release that was answered is still a holder, and the block stays
allocated under it). And `arc_quiescent` is agreement between the two
models on those facts at quiescent states, not a step-by-step refinement:
no theorem relates a run of this machine to `B/Arc.lean`'s operations and
what they return.

`RcBoxSt` is the same for `rcbox` (`nurl_rc_share`, `nurl_rc_release`: a count
and no `Weak`), whose release decides on one load as well.
-/

namespace B

/-- One `Arc` block, its handles and the operations in flight on it. -/
structure ArcSt where
  /-- the count word: the strong count -/
  cnt : Nat
  /-- the number in the weak word -/
  weak : Nat
  /-- bit 62 of the weak word: a `Weak` was made of this block, ever
      (0 or 1) -/
  made : Nat
  /-- how many times the value has been dropped -/
  drops : Nat
  /-- how many times the block has been freed -/
  frees : Nat
  /-- strong handles at rest -/
  hs : Nat
  /-- `Weak` handles at rest -/
  ws : Nat
  /-- releases before their first load of the weak word -/
  rFilter : Nat
  /-- releases whose first load found exactly 1, before their load of the
      count -/
  rLoad : Nat
  /-- releases whose load of the count found 1, before their second load of
      the weak word -/
  rLoadW : Nat
  /-- releases before their `sub_fetch` -/
  rDec : Nat
  /-- releases answered 2, before the value's drop -/
  rSoleDrop : Nat
  /-- releases answered 2, before the free -/
  rSoleFree : Nat
  /-- releases answered 1, before the value's drop -/
  rLast : Nat
  /-- weak releases before their load of the weak word -/
  wLoad : Nat
  /-- weak releases before their `sub_fetch` -/
  wDec : Nat
  /-- weak releases whose load answered "free", before the free -/
  wFreeL : Nat
  /-- weak releases whose `sub_fetch` answered "free", before the free -/
  wFreeD : Nat

namespace ArcSt

/-- `arc_new`: count 1, weak 1 with `made` clear, the value, one strong handle. -/
def init : ArcSt :=
  { cnt := 1, weak := 1, made := 0, drops := 0, frees := 0, hs := 1, ws := 0,
    rFilter := 0, rLoad := 0, rLoadW := 0, rDec := 0, rSoleDrop := 0, rSoleFree := 0,
    rLast := 0, wLoad := 0, wDec := 0, wFreeL := 0, wFreeD := 0 }

/-- The operations in flight. -/
def flying (s : ArcSt) : Nat :=
  s.rFilter + s.rLoad + s.rLoadW + s.rDec + s.rSoleDrop + s.rSoleFree + s.rLast + s.wLoad + s.wDec + s.wFreeL + s.wFreeD

/-- Every holder of the block: the handles at rest and the operations in flight. -/
def holders (s : ArcSt) : Nat := s.hs + s.ws + s.flying

/-- The holders that have been answered "free" (2 from `nurl_arc_release`,
    1 from `nurl_arc_weak_release`) and have not freed yet. -/
def freeing (s : ArcSt) : Nat := s.rSoleDrop + s.rSoleFree + s.wFreeL + s.wFreeD

end ArcSt

/-- One atomic instruction of one thread. -/
inductive ArcStep : ArcSt → ArcSt → Prop
  /-- `arc_clone` through a strong handle: `fetch_add` on the count. -/
  | clone (s : ArcSt) : 0 < s.hs → ArcStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- `arc_downgrade` through a strong handle: the compare-and-swap that
      stores the weak word with one more and `made` set. -/
  | downgrade (s : ArcSt) : 0 < s.hs →
      ArcStep s { s with weak := s.weak + 1, made := 1, ws := s.ws + 1 }
  /-- `ArcWeak_share` through a `Weak`: `fetch_add` on the weak word. -/
  | wClone (s : ArcSt) : 0 < s.ws → ArcStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  /-- `arc_weak_upgrade` through a `Weak`, the count not zero: the
      compare-and-swap that stores count + 1. -/
  | upYes (s : ArcSt) : 0 < s.ws → 0 < s.cnt → ArcStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- `arc_weak_upgrade`, the count zero: no handle. -/
  | upNo (s : ArcSt) : 0 < s.ws → s.cnt = 0 → ArcStep s s
  /-- `Arc_drop` begins: its owner gives the handle up. -/
  | rStart (s : ArcSt) : 0 < s.hs → ArcStep s { s with hs := s.hs - 1, rFilter := s.rFilter + 1 }
  /-- `nurl_arc_release`'s first load of the weak word finds exactly 1 -/
  | rFilterOne (s : ArcSt) : 0 < s.rFilter → s.weak = 1 → s.made = 0 →
      ArcStep s { s with rFilter := s.rFilter - 1, rLoad := s.rLoad + 1 }
  /-- its first load finds anything else: no shortcut -/
  | rFilterOther (s : ArcSt) : 0 < s.rFilter → ¬ (s.weak = 1 ∧ s.made = 0) →
      ArcStep s { s with rFilter := s.rFilter - 1, rDec := s.rDec + 1 }
  /-- its load of the count finds 1 -/
  | rLoadOne (s : ArcSt) : 0 < s.rLoad → s.cnt = 1 →
      ArcStep s { s with rLoad := s.rLoad - 1, rLoadW := s.rLoadW + 1 }
  /-- its load of the count finds another number -/
  | rLoadMore (s : ArcSt) : 0 < s.rLoad → s.cnt ≠ 1 →
      ArcStep s { s with rLoad := s.rLoad - 1, rDec := s.rDec + 1 }
  /-- its second load of the weak word finds exactly 1: answer 2 -/
  | rWeakSole (s : ArcSt) : 0 < s.rLoadW → s.weak = 1 → s.made = 0 →
      ArcStep s { s with rLoadW := s.rLoadW - 1, rSoleDrop := s.rSoleDrop + 1 }
  /-- its second load of the weak word finds anything else -/
  | rWeakOther (s : ArcSt) : 0 < s.rLoadW → ¬ (s.weak = 1 ∧ s.made = 0) →
      ArcStep s { s with rLoadW := s.rLoadW - 1, rDec := s.rDec + 1 }
  /-- its `sub_fetch` takes the count to zero: answer 1 -/
  | rDecLast (s : ArcSt) : 0 < s.rDec → s.cnt - 1 = 0 →
      ArcStep s { s with rDec := s.rDec - 1, cnt := s.cnt - 1, rLast := s.rLast + 1 }
  /-- its `sub_fetch` leaves other owners: answer 0, the handle is gone -/
  | rDecMore (s : ArcSt) : 0 < s.rDec → s.cnt - 1 ≠ 0 →
      ArcStep s { s with rDec := s.rDec - 1, cnt := s.cnt - 1 }
  /-- answer 2: the value is dropped -/
  | rSoleDrop (s : ArcSt) : 0 < s.rSoleDrop →
      ArcStep s { s with rSoleDrop := s.rSoleDrop - 1, rSoleFree := s.rSoleFree + 1, drops := s.drops + 1 }
  /-- answer 2: the block is freed -/
  | rSoleFree (s : ArcSt) : 0 < s.rSoleFree →
      ArcStep s { s with rSoleFree := s.rSoleFree - 1, frees := s.frees + 1 }
  /-- answer 1: the value is dropped, then the strong handles' share of
      `weak` is released (`__arc_weak_release`) -/
  | rLast (s : ArcSt) : 0 < s.rLast →
      ArcStep s { s with rLast := s.rLast - 1, wLoad := s.wLoad + 1, drops := s.drops + 1 }
  /-- `ArcWeak_drop` begins: its owner gives the `Weak` up. -/
  | wStart (s : ArcSt) : 0 < s.ws → ArcStep s { s with ws := s.ws - 1, wLoad := s.wLoad + 1 }
  /-- `nurl_arc_weak_release`: the load finds the number 1, answer "free" -/
  | wLoadOne (s : ArcSt) : 0 < s.wLoad → s.weak = 1 →
      ArcStep s { s with wLoad := s.wLoad - 1, wFreeL := s.wFreeL + 1 }
  /-- its load finds another number -/
  | wLoadMore (s : ArcSt) : 0 < s.wLoad → s.weak ≠ 1 →
      ArcStep s { s with wLoad := s.wLoad - 1, wDec := s.wDec + 1 }
  /-- its `sub_fetch` takes the number to zero: answer "free" -/
  | wDecLast (s : ArcSt) : 0 < s.wDec → s.weak - 1 = 0 →
      ArcStep s { s with wDec := s.wDec - 1, weak := s.weak - 1, wFreeD := s.wFreeD + 1 }
  /-- its `sub_fetch` leaves other holders -/
  | wDecMore (s : ArcSt) : 0 < s.wDec → s.weak - 1 ≠ 0 →
      ArcStep s { s with wDec := s.wDec - 1, weak := s.weak - 1 }
  /-- the free of a weak release whose load answered -/
  | wFreeL (s : ArcSt) : 0 < s.wFreeL → ArcStep s { s with wFreeL := s.wFreeL - 1, frees := s.frees + 1 }
  /-- the free of a weak release whose `sub_fetch` answered -/
  | wFreeD (s : ArcSt) : 0 < s.wFreeD → ArcStep s { s with wFreeD := s.wFreeD - 1, frees := s.frees + 1 }

/-- A run: any number of steps, of any threads, in any order. -/
inductive ArcRun : ArcSt → ArcSt → Prop
  | refl (s : ArcSt) : ArcRun s s
  | step {s t u : ArcSt} : ArcRun s t → ArcStep t u → ArcRun s u

/-- What every reachable state satisfies. While the block is not freed:
    the count is the strong handles at rest and the releases that have not
    taken theirs off (`cnt`); the weak number is the `Weak`s at rest, the
    weak releases that have not taken theirs off, and one for the strong
    handles while the count is not zero, carried by the last releaser after
    (`weak1`, `weak0`). A `Weak` exists only with `made` set (`noWeak`); a
    weak release is in flight only with `made` set or the count zero
    (`rel`). A release between its load of the count, which found 1, and
    its second load of the weak word, `made` still clear, is the only
    holder (`soleW`): that is what the second load will have read. A
    holder answered "free" is the only holder (`one`, `alone`); a freed
    block has none (`gone`) and a block not freed has one (`kept`). The
    value is there exactly while a strong handle, or a release that has not
    dropped it, is (`valOf`, `ofVal`); at most one release was answered 1,
    with the count zero (`last1`, `last0`). The block is freed at most once
    and the value dropped at most once (`freeOnce`, `dropOnce`). -/
structure ArcSt.Inv (s : ArcSt) : Prop where
  cnt : s.frees = 0 → s.cnt = s.hs + s.rFilter + s.rLoad + s.rLoadW + s.rDec + s.rSoleDrop + s.rSoleFree
  weak1 : s.frees = 0 → 0 < s.cnt → s.weak = s.ws + s.wLoad + s.wDec + s.wFreeL + 1
  weak0 : s.frees = 0 → s.cnt = 0 → s.weak = s.ws + s.wLoad + s.wDec + s.wFreeL + s.rLast
  noWeak : s.made = 0 → s.ws = 0
  rel : 0 < s.wLoad + s.wDec + s.wFreeL + s.wFreeD + s.rLast → s.made ≠ 0 ∨ s.cnt = 0
  soleW : 0 < s.rLoadW → s.made = 0 → s.holders = 1
  one : s.freeing ≤ 1
  alone : 0 < s.freeing → s.holders = 1
  gone : s.frees ≠ 0 → s.holders = 0
  kept : s.frees = 0 → 0 < s.holders
  valOf : 0 < s.hs + s.rFilter + s.rLoad + s.rLoadW + s.rDec + s.rSoleDrop + s.rLast → s.drops = 0
  ofVal : s.drops = 0 → 0 < s.hs + s.rFilter + s.rLoad + s.rLoadW + s.rDec + s.rSoleDrop + s.rLast
  last1 : s.rLast ≤ 1
  last0 : 0 < s.rLast → s.cnt = 0
  freeOnce : s.frees ≤ 1
  dropOnce : s.drops ≤ 1

theorem ArcSt.init_inv : ArcSt.init.Inv := by
  constructor <;> simp [ArcSt.init, ArcSt.freeing, ArcSt.holders, ArcSt.flying]

/-- Every step keeps the invariant. -/
theorem ArcStep.inv {s t : ArcSt} (hi : s.Inv) (st : ArcStep s t) : t.Inv := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  cases st <;>
    (constructor <;> (try dsimp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying]) <;> grind)

/-- Every state a run reaches from one that satisfies the invariant does. -/
theorem ArcRun.inv {s t : ArcSt} (hi : s.Inv) (r : ArcRun s t) : t.Inv := by
  induction r with
  | refl => exact hi
  | step _ st ih => exact st.inv ih

/-- Every state a run from a new block reaches satisfies the invariant. -/
theorem ArcRun.init_inv {t : ArcSt} (r : ArcRun ArcSt.init t) : t.Inv :=
  r.inv ArcSt.init_inv

/-- **The sole-owner lemma.** A release whose load of the count found 1,
    at the load of the weak word after it: where that word is exactly 1
    (`made` clear: no `Weak` was ever made) it is the only holder of the block, no
    other handle of either kind and no other operation in flight. So
    nothing can change the block between that load and the free, and the
    answer 2 is right. -/
theorem arc_sole {s : ArcSt} (hi : s.Inv) (hr : 0 < s.rLoadW) (hm : s.made = 0) : s.holders = 1 :=
  hi.soleW hr hm

/-- No step is taken on a freed block: every instruction of every operation
    reads or writes a block that is still allocated. In particular a free
    is never a second one (`arc_free_once`). -/
theorem arc_step_live {s t : ArcSt} (hi : s.Inv) (st : ArcStep s t) : s.frees = 0 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  cases st <;> grind

/-- The block is freed at most once. -/
theorem arc_free_once {s : ArcSt} (hi : s.Inv) : s.frees ≤ 1 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  grind

/-- While a strong handle is at rest the block is allocated and the value
    has not been dropped: `arc_get` reads a live value. -/
theorem arc_get_live {s : ArcSt} (hi : s.Inv) (hh : 0 < s.hs) : s.frees = 0 ∧ s.drops = 0 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  grind

/-- While a `Weak` is at rest, or any operation is in flight, the block is
    allocated: a `Weak` never names freed memory. -/
theorem arc_weak_live {s : ArcSt} (hi : s.Inv) (hh : 0 < s.ws + s.flying) : s.frees = 0 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  grind

/-- The value is dropped at most once, and the step that drops it leaves
    no strong handle: neither at rest nor in a release that has not
    answered. So it is the last strong owner that drops it. -/
theorem arc_drop_once {s t : ArcSt} (hi : s.Inv) (st : ArcStep s t) (hd : t.drops ≠ s.drops) :
    s.drops = 0 ∧ t.drops = 1 ∧ t.hs = 0 ∧ t.rFilter = 0 ∧ t.rLoad = 0 ∧ t.rLoadW = 0 ∧ t.rDec = 0 := by
  have ht := st.inv hi
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  obtain ⟨c', w1', w0', noWeak', rel', soleW', one', alone', gone', kept', valOf', ofVal', last1', last0', freeOnce', dropOnce'⟩ := ht
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  cases st <;> grind

/-- An upgrade that hands out a strong handle hands out one to a value
    that has not been dropped. -/
theorem arc_upgrade_live {s : ArcSt} (hi : s.Inv) (hw : 0 < s.ws) (hc : 0 < s.cnt) : s.frees = 0 ∧ s.drops = 0 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  grind

/-- The block is freed exactly when no handle and no operation is left:
    never under a holder, and never left allocated without one. -/
theorem arc_freed_iff {s : ArcSt} (hi : s.Inv) : s.frees = 1 ↔ s.holders = 0 := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  grind

/-- With no operation in flight the block is as `ArcInv` describes it:
    `count` is the strong handles, the number in the weak word (`weak`,
    the `made` bit aside) the `Weak`s plus one while a strong handle is
    left, the value is there exactly while a strong handle
    is, and the block is allocated exactly while a handle of either kind
    is. On these facts this machine and the one-step model of `B/Arc.lean`
    agree at every quiescent state (no step-by-step refinement of that
    model's operations is claimed). -/
theorem arc_quiescent {s : ArcSt} (hi : s.Inv) (hq : s.flying = 0) :
    (s.frees = 0 ↔ 0 < s.hs + s.ws) ∧
    (s.frees = 0 → s.cnt = s.hs ∧ s.weak = s.ws + (if 0 < s.hs then 1 else 0) ∧
      (s.drops = 0 ↔ 0 < s.hs)) := by
  obtain ⟨c, w1, w0, noWeak, rel, soleW, one, alone, gone, kept, valOf, ofVal, last1, last0, freeOnce, dropOnce⟩ := hi
  simp only [ArcSt.freeing, ArcSt.holders, ArcSt.flying] at *
  refine ⟨by grind, fun hf => ?_⟩
  by_cases hh : 0 < s.hs
  · rw [ite_eq_left hh]; grind
  · rw [ite_eq_right hh]; grind

/-! ### Two loads without the bit

Before, `nurl_arc_release` read `weak`, then the count, and answered 2 when
both were 1; the weak word had no bit `made`. `OldStep` is that release
beside the three other steps its failure needs (a clone, a downgrade, a
release that is not the last), and `old_two_loads_free_under_a_weak` is the
run of the ticket: the block freed while a `Weak` is at rest. Reading the
count first is no better without the bit: `NoBitStep` is that release, and
`no_bit_two_loads_free_under_a_strong` frees the block while a strong
handle is at rest. The machine above has neither run (`arc_weak_live`,
`arc_get_live`). -/

/-- The old machine's state: the two words, the frees, the handles at rest,
    and where each release in flight is. -/
structure OldSt where
  cnt : Nat
  weak : Nat
  frees : Nat
  hs : Nat
  ws : Nat
  /-- releases before their load of `weak` -/
  oWeak : Nat
  /-- releases whose load of `weak` found 1, before their load of the count -/
  oCnt : Nat
  /-- releases answered 2, before the free -/
  oFree : Nat
  /-- releases before their `sub_fetch` -/
  oDec : Nat

inductive OldStep : OldSt → OldSt → Prop
  | clone (s : OldSt) : 0 < s.hs → OldStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  | downgrade (s : OldSt) : 0 < s.hs → OldStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  | rStart (s : OldSt) : 0 < s.hs → OldStep s { s with hs := s.hs - 1, oWeak := s.oWeak + 1 }
  | loadWeakOne (s : OldSt) : 0 < s.oWeak → s.weak = 1 →
      OldStep s { s with oWeak := s.oWeak - 1, oCnt := s.oCnt + 1 }
  | loadWeakMore (s : OldSt) : 0 < s.oWeak → s.weak ≠ 1 →
      OldStep s { s with oWeak := s.oWeak - 1, oDec := s.oDec + 1 }
  | loadCntOne (s : OldSt) : 0 < s.oCnt → s.cnt = 1 →
      OldStep s { s with oCnt := s.oCnt - 1, oFree := s.oFree + 1 }
  | decMore (s : OldSt) : 0 < s.oDec → s.cnt - 1 ≠ 0 →
      OldStep s { s with oDec := s.oDec - 1, cnt := s.cnt - 1 }
  | free (s : OldSt) : 0 < s.oFree → OldStep s { s with oFree := s.oFree - 1, frees := s.frees + 1 }

inductive OldRun : OldSt → OldSt → Prop
  | refl (s : OldSt) : OldRun s s
  | step {s t u : OldSt} : OldRun s t → OldStep t u → OldRun s u

/-- The race of AGORA-1065, as a run of the old release: owners A and B;
    A loads `weak` = 1; B downgrades and drops its strong handle; A loads
    the count = 1 and frees the block under B's `Weak`. -/
theorem old_two_loads_free_under_a_weak :
    ∃ t, OldRun { cnt := 1, weak := 1, frees := 0, hs := 1, ws := 0, oWeak := 0, oCnt := 0, oFree := 0, oDec := 0 } t ∧
      t.frees = 1 ∧ t.ws = 1 := by
  refine ⟨{ cnt := 1, weak := 2, frees := 1, hs := 0, ws := 1, oWeak := 0, oCnt := 0, oFree := 0, oDec := 0 }, ?_, rfl, rfl⟩
  have r0 := OldRun.refl { cnt := 1, weak := 1, frees := 0, hs := 1, ws := 0, oWeak := 0, oCnt := 0, oFree := 0, oDec := 0 }
  have r1 := r0.step (OldStep.clone _ (by decide))          -- B's handle
  have r2 := r1.step (OldStep.rStart _ (by decide))         -- A releases
  have r3 := r2.step (OldStep.loadWeakOne _ (by decide) rfl) -- A: weak = 1
  have r4 := r3.step (OldStep.downgrade _ (by decide))      -- B: a Weak
  have r5 := r4.step (OldStep.rStart _ (by decide))         -- B releases
  have r6 := r5.step (OldStep.loadWeakMore _ (by decide) (by decide)) -- B: weak = 2
  have r7 := r6.step (OldStep.decMore _ (by decide) (by decide))      -- B: count 2 → 1
  have r8 := r7.step (OldStep.loadCntOne _ (by decide) rfl)  -- A: count = 1, answer 2
  exact r8.step (OldStep.free _ (by decide))                 -- A frees under B's Weak

/-- The count read first and no bit: the two words, the frees, the handles
    at rest, and where the one release in flight is. -/
structure NoBitSt where
  cnt : Nat
  weak : Nat
  frees : Nat
  hs : Nat
  ws : Nat
  /-- releases before their load of the count -/
  nCnt : Nat
  /-- releases whose load of the count found 1, before their load of `weak` -/
  nWeak : Nat
  /-- releases answered 2, before the free -/
  nFree : Nat

inductive NoBitStep : NoBitSt → NoBitSt → Prop
  | downgrade (s : NoBitSt) : 0 < s.hs → NoBitStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  | upgrade (s : NoBitSt) : 0 < s.ws → 0 < s.cnt → NoBitStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- a `Weak` dropped while another holder is left: its load and its
      `sub_fetch`, one after the other -/
  | weakDrop (s : NoBitSt) : 0 < s.ws → s.weak ≠ 1 → NoBitStep s { s with ws := s.ws - 1, weak := s.weak - 1 }
  | rStart (s : NoBitSt) : 0 < s.hs → NoBitStep s { s with hs := s.hs - 1, nCnt := s.nCnt + 1 }
  | loadCntOne (s : NoBitSt) : 0 < s.nCnt → s.cnt = 1 →
      NoBitStep s { s with nCnt := s.nCnt - 1, nWeak := s.nWeak + 1 }
  | loadWeakOne (s : NoBitSt) : 0 < s.nWeak → s.weak = 1 →
      NoBitStep s { s with nWeak := s.nWeak - 1, nFree := s.nFree + 1 }
  | free (s : NoBitSt) : 0 < s.nFree → NoBitStep s { s with nFree := s.nFree - 1, frees := s.frees + 1 }

inductive NoBitRun : NoBitSt → NoBitSt → Prop
  | refl (s : NoBitSt) : NoBitRun s s
  | step {s t u : NoBitSt} : NoBitRun s t → NoBitStep t u → NoBitRun s u

/-- The count first, then `weak`, and no bit: owner A, and B holding a
    `Weak`. A loads the count = 1; B upgrades and drops its `Weak`; A loads
    `weak` = 1 and frees the block under B's strong handle. -/
theorem no_bit_two_loads_free_under_a_strong :
    ∃ t, NoBitRun { cnt := 1, weak := 1, frees := 0, hs := 1, ws := 0, nCnt := 0, nWeak := 0, nFree := 0 } t ∧
      t.frees = 1 ∧ t.hs = 1 := by
  refine ⟨{ cnt := 2, weak := 1, frees := 1, hs := 1, ws := 0, nCnt := 0, nWeak := 0, nFree := 0 }, ?_, rfl, rfl⟩
  have r0 := NoBitRun.refl { cnt := 1, weak := 1, frees := 0, hs := 1, ws := 0, nCnt := 0, nWeak := 0, nFree := 0 }
  have r1 := r0.step (NoBitStep.downgrade _ (by decide))             -- B's Weak
  have r2 := r1.step (NoBitStep.rStart _ (by decide))                -- A releases
  have r3 := r2.step (NoBitStep.loadCntOne _ (by decide) rfl)        -- A: count = 1
  have r4 := r3.step (NoBitStep.upgrade _ (by decide) (by decide))   -- B: a strong handle
  have r5 := r4.step (NoBitStep.weakDrop _ (by decide) (by decide))  -- B: its Weak dropped
  have r6 := r5.step (NoBitStep.loadWeakOne _ (by decide) rfl)       -- A: weak = 1, answer 2
  exact r6.step (NoBitStep.free _ (by decide))                       -- A frees under B's handle

/-! ### `rcbox`: `nurl_rc_share`, `nurl_rc_release`

The counted block behind library handles (`B/Rc.lean`) has one word and no
`Weak`. Its release is a load, 1 answering "last owner", else a
`sub_fetch`, zero answering the same; the last owner drops the value and
frees the block. One load decides, and the same argument holds: an owner
that reads 1 is the only one, and only an owner makes another. -/

/-- One `rcbox` block, its handles and the releases in flight. -/
structure RcBoxSt where
  cnt : Nat
  drops : Nat
  frees : Nat
  /-- handles at rest -/
  hs : Nat
  /-- releases before their load -/
  rLoad : Nat
  /-- releases before their `sub_fetch` -/
  rDec : Nat
  /-- releases whose load answered "last", before the value's drop -/
  rDropL : Nat
  /-- releases whose `sub_fetch` answered "last", before the value's drop -/
  rDropD : Nat
  /-- the last release, the value dropped, before the free: its load answered -/
  rFreeL : Nat
  /-- the same, its `sub_fetch` answered -/
  rFreeD : Nat

/-- `rc_new`: count 1, the value, one handle. -/
def RcBoxSt.init : RcBoxSt :=
  { cnt := 1, drops := 0, frees := 0, hs := 1, rLoad := 0, rDec := 0, rDropL := 0, rDropD := 0,
    rFreeL := 0, rFreeD := 0 }

/-- Every holder of the block. -/
def RcBoxSt.holders (s : RcBoxSt) : Nat :=
  s.hs + s.rLoad + s.rDec + s.rDropL + s.rDropD + s.rFreeL + s.rFreeD

inductive RcBoxStep : RcBoxSt → RcBoxSt → Prop
  /-- `nurl_rc_share` through a handle (its owner's, or one lent): `fetch_add` -/
  | share (s : RcBoxSt) : 0 < s.hs → RcBoxStep s { s with cnt := s.cnt + 1, hs := s.hs + 1 }
  /-- a release begins: the owner gives the handle up -/
  | rStart (s : RcBoxSt) : 0 < s.hs → RcBoxStep s { s with hs := s.hs - 1, rLoad := s.rLoad + 1 }
  /-- the load finds 1 -/
  | rLoadOne (s : RcBoxSt) : 0 < s.rLoad → s.cnt = 1 →
      RcBoxStep s { s with rLoad := s.rLoad - 1, rDropL := s.rDropL + 1 }
  /-- the load finds another number -/
  | rLoadMore (s : RcBoxSt) : 0 < s.rLoad → s.cnt ≠ 1 →
      RcBoxStep s { s with rLoad := s.rLoad - 1, rDec := s.rDec + 1 }
  /-- the `sub_fetch` takes the count to zero -/
  | rDecLast (s : RcBoxSt) : 0 < s.rDec → s.cnt - 1 = 0 →
      RcBoxStep s { s with rDec := s.rDec - 1, cnt := s.cnt - 1, rDropD := s.rDropD + 1 }
  /-- the `sub_fetch` leaves other owners -/
  | rDecMore (s : RcBoxSt) : 0 < s.rDec → s.cnt - 1 ≠ 0 →
      RcBoxStep s { s with rDec := s.rDec - 1, cnt := s.cnt - 1 }
  /-- the last owner drops the value -/
  | rDropL (s : RcBoxSt) : 0 < s.rDropL →
      RcBoxStep s { s with rDropL := s.rDropL - 1, rFreeL := s.rFreeL + 1, drops := s.drops + 1 }
  | rDropD (s : RcBoxSt) : 0 < s.rDropD →
      RcBoxStep s { s with rDropD := s.rDropD - 1, rFreeD := s.rFreeD + 1, drops := s.drops + 1 }
  /-- …and frees the block -/
  | rFreeL (s : RcBoxSt) : 0 < s.rFreeL → RcBoxStep s { s with rFreeL := s.rFreeL - 1, frees := s.frees + 1 }
  | rFreeD (s : RcBoxSt) : 0 < s.rFreeD → RcBoxStep s { s with rFreeD := s.rFreeD - 1, frees := s.frees + 1 }

inductive RcBoxRun : RcBoxSt → RcBoxSt → Prop
  | refl (s : RcBoxSt) : RcBoxRun s s
  | step {s t u : RcBoxSt} : RcBoxRun s t → RcBoxStep t u → RcBoxRun s u

/-- While the block is not freed the count is the handles at rest and the
    releases that have not taken theirs off (`cnt`). A release answered
    "last" is the only holder (`one`, `alone`); a freed block has none and
    a block not freed has one (`gone`, `kept`); the value is there exactly
    while a handle, or a release that has not dropped it, is (`valOf`,
    `ofVal`); one free and one drop at most. -/
structure RcBoxSt.Inv (s : RcBoxSt) : Prop where
  cnt : s.frees = 0 → s.cnt = s.hs + s.rLoad + s.rDec + s.rDropL + s.rFreeL
  one : s.rDropL + s.rDropD + s.rFreeL + s.rFreeD ≤ 1
  alone : 0 < s.rDropL + s.rDropD + s.rFreeL + s.rFreeD → s.holders = 1
  gone : s.frees ≠ 0 → s.holders = 0
  kept : s.frees = 0 → 0 < s.holders
  valOf : 0 < s.hs + s.rLoad + s.rDec + s.rDropL + s.rDropD → s.drops = 0
  ofVal : s.drops = 0 → 0 < s.hs + s.rLoad + s.rDec + s.rDropL + s.rDropD
  freeOnce : s.frees ≤ 1
  dropOnce : s.drops ≤ 1

theorem RcBoxSt.init_inv : RcBoxSt.init.Inv := by
  constructor <;> simp [RcBoxSt.init, RcBoxSt.holders]

theorem RcBoxStep.inv {s t : RcBoxSt} (hi : s.Inv) (st : RcBoxStep s t) : t.Inv := by
  obtain ⟨c, one, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [RcBoxSt.holders] at *
  cases st <;> (constructor <;> (try dsimp only [RcBoxSt.holders]) <;> grind)

theorem RcBoxRun.inv {s t : RcBoxSt} (hi : s.Inv) (r : RcBoxRun s t) : t.Inv := by
  induction r with
  | refl => exact hi
  | step _ st ih => exact st.inv ih

/-- Every state a run from a new block reaches satisfies the invariant. -/
theorem RcBoxRun.init_inv {t : RcBoxSt} (r : RcBoxRun RcBoxSt.init t) : t.Inv :=
  r.inv RcBoxSt.init_inv

/-- While the count is 1 the block has one holder: a release whose load
    finds 1 is the only one, and its answer "last owner" is right. -/
theorem rc_sole {s : RcBoxSt} (hi : s.Inv) (hf : s.frees = 0) (hc : s.cnt = 1) :
    s.holders = 1 := by
  obtain ⟨c, one, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [RcBoxSt.holders] at *
  grind

/-- No step is taken on a freed block. -/
theorem rc_step_live {s t : RcBoxSt} (hi : s.Inv) (st : RcBoxStep s t) : s.frees = 0 := by
  obtain ⟨c, one, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [RcBoxSt.holders] at *
  cases st <;> grind

/-- While a handle is at rest the block is allocated and holds its value. -/
theorem rc_get_live {s : RcBoxSt} (hi : s.Inv) (hh : 0 < s.hs) : s.frees = 0 ∧ s.drops = 0 := by
  obtain ⟨c, one, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [RcBoxSt.holders] at *
  grind

/-- The block is freed exactly when no handle and no release is left. -/
theorem rc_freed_iff {s : RcBoxSt} (hi : s.Inv) : s.frees = 1 ↔ s.holders = 0 := by
  obtain ⟨c, one, alone, gone, kept, valOf, ofVal, freeOnce, dropOnce⟩ := hi
  simp only [RcBoxSt.holders] at *
  grind

end B
