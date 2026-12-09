module

@[expose] public section

/-!
# B27: a raw-pointer field handed over by a constant store (AGORA-1153)

Under `--engine-rawwalk`, a raw pointer `q` read out of a sealed struct's
raw-pointer field `f` is a view of the struct (AGORA-1151). The engine ends
it where the struct is released, because the struct's destructor may free
the block `q` points to. AGORA-1153 accepts the hand-over form:

```
: *u q . db buf
= . db buf # *u 0      // a constant into the field it was read out of
… q …                  // past db's release
```

That acceptance is outside A2: it rests on what the raw destructor does,
which the engine reads off its body and summary (`rawf_handover_ok`). The
conditions it asks for are these:

* the destructor reaches memory through `f` alone: what it frees is a
  function of the field's value;
* no other field owns anything, so the struct's release is its destructor;
* nothing frees `q`'s block between the read and the store
  (`rawf_can_hand`);
* the constant is no live block's address (a null, never allocated).

This file models the struct's release over an allocation map, and proves
the following:

* `handover_ok`: under those conditions, `q`'s block is still allocated
  after the release;
* `storeBack_frees`: the stand-in has to end at a store that puts `q` back,
  since the release frees it then;
* `oneArm_frees`: a store on one path only gives no promise at the join, since
  the other path's release frees it;
* `otherField_frees`: a destructor that frees through another field aliasing
  `q` frees it, so the destructor's reads must be the field's alone;
* `touched_frees`: a call between the read and the store may have freed the
  block already, so `rawf_can_hand` is needed.
-/

namespace B.RH

/-- Which addresses are allocated. -/
abbrev Alloc := Nat → Bool

/-- `a` with address `x` freed. -/
def free (a : Alloc) (x : Nat) : Alloc := fun i => if i = x then false else a i

/-- A struct of raw-pointer fields (addresses; `0` is null), the one at index
    `f` handed over. Fields that own nothing are left out: they release
    nothing. -/
abbrev Fields := Nat → Nat

/-- `s` with field `f` given `v`. -/
def store (s : Fields) (f v : Nat) : Fields := fun j => if j = f then v else s j

/-- A destructor that reaches memory through field `f` alone: it frees the
    block the field points to, if any (`nurl_free` of null frees nothing). -/
def dropVia (f : Nat) (s : Fields) (a : Alloc) : Alloc :=
  if s f = 0 then a else free a (s f)

theorem free_other {a : Alloc} {x i : Nat} (h : i ≠ x) : free a x i = a i := by
  simp [free, h]

theorem store_same (s : Fields) (f v : Nat) : store s f v f = v := by simp [store]

/-- **The hand-over.** `q` is read out of field `f` and its block is
    allocated. A constant `c` is stored into `f`, where `c` is null or no
    live block's address (`c ≠ q`). After the struct's release, `q`'s block
    is still allocated: the pointer is its reader's. -/
theorem handover_ok {s : Fields} {f c : Nat} {a : Alloc}
    (hq : a (s f) = true) (hc : c ≠ s f) :
    dropVia f (store s f c) a (s f) = true := by
  unfold dropVia
  rw [store_same]
  by_cases h0 : c = 0
  · rw [ite_eq_left h0]; exact hq
  · rw [ite_eq_right h0, free_other (Ne.symm hc)]; exact hq

/-- **Storing `q` back** (directly, a copy, a number made from it) makes the
    release free it: the stand-in has to end at any other change to the
    struct. -/
theorem storeBack_frees {s : Fields} {f c : Nat} {a : Alloc} (hq0 : s f ≠ 0) :
    dropVia f (store (store s f c) f (s f)) a (s f) = false := by
  unfold dropVia
  rw [store_same, ite_eq_right hq0]
  simp [free]

/-- **One arm only.** At a join of a path that stored the constant and one
    that did not, the release on the second path frees `q`: the hand-over
    holds on a path, never at a join that one path reaches without it. -/
theorem oneArm_frees {s : Fields} {f : Nat} {a : Alloc} (hq0 : s f ≠ 0) :
    dropVia f s a (s f) = false := by
  unfold dropVia
  rw [ite_eq_right hq0]
  simp [free]

/-- **A destructor that frees through another field `g`**, one that holds the
    same address (`MappedFile`-like aliasing, or `@ DH { m m }`), frees `q`
    whatever is stored into `f`: the destructor's reads must lie in `f`
    alone (`rawf_handover_ok`). -/
theorem otherField_frees {s : Fields} {f g c : Nat} {a : Alloc}
    (hfg : g ≠ f) (hal : s g = s f) (hq0 : s f ≠ 0) :
    dropVia g (store s f c) a (s f) = false := by
  unfold dropVia
  have hg : store s f c g = s f := by simp [store, hfg, hal]
  rw [hg, ite_eq_right hq0]
  simp [free]

/-- **A call between the read and the store** that frees the field's block
    (a callee given the struct, or the pointer, that frees it: no effect the
    engine sees before AGORA-1154) leaves `q` dangling, though the release
    after the store frees nothing: `rawf_can_hand` refuses the hand-over
    once anything was given the struct or the pointer after the read. -/
theorem touched_frees {s : Fields} {f c : Nat} {a : Alloc} :
    dropVia f (store s f c) (free a (s f)) (s f) = false := by
  unfold dropVia
  rw [store_same]
  split
  · simp [free]
  · rename_i h0
    by_cases hc : s f = c
    · simp [free, hc]
    · rw [free_other hc]; simp [free]

end B.RH
