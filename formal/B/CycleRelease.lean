module

public import B.Cycle

@[expose] public section

/-!
# B7, the release: the collector drops a garbage set while its destructors run (AGORA-1064)

`B/Cycle.lean` proves which blocks are garbage: a white block has no handle
outside the white blocks' values (`B.white_closed`). This file is what the
collector then does with them, and what the program's code may do
meanwhile. Dropping a garbage value runs destructors (`% Drop`), and a
destructor holds, through its value, handles on the other blocks of the
set: it can read through them, clone them, store a clone where it will
outlive the collection, take a value out, replace one, make and upgrade a
`Weak`, or panic.

The release (`stdlib/runtime_core.c`, `nurl__cc_run_roots` and
`nurl__cc_release_values` / `nurl__cc_release_end`) is reference counting
with the collector as one more owner:

* the counts are the handles: the edges trial deletion took are handed
  back before any value is dropped;
* the collector holds each garbage block itself (the pin, one of `cnt`)
  until every value of the set is dropped;
* it takes each block's value once: `TAKEN` is set, then the value is
  dropped. A block that is `TAKEN` already (by `rc_take`) is passed over;
* then the pins go. A block no handle is left on gives up the strong
  handles' share of `weak` and is freed where that took `weak` to zero. A
  block a destructor kept a handle on stays, empty, until that handle
  goes;
* a garbage block is `DEAD` for good: `rc_restore` is refused on it, so a
  value never comes back into a slot the collector has passed.

This is the machine of one garbage block with those steps, and with every
step the program can take on the block, interleaved freely. A handle is a
unit of `hv` (held inside a value: of this block, of another block of the
set, of a live block a destructor stored it in) or of `hp` (a binding of
the program's: a destructor's local). The code is one thread, where the
steps nest (a destructor runs inside the collector's take, a handle is
released inside a value's drop); every nesting is an interleaving, so what
holds of every run of this machine holds of the code. A panic is one more
way for control to leave a destructor: the handles of the value it was
dropping, the values after it and the pins are still steps of this machine,
and no theorem here asks that a destructor finishes.

What is proven is about this machine: every state a run of it reaches. That
the runtime's C takes exactly these steps — among them, after a panic, the
rest of the release from the panic's drain (`nurl__cc_release_resume`) —
is a separate obligation, the runtime's (phase D), as is that a panicking
destructor's own value is released by its drop glue; neither is a theorem
here. `CRStep.take` counts the value dropped where its drop begins.

The invariant `CRSt.Inv` is inductive (`CRStep.inv`) and holds where the
release begins (`CRSt.start_inv`: every handle in a value, as
`B.white_closed` gives, and the pin). From it:

* `cr_access_live`: what the access paths test (`TAKEN` clear) is enough.
  The slot then holds a value that has not been dropped, in a block that
  is allocated: no destructor reads a dropped value;
* `cr_handle_live`, `cr_weak_live`: a block a handle or a `Weak` names is
  allocated, also a handle a destructor cloned and kept;
* `cr_pinned`: while the collector holds the block its count is not zero
  and it is allocated, whatever the destructors release;
* `cr_free_once`, `cr_freed_iff`: one free, exactly when no handle, no
  `Weak` and no pin is left;
* `cr_values`: every value the block ever held is, at every moment,
  dropped once, in the slot, or in the hands of the program that took it
  out. `cr_taken_stays`: once `TAKEN`, the block stays so, and
  `cr_collector_takes_once`: the collector's take happens at most once;
* `cr_step_live`: no step touches a freed block.

`old_release_frees_under_a_kept_handle` is the release this replaced: the
values dropped with the counts still short of the set's own edges, a
handle into the set a no-op to drop, and the blocks freed after the last
value whatever their counts said. A destructor that cloned a handle and
kept it was left holding a freed block.

These are safety statements about every state a run reaches. The order in
which the collector takes the values (`nurl__cc_order`: a value outside
every cycle after each value that holds it) decides which destructor finds
a member of its own cycle gone; no theorem here depends on it.
-/

namespace B

/-- One garbage block during and after its release. -/
structure CRSt where
  /-- the strong word -/
  cnt : Nat
  /-- the weak word: the `Weak`s and the strong handles' share -/
  weak : Nat
  /-- the `TAKEN` bit: what `rc_get`, `rc_set`, `rc_replace`, `rc_take` test -/
  taken : Nat
  /-- 1 while the slot holds a value that has not been dropped -/
  val : Nat
  /-- handles on the block held inside values -/
  hv : Nat
  /-- handles on the block held by bindings of the program -/
  hp : Nat
  /-- the collector's hold on the block -/
  pin : Nat
  /-- `Weak` handles on the block -/
  ws : Nat
  /-- values the block has held: the first, and one per `rc_set` / `rc_replace` -/
  made : Nat
  /-- values of the block that were dropped -/
  drops : Nat
  /-- values taken out (`rc_take`, `rc_replace`), in the program's hands -/
  out : Nat
  /-- how many times the collector took the block's value -/
  takes : Nat
  /-- how many times the block has been freed -/
  frees : Nat

namespace CRSt

/-- Where the release begins: `n` handles on the block, all inside values
    of the garbage set (`B.white_closed`: a white block has no outside
    handle, and every handle on it is held by a white block), `w` `Weak`s,
    and the collector's pin. The value is in the slot (`t = 0`), or was
    taken out by `rc_take` before and never put back (`t = 1`). -/
def start (n w t : Nat) : CRSt :=
  { cnt := n + 1, weak := w + 1, taken := t, val := 1 - t, hv := n, hp := 0, pin := 1, ws := w,
    made := 1, drops := 0, out := t, takes := 0, frees := 0 }

/-- Every holder of the block. -/
def holders (s : CRSt) : Nat := s.hv + s.hp + s.pin + s.ws

end CRSt

inductive CRStep : CRSt → CRSt → Prop
  /-- the collector takes the value: `TAKEN`, then the drop (what the value
      held is released by steps of its own) -/
  | take (s : CRSt) : s.pin = 1 → s.taken = 0 →
      CRStep s { s with taken := 1, val := 0, drops := s.drops + 1, takes := s.takes + 1 }
  /-- the pin goes, other handles are left: the block lives on, empty -/
  | unpinMore (s : CRSt) : s.pin = 1 → s.taken = 1 → s.cnt - 1 ≠ 0 →
      CRStep s { s with pin := 0, cnt := s.cnt - 1 }
  /-- the pin goes and was the last of the count; a `Weak` is left -/
  | unpinKeep (s : CRSt) : s.pin = 1 → s.taken = 1 → s.cnt - 1 = 0 → s.weak - 1 ≠ 0 →
      CRStep s { s with pin := 0, cnt := s.cnt - 1, weak := s.weak - 1 }
  /-- the pin goes and was the last holder: the block is freed -/
  | unpinFree (s : CRSt) : s.pin = 1 → s.taken = 1 → s.cnt - 1 = 0 → s.weak - 1 = 0 →
      CRStep s { s with pin := 0, cnt := s.cnt - 1, weak := s.weak - 1, frees := s.frees + 1 }
  /-- `rc_clone` through a handle the program can reach -/
  | clone (s : CRSt) : 0 < s.hv + s.hp → CRStep s { s with cnt := s.cnt + 1, hp := s.hp + 1 }
  /-- a handle moves into a value (a push, a field of a new value) -/
  | store (s : CRSt) : 0 < s.hp → CRStep s { s with hp := s.hp - 1, hv := s.hv + 1 }
  /-- a handle moves out of a value into a binding -/
  | unstore (s : CRSt) : 0 < s.hv → CRStep s { s with hv := s.hv - 1, hp := s.hp + 1 }
  /-- `Rc_drop` of a binding's handle, not the last -/
  | pDropMore (s : CRSt) : 0 < s.hp → s.cnt - 1 ≠ 0 → CRStep s { s with hp := s.hp - 1, cnt := s.cnt - 1 }
  /-- `Rc_drop` of a binding's handle, the last; a `Weak` is left. A value
      still in the slot is dropped. -/
  | pDropKeep (s : CRSt) : 0 < s.hp → s.cnt - 1 = 0 → s.weak - 1 ≠ 0 →
      CRStep s { s with hp := s.hp - 1, cnt := s.cnt - 1, weak := s.weak - 1,
                        drops := s.drops + s.val, val := 0 }
  /-- `Rc_drop` of a binding's handle, the last holder: the block is freed -/
  | pDropFree (s : CRSt) : 0 < s.hp → s.cnt - 1 = 0 → s.weak - 1 = 0 →
      CRStep s { s with hp := s.hp - 1, cnt := s.cnt - 1, weak := s.weak - 1,
                        drops := s.drops + s.val, val := 0, frees := s.frees + 1 }
  /-- `Rc_drop` of a handle a value held (the value is being dropped), not the last -/
  | vDropMore (s : CRSt) : 0 < s.hv → s.cnt - 1 ≠ 0 → CRStep s { s with hv := s.hv - 1, cnt := s.cnt - 1 }
  /-- …the last; a `Weak` is left -/
  | vDropKeep (s : CRSt) : 0 < s.hv → s.cnt - 1 = 0 → s.weak - 1 ≠ 0 →
      CRStep s { s with hv := s.hv - 1, cnt := s.cnt - 1, weak := s.weak - 1,
                        drops := s.drops + s.val, val := 0 }
  /-- …the last holder: the block is freed -/
  | vDropFree (s : CRSt) : 0 < s.hv → s.cnt - 1 = 0 → s.weak - 1 = 0 →
      CRStep s { s with hv := s.hv - 1, cnt := s.cnt - 1, weak := s.weak - 1,
                        drops := s.drops + s.val, val := 0, frees := s.frees + 1 }
  /-- `rc_downgrade` -/
  | downgrade (s : CRSt) : 0 < s.hv + s.hp → CRStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  /-- `Weak_share` -/
  | wClone (s : CRSt) : 0 < s.ws → CRStep s { s with weak := s.weak + 1, ws := s.ws + 1 }
  /-- `weak_upgrade`: the count not zero and the value not dropped by the
      collector (the block is `DEAD`: `TAKEN` beside it says so) -/
  | upYes (s : CRSt) : 0 < s.ws → 0 < s.cnt → s.taken = 0 →
      CRStep s { s with cnt := s.cnt + 1, hp := s.hp + 1 }
  /-- `weak_upgrade` answering `F` -/
  | upNo (s : CRSt) : 0 < s.ws → CRStep s s
  /-- `Weak_drop`, other holders left -/
  | wDropMore (s : CRSt) : 0 < s.ws → s.weak - 1 ≠ 0 → CRStep s { s with ws := s.ws - 1, weak := s.weak - 1 }
  /-- `Weak_drop`, the last holder: the block is freed -/
  | wDropFree (s : CRSt) : 0 < s.ws → s.weak - 1 = 0 →
      CRStep s { s with ws := s.ws - 1, weak := s.weak - 1, frees := s.frees + 1 }
  /-- `rc_get` through a handle: `TAKEN` is clear -/
  | read (s : CRSt) : 0 < s.hv + s.hp → s.taken = 0 → CRStep s s
  /-- `rc_set`: the old value is dropped, a new one is in the slot -/
  | set (s : CRSt) : 0 < s.hv + s.hp → s.taken = 0 →
      CRStep s { s with drops := s.drops + 1, made := s.made + 1 }
  /-- `rc_replace`: the old value is the program's, a new one is in the slot -/
  | replace (s : CRSt) : 0 < s.hv + s.hp → s.taken = 0 →
      CRStep s { s with out := s.out + 1, made := s.made + 1 }
  /-- `rc_take`: the value is the program's, the slot is empty -/
  | rcTake (s : CRSt) : 0 < s.hv + s.hp → s.taken = 0 →
      CRStep s { s with taken := 1, val := 0, out := s.out + 1 }
  /-- a value the program took out is dropped (`rc_restore` is refused on
      a garbage block: it does not come back) -/
  | outDrop (s : CRSt) : 0 < s.out → CRStep s { s with out := s.out - 1, drops := s.drops + 1 }

inductive CRRun : CRSt → CRSt → Prop
  | refl (s : CRSt) : CRRun s s
  | step {s t u : CRSt} : CRRun s t → CRStep t u → CRRun s u

/-- While the block is not freed: the count is the handles and the pin
    (`cnt`); `weak` is the `Weak`s, and one for the strong side while the
    count is not zero (`weak1`, `weak0`). A freed block has no holder and a
    block not freed has one (`gone`, `kept`). `TAKEN` is clear exactly
    while a value is in the slot (`flag`), and then the count is not zero
    (`held`). Every value made is dropped, in the slot, or taken out
    (`vals`). The collector takes the value at most once (`took`,
    `tookPin`), and lets go of the block only once it is `TAKEN`
    (`pinTaken`). One free at most. -/
structure CRSt.Inv (s : CRSt) : Prop where
  cnt : s.frees = 0 → s.cnt = s.hv + s.hp + s.pin
  weak1 : s.frees = 0 → 0 < s.cnt → s.weak = s.ws + 1
  weak0 : s.frees = 0 → s.cnt = 0 → s.weak = s.ws
  gone : s.frees = 1 → s.holders = 0
  kept : s.frees = 0 → 0 < s.holders
  flag : s.val + s.taken = 1
  held : s.val = 1 → 0 < s.cnt ∧ s.frees = 0
  vals : s.made = s.drops + s.val + s.out
  took : s.takes ≤ 1
  tookPin : s.takes = 1 → s.taken = 1
  pinTaken : s.pin = 0 → s.taken = 1
  pinOne : s.pin ≤ 1
  freeOnce : s.frees ≤ 1

/-- The invariant holds where the release begins. -/
theorem CRSt.start_inv (n w t : Nat) (ht : t ≤ 1) : (CRSt.start n w t).Inv := by
  constructor <;> simp only [CRSt.start, CRSt.holders] <;> grind

/-- Every step keeps the invariant. -/
theorem CRStep.inv {s t : CRSt} (hi : s.Inv) (st : CRStep s t) : t.Inv := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  cases st <;> (constructor <;> (try dsimp only [CRSt.holders]) <;> grind)

theorem CRRun.inv {s t : CRSt} (hi : s.Inv) (r : CRRun s t) : t.Inv := by
  induction r with
  | refl => exact hi
  | step _ st ih => exact st.inv ih

/-- Every state a release reaches has the invariant. -/
theorem CRRun.start_inv {n w t : Nat} {u : CRSt} (ht : t ≤ 1) (r : CRRun (CRSt.start n w t) u) : u.Inv :=
  r.inv (CRSt.start_inv n w t ht)

/-- What the access paths test is enough: with `TAKEN` clear the slot holds
    a value that has not been dropped, in a block that is allocated. No
    destructor reads a dropped value. -/
theorem cr_access_live {s : CRSt} (hi : s.Inv) (ht : s.taken = 0) : s.val = 1 ∧ s.frees = 0 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- A block a strong handle names is allocated: also a handle a destructor
    cloned and kept past the collection. -/
theorem cr_handle_live {s : CRSt} (hi : s.Inv) (hh : 0 < s.hv + s.hp) : s.frees = 0 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- A block a `Weak` names is allocated. -/
theorem cr_weak_live {s : CRSt} (hi : s.Inv) (hh : 0 < s.ws) : s.frees = 0 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- While the collector holds the block, its count is not zero and it is
    allocated, whatever the destructors release. -/
theorem cr_pinned {s : CRSt} (hi : s.Inv) (hp : s.pin = 1) : 0 < s.cnt ∧ s.frees = 0 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- No step touches a freed block: the one step left is the program
    dropping a value it took out earlier, which is not in the block. -/
theorem cr_step_live {s t : CRSt} (hi : s.Inv) (st : CRStep s t) (hf : s.frees = 1) :
    t.cnt = s.cnt ∧ t.weak = s.weak ∧ t.taken = s.taken ∧ t.frees = 1 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  cases st <;> grind

/-- The block is freed at most once. -/
theorem cr_free_once {s : CRSt} (hi : s.Inv) : s.frees ≤ 1 := hi.freeOnce

/-- The block is freed exactly when no handle, no `Weak` and no pin is left. -/
theorem cr_freed_iff {s : CRSt} (hi : s.Inv) : s.frees = 1 ↔ s.holders = 0 := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- Every value the block ever held is dropped once, in the slot, or in the
    hands of the program that took it out; a freed block's slot is empty. -/
theorem cr_values {s : CRSt} (hi : s.Inv) :
    s.made = s.drops + s.val + s.out ∧ (s.frees = 1 → s.val = 0) := by
  obtain ⟨c, w1, w0, gone, kept, flag, held, vals, took, tookPin, pinTaken, pinOne, freeOnce⟩ := hi
  simp only [CRSt.holders] at *
  grind

/-- `TAKEN` stays: no value comes back into the slot of a garbage block. -/
theorem cr_taken_stays {s t : CRSt} (st : CRStep s t) (ht : s.taken = 1) : t.taken = 1 := by
  cases st <;> grind

/-- The collector takes the block's value at most once. -/
theorem cr_collector_takes_once {s : CRSt} (hi : s.Inv) : s.takes ≤ 1 := hi.took

/-! ### The release this replaced

The values were dropped with the set's own edges still taken off the
counts: a garbage block's count was zero, a handle into the set was a
no-op to drop, and after the last value every block was freed, whatever a
destructor had done to its count. -/

/-- The old release's state of one garbage block. -/
structure OldCRSt where
  cnt : Nat
  /-- handles the program holds (a destructor's clone) -/
  hp : Nat
  frees : Nat

inductive OldCRStep : OldCRSt → OldCRSt → Prop
  /-- `rc_clone` in a destructor, through a handle its value holds -/
  | clone (s : OldCRSt) : OldCRStep s { s with cnt := s.cnt + 1, hp := s.hp + 1 }
  /-- the collector frees the block after the last value's drop -/
  | free (s : OldCRSt) : OldCRStep s { s with cnt := 0, frees := s.frees + 1 }

inductive OldCRRun : OldCRSt → OldCRSt → Prop
  | refl (s : OldCRSt) : OldCRRun s s
  | step {s t u : OldCRSt} : OldCRRun s t → OldCRStep t u → OldCRRun s u

/-- A destructor clones a handle on a member of its cycle and keeps it; the
    old release frees the block under it. -/
theorem old_release_frees_under_a_kept_handle :
    ∃ t, OldCRRun { cnt := 0, hp := 0, frees := 0 } t ∧ t.frees = 1 ∧ t.hp = 1 := by
  refine ⟨{ cnt := 0, hp := 1, frees := 1 }, ?_, rfl, rfl⟩
  have r0 := OldCRRun.refl { cnt := 0, hp := 0, frees := 0 }
  have r1 := r0.step (OldCRStep.clone _)     -- the destructor's clone, stored in a live value
  exact r1.step (OldCRStep.free _)           -- the collector frees the block all the same

end B
