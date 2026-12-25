module

public import D.Drops
public import C.Dedup

@[expose] public section

/-!
# D3: Extended path & CFG model with journal, slot reads, borrowed parameters, and sink handovers (AGORA-1017)

Extends D2 (`formal/D/Drops.lean`) in two directions without weakening or
modifying `D.checkA` / `D.validated_safe`:

1. **Richer frame operations (`JOp`)** covering every check D0–D1 performs on
   LLVM IR:
   - `new s`, `put s`, `clr s`, `copy d s`, `off s`, `drop s` (D2's operations);
   - `lent s`: a borrowed parameter (must never be dropped or handed to a `sink`);
   - `sink s`: a value handed to a `sink` callee or returned without clearing
     its slot's flag (so a subsequent `drop s`, `sink s`, `read s`, or enabled
     journal drain is caught as double-free / double-handover / use-after-release).
     A borrowed parameter returned where the function's summary says its
     result lends that parameter (`lkind`, on every call) is a view the
     callers bind as one: the extractor emits `read s` there, which hands no
     ownership on (AGORA-1104); returned anywhere else it is a `sink s` of a
     `lent` slot, which fails;
   - `dropForce s`: an unconditional release (`__dropif(true, s)` / `__dropifv(true, %v)`);
   - `read s`: a slot read (D0c: fails if `s` holds a released or sunk block);
   - `jpush s f`, `jforget s`, `panicPt`: the panic journal (D1: at every call
     that may panic, draining the journal under each entry's registered flag
     releases every live block of the frame exactly once, with no double free,
     no leak, and no release of a borrowed or already-released block).

2. **Inductive CFG verification (`CFG`, `checkCFG`)** with witnessed block
   invariants (`invs : List Abs`):
   - Instead of enumerating exponentially many paths (a function with 22
     sequential conditionals like `joins_each_freeing_a_different_vec.nu` has
     2^22 = 4,194,304 paths, and loops have unboundedly many), `checkCFG`
     makes one pass over the blocks and their edges, without enumerating
     paths, checking that every block maps its witnessed abstract state
     (`Abs`) into each successor's and that every return block releases all
     live blocks and leaves the journal empty. The invariants are computed
     outside Lean (by nurl-cert's worklist); Lean only checks them.
   - `checkCFG_sound`: if `checkCFG n cfg invs = true`, then every path of
     any length through `cfg` from entry block `0` to a return block runs
     safely and leak-free (`runJC ops JState.init = true`).
   - `checkCFG_prefix_sound`: every finite execution from block `0`, also one
     that stops at a panicking call, ends in an `unreachable` block or never
     returns, performs no failing step (`runJCPre ops JState.init = true`).
-/

namespace D

/-- Extended frame operations (D0–D1 + D2). -/
inductive JOp where
  | new (s : Slot)
  | put (s : Slot)
  | lent (s : Slot)
  | clr (s : Slot)
  | sink (s : Slot)
  | copy (d s : Slot)
  | off (s : Slot)
  | drop (s : Slot)
  | dropForce (s : Slot)
  | read (s : Slot)
  | jpush (s f : Slot)
  | jforget (s : Slot)
  | panicPt
deriving DecidableEq, Repr

/-- Embed D2's `Op` into `JOp`. -/
def Op.toJOp : Op → JOp
  | .new s => .new s
  | .put s => .put s
  | .clr s => .clr s
  | .copy d s => .copy d s
  | .off s => .off s
  | .drop s => .drop s

/-! ## Concrete semantics with borrowed blocks and panic journal -/

/-- Draining the panic journal: walk registered `(slot, flagSlot)` pairs; each
    entry whose flag is set frees `slot`'s block from `live`. Fails (`none`) on
    double-free, freeing a borrowed/untracked block, or freeing `none`. -/
def drainGo (fr : Fr) : List (Slot × Slot) → List Nat → Option (List Nat)
  | [], live => some live
  | (s, f) :: rest, live =>
    if fr.flg f then
      match fr.val s with
      | some b => if b ∈ live then drainGo fr rest (live.erase b) else none
      | none => none
    else drainGo fr rest live

/-- A journal drain is safe and leak-free iff it succeeds and frees every live
    block of the frame. -/
def drainJ (fr : Fr) (jr : List (Slot × Slot)) (live : List Nat) : Bool :=
  match drainGo fr jr live with
  | some [] => true
  | _ => false

/-- Concrete state of a frame: `Fr` (slot values, flags, fresh counter), live
    owned blocks, borrowed parameter blocks (`lentB`, disjoint from `live`),
    and active panic-journal registrations `(slot, flagSlot)`. -/
structure JState where
  fr : Fr
  live : List Nat
  lentB : List Nat
  jr : List (Slot × Slot)

def JState.init : JState := ⟨Fr.init, [], [], []⟩

/-- One concrete step of a `JOp`; `none` is a memory-safety or journal error. -/
def stepJC (st : JState) : JOp → Option JState
  | .new s =>
    some ⟨⟨upd st.fr.val s (some st.fr.next), upd st.fr.flg s true, st.fr.next + 1⟩,
          st.fr.next :: st.live, st.lentB, st.jr⟩
  | .put s =>
    some ⟨⟨upd st.fr.val s none, upd st.fr.flg s false, st.fr.next⟩,
          st.live, st.lentB, st.jr⟩
  | .lent s =>
    some ⟨⟨upd st.fr.val s (some st.fr.next), upd st.fr.flg s false, st.fr.next + 1⟩,
          st.live, st.fr.next :: st.lentB, st.jr⟩
  | .clr s =>
    if st.fr.flg s then
      match st.fr.val s with
      | some b =>
        if b ∈ st.live then
          some ⟨⟨st.fr.val, upd st.fr.flg s false, st.fr.next⟩,
                st.live.erase b, st.lentB, st.jr⟩
        else none
      | none => none
    else some st
  | .sink s =>
    match st.fr.val s with
    | some b =>
      if b ∈ st.live then some ⟨st.fr, st.live.erase b, st.lentB, st.jr⟩ else none
    | none => none
  | .copy d s =>
    some ⟨⟨upd st.fr.val d (st.fr.val s), upd st.fr.flg d (st.fr.flg s), st.fr.next⟩,
          st.live, st.lentB, st.jr⟩
  | .off s =>
    some ⟨⟨st.fr.val, upd st.fr.flg s false, st.fr.next⟩, st.live, st.lentB, st.jr⟩
  | .drop s =>
    if st.fr.flg s then
      match st.fr.val s with
      | some b =>
        if b ∈ st.live then some ⟨st.fr, st.live.erase b, st.lentB, st.jr⟩ else none
      | none => none
    else some st
  | .dropForce s =>
    match st.fr.val s with
    | some b =>
      if b ∈ st.live then some ⟨st.fr, st.live.erase b, st.lentB, st.jr⟩ else none
    | none => none
  | .read s =>
    match st.fr.val s with
    | some b => if b ∈ st.live || b ∈ st.lentB then some st else none
    | none => some st
  | .jpush s f =>
    if st.jr.any (fun p => p.1 == s) then none
    else some ⟨st.fr, st.live, st.lentB, (s, f) :: st.jr⟩
  | .jforget s =>
    some ⟨st.fr, st.live, st.lentB, st.jr.filter (fun p => p.1 != s)⟩
  | .panicPt =>
    if drainJ st.fr st.jr st.live then some st else none

/-- Concrete run of a list of `JOp`s: no error along the way, no live blocks
    left at the return, and no journal registrations left at the return. -/
def runJC : List JOp → JState → Bool
  | [], st => st.live.isEmpty && st.jr.isEmpty
  | o :: os, st =>
    match stepJC st o with
    | some st' => runJC os st'
    | none => false

/-- `Op.toJOp` agrees with D2's `stepC` on a journal-free, lent-free state. -/
theorem stepJC_toJOp (fr : Fr) (live : List Nat) (o : Op) :
    stepJC ⟨fr, live, [], []⟩ o.toJOp =
      (stepC fr live o).map (fun p => ⟨p.1, p.2, [], []⟩) := by
  cases o <;> simp only [Op.toJOp, stepJC, stepC]
  · rfl
  · rfl
  · cases fr.flg _ <;> cases fr.val _ <;> simp
  · rfl
  · rfl
  · cases fr.flg _ <;> cases fr.val _ <;> simp

theorem runJC_map_toJOp (os : List Op) (fr : Fr) (live : List Nat) :
    runJC (os.map Op.toJOp) ⟨fr, live, [], []⟩ = runC os fr live := by
  induction os generalizing fr live with
  | nil => simp [runJC, runC]
  | cons o os ih =>
    simp only [List.map_cons, runJC, runC, stepJC_toJOp]
    cases h : stepC fr live o with
    | none => rfl
    | some p => simpa using ih p.1 p.2

/-! ## Abstract domain for CFG verification without path enumeration -/

/-- Abstract ownership state of a single slot.
    - `empty`: `flg = false`, `val = none` (uninitialized or `put`)
    - `cleared`: `flg = false` (`val` arbitrary, may point to released block)
    - `rel`: `val` does not point to any live or borrowed block (`flg` may be true!)
    - `lent`: `flg = false`, `val = some b` with `b ∈ lentB`
    - `live g`: `flg = true`, `val = some b_g` with `b_g ∈ live`
    - `maybe g rd`: group `g` is either live (`flg = true`, `val = some b_g`,
      `b_g ∈ live`) or empty (`flg = false`; if `rd = true`, readable: `val` is
      `none` or in `lentB`). All slots in group `g` share the same state. -/
inductive SState where
  | empty
  | cleared
  | rel
  | lent
  | live (g : Nat)
  | maybe (g : Nat) (rd : Bool)
deriving DecidableEq, Repr

/-- The group id of an active slot, if any. -/
def SState.grp? : SState → Option Nat
  | .live g => some g
  | .maybe g _ => some g
  | _ => none

/-- Abstract frame state over `n = st.length` slots (`0 .. n - 1`). -/
structure Abs where
  st : List SState
  jr : List Slot
  nextG : Nat
deriving DecidableEq, Repr

def Abs.init (n : Nat) : Abs := ⟨List.replicate n .empty, [], 0⟩

/-- Does any slot `t ≠ s` carry group `g`? -/
def hasOtherGrp (st : List SState) (s g : Nat) : Bool :=
  (List.range st.length).any fun t => t != s && st[t]?.bind SState.grp? == some g

/-- Transition all slots carrying group `g` to `rel`. -/
def killGrp (st : List SState) (g : Nat) : List SState :=
  st.map fun x => if x.grp? == some g then .rel else x

/-- Transition all slots OTHER than `s` carrying group `g` to `rel`, and set `s` to `ns`. -/
def killGrpExcept (st : List SState) (s g : Nat) (ns : SState) : List SState :=
  (List.range st.length).map fun t =>
    if t == s then ns
    else match st[t]? with
      | some x => if x.grp? == some g then .rel else x
      | none => .empty

/-- Can slot `s` be overwritten without leaking? True when `s` is not an active
    group, or another slot still carries its group. -/
def canOverwrite (st : List SState) (s : Nat) : Bool :=
  match st[s]? with
  | some (.live g) => hasOtherGrp st s g
  | some (.maybe g _) => hasOtherGrp st s g
  | some _ => true
  | none => false

/-- Decidable no-duplicates check for `List Nat`. -/
def noDupB : List Nat → Bool
  | [] => true
  | x :: xs => !xs.contains x && noDupB xs

theorem noDupB_sound : ∀ l, noDupB l = true → l.Nodup
  | [], _ => List.nodup_nil
  | x :: xs, h => by
    simp only [noDupB, Bool.and_eq_true, Bool.not_eq_true'] at h
    have hnm : x ∉ xs := fun hm => by
      have hc := List.contains_iff_mem.mpr hm
      rw [h.1] at hc; cases hc
    exact List.nodup_cons.mpr ⟨hnm, noDupB_sound xs h.2⟩

/-- Check journal invariant at a `panicPt`:
    1. Every slot `s ∈ abs.jr` is in bounds and NOT `rel` (if `rel`, its flag
       might be true pointing to a released block).
    2. No two distinct slots in `abs.jr` carry the same active group `g` (would
       double-free on drain).
    3. Every active group `g` present in `abs.st` has a slot in `abs.jr`
       carrying `g` (no leak on drain). -/
def panicOK (abs : Abs) : Bool :=
  let n := abs.st.length
  let jrNoRel := abs.jr.all fun s =>
    match abs.st[s]? with
    | some .rel => false
    | some _ => true
    | none => false
  let jrGrps := abs.jr.filterMap fun s => abs.st[s]?.bind SState.grp?
  let noDupGrp := noDupB jrGrps
  let allCovered := (List.range n).all fun s =>
    match abs.st[s]?.bind SState.grp? with
    | none => true
    | some g => jrGrps.contains g
  jrNoRel && noDupGrp && allCovered

/-- One abstract step of a `JOp`. -/
def stepAbs (abs : Abs) : JOp → Option Abs
  | .new s =>
    if s < abs.st.length && canOverwrite abs.st s then
      some ⟨abs.st.set s (.live abs.nextG), abs.jr, abs.nextG + 1⟩
    else none
  | .put s =>
    if s < abs.st.length && canOverwrite abs.st s then
      some ⟨abs.st.set s .empty, abs.jr, abs.nextG⟩
    else none
  | .lent s =>
    if s < abs.st.length && canOverwrite abs.st s then
      some ⟨abs.st.set s .lent, abs.jr, abs.nextG⟩
    else none
  | .clr s =>
    match abs.st[s]? with
    | some .empty | some .cleared | some .lent => some abs
    | some (.live g) | some (.maybe g _) =>
      some ⟨killGrpExcept abs.st s g .cleared, abs.jr, abs.nextG⟩
    | _ => none
  | .sink s =>
    match abs.st[s]? with
    | some (.live g) => some ⟨killGrp abs.st g, abs.jr, abs.nextG⟩
    | _ => none
  | .copy d s =>
    if d < abs.st.length && canOverwrite abs.st d then
      match abs.st[s]? with
      | some x => some ⟨abs.st.set d x, abs.jr, abs.nextG⟩
      | none => none
    else none
  | .off s =>
    match abs.st[s]? with
    | some .empty => some abs
    | some .cleared | some .rel | some .lent => some ⟨abs.st.set s .cleared, abs.jr, abs.nextG⟩
    | some (.live g) | some (.maybe g _) =>
      if hasOtherGrp abs.st s g then
        some ⟨abs.st.set s .cleared, abs.jr, abs.nextG⟩
      else none
    | none => none
  | .drop s =>
    match abs.st[s]? with
    | some .empty | some .cleared | some .lent => some abs
    | some (.live g) | some (.maybe g _) =>
      some ⟨killGrp abs.st g, abs.jr, abs.nextG⟩
    | _ => none
  | .dropForce s =>
    match abs.st[s]? with
    | some (.live g) => some ⟨killGrp abs.st g, abs.jr, abs.nextG⟩
    | _ => none
  | .read s =>
    match abs.st[s]? with
    | some .empty | some .lent | some (.live _) | some (.maybe _ true) => some abs
    | _ => none
  | .jpush s f =>
    if s < abs.st.length && f == s && !abs.jr.contains s then
      some ⟨abs.st, s :: abs.jr, abs.nextG⟩
    else none
  | .jforget s =>
    if s < abs.st.length then
      some ⟨abs.st, abs.jr.filter (· != s), abs.nextG⟩
    else none
  | .panicPt =>
    if panicOK abs then some abs else none

/-- Run abstract steps through a basic block's operations. -/
def stepBlock : List JOp → Abs → Option Abs
  | [], abs => some abs
  | o :: os, abs =>
    match stepAbs abs o with
    | some abs' => stepBlock os abs'
    | none => none

/-- Return check: no slot holds an active group, and no journal registrations remain. -/
def retOK (abs : Abs) : Bool :=
  abs.jr.isEmpty && abs.st.all (fun x => x.grp?.isNone)

/-! ## Subsumption `subAbs a b` between abstract states on a CFG edge -/

/-- Build a group map `(g_a, g_b)` from active slots of `a` to `b`. -/
def pairGrps : List SState → List SState → List (Nat × Nat)
  | [], _ => []
  | _, [] => []
  | x :: xs, y :: ys =>
    match x.grp?, y.grp? with
    | some ga, some gb => (ga, gb) :: pairGrps xs ys
    | _, _ => pairGrps xs ys

/-- Is every pair in `ps` consistent with a functional, injective map `ga ↔ gb`? -/
def mapInjective (ps : List (Nat × Nat)) : Bool :=
  ps.all fun p => ps.all fun q => (p.1 == q.1) == (p.2 == q.2)

/-- Per-slot subsumption given the active-group pairing `ps`. -/
def subSlot (ps : List (Nat × Nat)) : SState → SState → Bool
  | .empty, .empty => true
  | .empty, .cleared => true
  | .empty, .rel => true
  | .empty, .maybe gb _ => !(ps.any (fun p => p.2 == gb))
  | .cleared, .cleared => true
  | .cleared, .rel => true
  | .cleared, .maybe gb false => !(ps.any (fun p => p.2 == gb))
  | .rel, .rel => true
  | .lent, .lent => true
  | .lent, .cleared => true
  | .lent, .maybe gb _ => !(ps.any (fun p => p.2 == gb))
  | .live ga, .live gb => ps.any (fun p => p.1 == ga && p.2 == gb)
  | .live ga, .maybe gb _ => ps.any (fun p => p.1 == ga && p.2 == gb)
  | .maybe ga rd1, .maybe gb rd2 => (!rd2 || rd1) && ps.any (fun p => p.1 == ga && p.2 == gb)
  | _, _ => false

/-- Subsumption `a ⊑ b`: every concrete state satisfying `a` satisfies `b`. -/
def subAbs (a b : Abs) : Bool :=
  let ps := pairGrps a.st b.st
  a.st.length == b.st.length &&
  a.jr == b.jr &&
  mapInjective ps &&
  (List.zipWith (subSlot ps) a.st b.st).all id &&
  b.st.all fun y => match y.grp? with | some gb => gb < b.nextG | none => true

/-! ## CFG definition and the checker -/

structure Block where
  ops : List JOp
  succs : List Nat
  isRet : Bool := true
deriving DecidableEq, Repr

abbrev CFG := List Block

/-- Inductive paths in `cfg` from block `i` to any return block (`succs = []`, `isRet = true`). -/
inductive PathIn (cfg : CFG) : Nat → List JOp → Prop where
  | ret {i : Nat} {blk : Block} :
      cfg[i]? = some blk → blk.succs = [] → blk.isRet = true → PathIn cfg i blk.ops
  | edge {i j : Nat} {blk : Block} {rest : List JOp} :
      cfg[i]? = some blk → j ∈ blk.succs → PathIn cfg j rest →
      PathIn cfg i (blk.ops ++ rest)

/-- One pass over the blocks and their edges, without enumerating paths,
    against witnessed block invariants `invs`.
    Return blocks (`succs = []`, `isRet = true`) require `retOK post`;
    non-returning blocks (`unreachable`: `succs = []`, `isRet = false`) still
    check every op (including `panicPt`) via `stepBlock` without requiring `retOK`. -/
def checkCFG (n : Nat) (cfg : CFG) (invs : List Abs) : Bool :=
  cfg.length > 0 &&
  invs.length == cfg.length &&
  match invs[0]? with
  | none => false
  | some inv0 =>
    subAbs (Abs.init n) inv0 &&
    (List.range cfg.length).all fun i =>
      match cfg[i]?, invs[i]? with
      | some blk, some inv =>
        match stepBlock blk.ops inv with
        | none => false
        | some post =>
          if blk.succs.isEmpty then
            if blk.isRet then retOK post else true
          else blk.succs.all fun j =>
            match invs[j]? with
            | some invJ => subAbs post invJ
            | none => false
      | _, _ => false

/-! ## The block step on a tree of slots (AGORA-1082)

`stepAbs` keeps the slots in a list: a read walks to its slot, a write
rebuilds the list up to it, and `hasOtherGrp` scans every slot with a walk
for each, so one operation costs the kernel the number of slots (its
square, for an `off` of the last holder of a group) and a block the number
of slots times its operations. `stepAbsT` is the same step with the slots
in a radix tree (`C.CtxT`): a read or a write is the slot number's bit
length, and the groups the slots carry are a bit set of each subtree
(`grpsT`), so "does another slot carry `g`" is one bit and a `killGrp`
passes over the subtrees that do not carry `g`. `stepBlockF_eq` says the
block step through the tree is `stepBlock`; `checkCFGF` is `checkCFG` with
it (`checkCFGF_eq`). The model, its invariants and its soundness proof stay
on the list. -/

open C (CtxT)

/-- The bit of the group a slot state carries. -/
def grpBit (x : SState) : Nat :=
  match x.grp? with
  | some g => 1 <<< g
  | none => 0

/-- The groups the slots of a tree carry, as a bit set. It is a function of
    the subtree alone, so the kernel computes it once for each subtree and
    reuses it while that subtree is part of the state. -/
def grpsT : CtxT SState → Nat
  | .empty => 0
  | .node val l r => (match val with | some x => grpBit x | none => 0) ||| grpsT l ||| grpsT r

theorem grpBit_testBit (x : SState) (g : Nat) : (grpBit x).testBit g = decide (x.grp? = some g) := by
  unfold grpBit
  cases hx : x.grp? with
  | none => simp
  | some g' => simp [Nat.one_shiftLeft, Nat.testBit_two_pow]

theorem CtxT_get_zero {β : Type} (val : Option β) (l r : CtxT β) : (CtxT.node val l r).get 0 = val := by
  simp [CtxT.get_node]

theorem CtxT_get_left {β : Type} (val : Option β) (l r : CtxT β) (k : Nat) :
    (CtxT.node val l r).get (2 * k + 1) = l.get k := by
  have h2 : (2 * k + 1) % 2 = 1 := by omega
  simp [CtxT.get_node, h2]

theorem CtxT_get_right {β : Type} (val : Option β) (l r : CtxT β) (k : Nat) :
    (CtxT.node val l r).get (2 * k + 2) = r.get k := by
  have h2 : (2 * k + 2) % 2 = 0 := by omega
  have h3 : (2 * k + 1) / 2 = k := by omega
  simp [CtxT.get_node, h2, h3]

/-- A group's bit is set exactly when a slot of the tree carries it. -/
theorem grpsT_testBit (g : Nat) : ∀ T : CtxT SState,
    (grpsT T).testBit g = true ↔ ∃ k x, T.get k = some x ∧ x.grp? = some g
  | .empty => by simp [grpsT, CtxT.get_empty]
  | .node val l r => by
    simp only [grpsT, Nat.testBit_or, Bool.or_eq_true]
    rw [grpsT_testBit g l, grpsT_testBit g r]
    constructor
    · rintro ((h | ⟨k, x, hk, hx⟩) | ⟨k, x, hk, hx⟩)
      · cases val with
        | none => simp at h
        | some x =>
          rw [grpBit_testBit] at h
          exact ⟨0, x, CtxT_get_zero _ _ _, of_decide_eq_true h⟩
      · exact ⟨2 * k + 1, x, by rw [CtxT_get_left]; exact hk, hx⟩
      · exact ⟨2 * k + 2, x, by rw [CtxT_get_right]; exact hk, hx⟩
    · rintro ⟨k, x, hk, hx⟩
      simp only [CtxT.get_node] at hk
      split at hk
      · subst hk
        exact Or.inl (Or.inl (by rw [grpBit_testBit]; exact decide_eq_true hx))
      · split at hk
        · exact Or.inl (Or.inr ⟨_, x, hk, hx⟩)
        · exact Or.inr ⟨_, x, hk, hx⟩

/-- `hasOtherGrp` on the tree: with `s` taken out, is `g`'s bit set? -/
def hasOtherGrpT (st : CtxT SState) (s g : Nat) : Bool :=
  (grpsT (st.set s none)).testBit g

/-- `killGrp` on the tree: a subtree that does not carry `g` stays the term
    it is. -/
def killGrpT (g : Nat) : CtxT SState → CtxT SState
  | .empty => .empty
  | .node val l r =>
    if (grpsT (.node val l r)).testBit g then
      .node (val.map fun x => if x.grp? == some g then .rel else x) (killGrpT g l) (killGrpT g r)
    else .node val l r

theorem killGrpT_get (g : Nat) : ∀ (T : CtxT SState) (k : Nat),
    (killGrpT g T).get k = (T.get k).map fun x => if x.grp? == some g then .rel else x
  | .empty, k => by simp [killGrpT, CtxT.get_empty]
  | .node val l r, k => by
    unfold killGrpT
    split
    · simp only [CtxT.get_node]
      split
      · rfl
      · split
        · exact killGrpT_get g l _
        · exact killGrpT_get g r _
    · rename_i hb
      cases hk : (CtxT.node val l r).get k with
      | none => rfl
      | some x =>
        have hx : x.grp? ≠ some g := fun hx => hb ((grpsT_testBit g _).mpr ⟨k, x, hk, hx⟩)
        simp [hx]

/-- `killGrpExcept` on the tree. -/
def killGrpExceptT (st : CtxT SState) (s g : Nat) (ns : SState) : CtxT SState :=
  (killGrpT g st).set s (some ns)

/-- `canOverwrite` on the tree. -/
def canOverwriteT (st : CtxT SState) (s : Nat) : Bool :=
  match st.get s with
  | some (.live g) => hasOtherGrpT st s g
  | some (.maybe g _) => hasOtherGrpT st s g
  | some _ => true
  | none => false

/-- The abstract state with its slots in a tree. -/
structure AbsT where
  n : Nat
  st : CtxT SState
  jr : List Slot
  nextG : Nat

/-- The groups of a list, as a bit set. -/
def grpMask : List Nat → Nat
  | [] => 0
  | g :: gs => (1 <<< g) ||| grpMask gs

theorem grpMask_testBit (g : Nat) : ∀ gs : List Nat, (grpMask gs).testBit g = true ↔ g ∈ gs
  | [] => by simp [grpMask]
  | g' :: gs => by
    simp only [grpMask, Nat.testBit_or, Bool.or_eq_true, List.mem_cons]
    rw [grpMask_testBit g gs]
    simp [Nat.one_shiftLeft, Nat.testBit_two_pow, eq_comm]

/-- `panicOK` on the tree: every group a slot carries is one the journal
    covers, as an inclusion of bit sets. -/
def panicOKT (t : AbsT) : Bool :=
  let jrNoRel := t.jr.all fun s =>
    match t.st.get s with
    | some .rel => false
    | some _ => true
    | none => false
  let jrGrps := t.jr.filterMap fun s => (t.st.get s).bind SState.grp?
  let noDupGrp := noDupB jrGrps
  let allCovered := (grpsT t.st &&& grpMask jrGrps) == grpsT t.st
  jrNoRel && noDupGrp && allCovered

/-- One abstract step, on the tree: `stepAbs`, case for case. -/
def stepAbsT (t : AbsT) : JOp → Option AbsT
  | .new s =>
    if s < t.n && canOverwriteT t.st s then
      some ⟨t.n, t.st.set s (some (.live t.nextG)), t.jr, t.nextG + 1⟩
    else none
  | .put s =>
    if s < t.n && canOverwriteT t.st s then
      some ⟨t.n, t.st.set s (some .empty), t.jr, t.nextG⟩
    else none
  | .lent s =>
    if s < t.n && canOverwriteT t.st s then
      some ⟨t.n, t.st.set s (some .lent), t.jr, t.nextG⟩
    else none
  | .clr s =>
    match t.st.get s with
    | some .empty | some .cleared | some .lent => some t
    | some (.live g) | some (.maybe g _) =>
      some ⟨t.n, killGrpExceptT t.st s g .cleared, t.jr, t.nextG⟩
    | _ => none
  | .sink s =>
    match t.st.get s with
    | some (.live g) => some ⟨t.n, killGrpT g t.st, t.jr, t.nextG⟩
    | _ => none
  | .copy d s =>
    if d < t.n && canOverwriteT t.st d then
      match t.st.get s with
      | some x => some ⟨t.n, t.st.set d (some x), t.jr, t.nextG⟩
      | none => none
    else none
  | .off s =>
    match t.st.get s with
    | some .empty => some t
    | some .cleared | some .rel | some .lent => some ⟨t.n, t.st.set s (some .cleared), t.jr, t.nextG⟩
    | some (.live g) | some (.maybe g _) =>
      if hasOtherGrpT t.st s g then
        some ⟨t.n, t.st.set s (some .cleared), t.jr, t.nextG⟩
      else none
    | none => none
  | .drop s =>
    match t.st.get s with
    | some .empty | some .cleared | some .lent => some t
    | some (.live g) | some (.maybe g _) =>
      some ⟨t.n, killGrpT g t.st, t.jr, t.nextG⟩
    | _ => none
  | .dropForce s =>
    match t.st.get s with
    | some (.live g) => some ⟨t.n, killGrpT g t.st, t.jr, t.nextG⟩
    | _ => none
  | .read s =>
    match t.st.get s with
    | some .empty | some .lent | some (.live _) | some (.maybe _ true) => some t
    | _ => none
  | .jpush s f =>
    if s < t.n && f == s && !t.jr.contains s then
      some ⟨t.n, t.st, s :: t.jr, t.nextG⟩
    else none
  | .jforget s =>
    if s < t.n then
      some ⟨t.n, t.st, t.jr.filter (· != s), t.nextG⟩
    else none
  | .panicPt =>
    if panicOKT t then some t else none

/-- A block's operations, on the tree. -/
def stepBlockT : List JOp → AbsT → Option AbsT
  | [], t => some t
  | o :: os, t =>
    match stepAbsT t o with
    | some t' => stepBlockT os t'
    | none => none

/-- The slots of a list as a tree, from slot `i` on. -/
def stOfList : List SState → Nat → CtxT SState
  | [], _ => .empty
  | x :: xs, i => (stOfList xs (i + 1)).set i (some x)

theorem stOfList_get : ∀ (xs : List SState) (i k : Nat),
    (stOfList xs i).get k = if k < i then none else xs[k - i]?
  | [], i, k => by simp [stOfList, CtxT.get_empty]
  | x :: xs, i, k => by
    simp only [stOfList, CtxT.get_set, stOfList_get xs (i + 1) k]
    by_cases h1 : k = i
    · subst h1; simp
    · by_cases h2 : k < i
      · have h3 : k < i + 1 := by omega
        simp [h1, h2, h3]
      · have h3 : ¬ k < i + 1 := by omega
        have h4 : k - i = (k - (i + 1)) + 1 := by omega
        simp [h1, h2, h3, h4]

def AbsT.ofAbs (a : Abs) : AbsT := ⟨a.st.length, stOfList a.st 0, a.jr, a.nextG⟩

def AbsT.toAbs (t : AbsT) : Abs :=
  ⟨(List.range t.n).map fun s => (t.st.get s).getD .empty, t.jr, t.nextG⟩

/-- The tree state is the list state: the same slots, journal and next group. -/
structure AbsT.Rel (t : AbsT) (a : Abs) : Prop where
  n : t.n = a.st.length
  get : ∀ s, t.st.get s = a.st[s]?
  jr : t.jr = a.jr
  nextG : t.nextG = a.nextG

theorem AbsT.rel_ofAbs (a : Abs) : (AbsT.ofAbs a).Rel a :=
  ⟨rfl, fun s => by simp [AbsT.ofAbs, stOfList_get], rfl, rfl⟩

theorem AbsT.toAbs_of_rel {t : AbsT} {a : Abs} (h : t.Rel a) : t.toAbs = a := by
  obtain ⟨st, jr, ng⟩ := a
  unfold AbsT.toAbs
  have hst : ((List.range t.n).map fun s => (t.st.get s).getD .empty) = st := by
    apply List.ext_getElem?
    intro k
    simp only [List.getElem?_map, h.get]
    have hn : t.n = st.length := h.n
    by_cases hk : k < st.length
    · have hk' : k < t.n := by omega
      simp [List.getElem?_range hk', List.getElem?_eq_getElem hk]
    · have hk' : ¬ k < t.n := by omega
      have h1 : (List.range t.n)[k]? = none := by simp; omega
      have h2 : st[k]? = none := by simp; omega
      simp [h1, h2]
  have hj : t.jr = jr := h.jr
  have hg : t.nextG = ng := h.nextG
  rw [hst, hj, hg]

theorem hasOtherGrpT_eq {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) (s g : Nat) :
    hasOtherGrpT T s g = hasOtherGrp l s g := by
  rw [Bool.eq_iff_iff]
  unfold hasOtherGrpT hasOtherGrp
  rw [grpsT_testBit]
  simp only [CtxT.get_set, List.any_eq_true, List.mem_range, Bool.and_eq_true, bne_iff_ne, ne_eq, beq_iff_eq]
  constructor
  · rintro ⟨k, x, hk, hx⟩
    by_cases hks : k = s
    · simp [hks] at hk
    · simp only [hks, ↓reduceIte] at hk
      rw [h k] at hk
      have hlt : k < l.length := (List.getElem?_eq_some_iff.mp hk).1
      exact ⟨k, hlt, hks, by rw [hk]; exact hx⟩
  · rintro ⟨k, hlt, hks, hb⟩
    cases hk : l[k]? with
    | none => rw [hk] at hb; cases hb
    | some x => rw [hk] at hb; exact ⟨k, x, by simp [hks, h k, hk], hb⟩

theorem canOverwriteT_eq {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) (s : Nat) :
    canOverwriteT T s = canOverwrite l s := by
  unfold canOverwriteT canOverwrite
  rw [h s]
  cases l[s]? with
  | none => rfl
  | some x => cases x <;> simp [hasOtherGrpT_eq h]

theorem rel_get_set {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) {s : Nat}
    (hs : s < l.length) (x : SState) : ∀ k, (T.set s (some x)).get k = (l.set s x)[k]? := by
  intro k
  rw [CtxT.get_set, List.getElem?_set]
  by_cases hk : k = s
  · subst hk; simp [hs]
  · have hk' : ¬ s = k := fun e => hk e.symm
    simp [hk, hk', h k]

theorem rel_get_killGrp {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) (g : Nat) :
    ∀ k, (killGrpT g T).get k = (killGrp l g)[k]? := by
  intro k
  rw [killGrpT_get, h k]
  unfold killGrp
  rw [List.getElem?_map]

theorem rel_get_killGrpExcept {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) {s : Nat}
    (hs : s < l.length) (g : Nat) (ns : SState) :
    ∀ k, (killGrpExceptT T s g ns).get k = (killGrpExcept l s g ns)[k]? := by
  intro k
  unfold killGrpExceptT killGrpExcept
  rw [CtxT.get_set, killGrpT_get, h k, List.getElem?_map]
  by_cases hk : k < l.length
  · rw [List.getElem?_range hk]
    by_cases hks : k = s
    · subst hks; simp
    · have hx := List.getElem?_eq_getElem hk
      simp [hks, hx]
  · have h1 : (List.range l.length)[k]? = none := by simp; omega
    have h2 : l[k]? = none := by simp; omega
    have hks : k ≠ s := by omega
    simp [h1, h2, hks]

theorem covered_eq {T : CtxT SState} {l : List SState} (h : ∀ k, T.get k = l[k]?) (gs : List Nat) :
    ((grpsT T &&& grpMask gs) == grpsT T) =
      (List.range l.length).all fun s =>
        match l[s]?.bind SState.grp? with
        | none => true
        | some g => gs.contains g := by
  rw [Bool.eq_iff_iff]
  simp only [beq_iff_eq, List.all_eq_true, List.mem_range]
  constructor
  · intro he s hs
    cases hg : l[s]?.bind SState.grp? with
    | none => rfl
    | some g =>
      have hx : ∃ x, l[s]? = some x ∧ x.grp? = some g := by
        cases hl : l[s]? with
        | none => rw [hl] at hg; cases hg
        | some x => rw [hl] at hg; exact ⟨x, rfl, hg⟩
      obtain ⟨x, hl, hxg⟩ := hx
      have hb : (grpsT T).testBit g = true := (grpsT_testBit g T).mpr ⟨s, x, by rw [h s]; exact hl, hxg⟩
      rw [← he, Nat.testBit_and, Bool.and_eq_true] at hb
      exact List.contains_iff_mem.mpr ((grpMask_testBit g gs).mp hb.2)
  · intro hall
    apply Nat.eq_of_testBit_eq
    intro g
    rw [Nat.testBit_and]
    cases hb : (grpsT T).testBit g with
    | false => simp
    | true =>
      obtain ⟨k, x, hk, hx⟩ := (grpsT_testBit g T).mp hb
      rw [h k] at hk
      have hlt := (List.getElem?_eq_some_iff.mp hk).1
      have hc := hall k hlt
      rw [hk] at hc
      have hc' : gs.contains g = true := by
        have : (some x).bind SState.grp? = some g := hx
        rw [this] at hc; exact hc
      simp [(grpMask_testBit g gs).mpr (List.contains_iff_mem.mp hc')]

theorem panicOKT_eq {t : AbsT} {a : Abs} (h : t.Rel a) : panicOKT t = panicOK a := by
  unfold panicOKT panicOK
  simp only [h.get, h.jr, covered_eq h.get] <;> rfl

theorem rel_killGrp {t : AbsT} {a : Abs} (h : t.Rel a) (g : Nat) :
    (AbsT.mk t.n (killGrpT g t.st) t.jr t.nextG).Rel ⟨killGrp a.st g, a.jr, a.nextG⟩ :=
  ⟨by simp [h.n, killGrp], rel_get_killGrp h.get g, h.jr, h.nextG⟩

theorem rel_set {t : AbsT} {a : Abs} (h : t.Rel a) {s : Nat} (hs : s < a.st.length) (x : SState) :
    (AbsT.mk t.n (t.st.set s (some x)) t.jr t.nextG).Rel ⟨a.st.set s x, a.jr, a.nextG⟩ :=
  ⟨by simp [h.n], rel_get_set h.get hs x, h.jr, h.nextG⟩

theorem rel_killGrpExcept {t : AbsT} {a : Abs} (h : t.Rel a) {s : Nat} (hs : s < a.st.length) (g : Nat)
    (ns : SState) :
    (AbsT.mk t.n (killGrpExceptT t.st s g ns) t.jr t.nextG).Rel ⟨killGrpExcept a.st s g ns, a.jr, a.nextG⟩ :=
  ⟨by simp [h.n, killGrpExcept], rel_get_killGrpExcept h.get hs g ns, h.jr, h.nextG⟩

theorem stepAbsT_rel {t : AbsT} {a : Abs} (h : t.Rel a) (o : JOp) :
    match stepAbsT t o, stepAbs a o with
    | some t', some a' => t'.Rel a'
    | none, none => True
    | _, _ => False := by
  have hco := canOverwriteT_eq h.get
  have hho := hasOtherGrpT_eq h.get
  have hn := h.n
  have hlt : ∀ {s : Nat} {x : SState}, a.st[s]? = some x → s < a.st.length :=
    fun hs => (List.getElem?_eq_some_iff.mp hs).1
  cases o with
  | new s =>
    simp only [stepAbsT, stepAbs, hn, hco]
    by_cases hc : (decide (s < a.st.length) && canOverwrite a.st s) = true
    · simp only [hc, ↓reduceIte]
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      exact ⟨by simp, by rw [h.nextG]; exact rel_get_set h.get hc.1 _, h.jr, by simp [h.nextG]⟩
    · simp only [hc] <;> trivial
  | put s =>
    simp only [stepAbsT, stepAbs, hn, hco]
    by_cases hc : (decide (s < a.st.length) && canOverwrite a.st s) = true
    · simp only [hc, ↓reduceIte]
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      exact hn ▸ rel_set h hc.1 _
    · simp only [hc] <;> trivial
  | lent s =>
    simp only [stepAbsT, stepAbs, hn, hco]
    by_cases hc : (decide (s < a.st.length) && canOverwrite a.st s) = true
    · simp only [hc, ↓reduceIte]
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      exact hn ▸ rel_set h hc.1 _
    · simp only [hc] <;> trivial
  | clr s =>
    simp only [stepAbsT, stepAbs, h.get]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | empty => exact h
      | cleared => exact h
      | lent => exact h
      | rel => trivial
      | live g => exact rel_killGrpExcept h (hlt hs) g _
      | maybe g rd => exact rel_killGrpExcept h (hlt hs) g _
  | sink s =>
    simp only [stepAbsT, stepAbs, h.get]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | live g => exact rel_killGrp h g
      | _ => trivial
  | copy d s =>
    simp only [stepAbsT, stepAbs, hn, hco, h.get]
    by_cases hc : (decide (d < a.st.length) && canOverwrite a.st d) = true
    · simp only [hc, ↓reduceIte]
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      cases hs : a.st[s]? with
      | none => trivial
      | some x => exact hn ▸ rel_set h hc.1 x
    · simp only [hc] <;> trivial
  | off s =>
    simp only [stepAbsT, stepAbs, h.get, hho]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | empty => exact h
      | cleared => exact rel_set h (hlt hs) _
      | rel => exact rel_set h (hlt hs) _
      | lent => exact rel_set h (hlt hs) _
      | live g =>
        by_cases hc : hasOtherGrp a.st s g = true
        · simp only [hc, ↓reduceIte]; exact rel_set h (hlt hs) _
        · simp only [hc, Bool.false_eq_true, ↓reduceIte] <;> trivial
      | maybe g rd =>
        by_cases hc : hasOtherGrp a.st s g = true
        · simp only [hc, ↓reduceIte]; exact rel_set h (hlt hs) _
        · simp only [hc, Bool.false_eq_true, ↓reduceIte] <;> trivial
  | drop s =>
    simp only [stepAbsT, stepAbs, h.get]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | empty => exact h
      | cleared => exact h
      | lent => exact h
      | rel => trivial
      | live g => exact rel_killGrp h g
      | maybe g rd => exact rel_killGrp h g
  | dropForce s =>
    simp only [stepAbsT, stepAbs, h.get]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | live g => exact rel_killGrp h g
      | _ => trivial
  | read s =>
    simp only [stepAbsT, stepAbs, h.get]
    cases hs : a.st[s]? with
    | none => trivial
    | some x =>
      cases x with
      | empty => exact h
      | lent => exact h
      | live g => exact h
      | maybe g rd => cases rd <;> first | exact h | trivial
      | _ => trivial
  | jpush s f =>
    simp only [stepAbsT, stepAbs, hn, h.jr]
    by_cases hc : (decide (s < a.st.length) && f == s && !a.jr.contains s) = true
    · simp only [hc, ↓reduceIte]; exact ⟨rfl, h.get, rfl, h.nextG⟩
    · simp only [hc] <;> trivial
  | jforget s =>
    simp only [stepAbsT, stepAbs, hn, h.jr]
    by_cases hc : s < a.st.length
    · simp only [hc, ↓reduceIte]; exact ⟨rfl, h.get, rfl, h.nextG⟩
    · simp only [hc] <;> trivial
  | panicPt =>
    simp only [stepAbsT, stepAbs, panicOKT_eq h]
    by_cases hc : panicOK a = true
    · simp only [hc, ↓reduceIte]; exact h
    · simp only [hc] <;> trivial

theorem stepBlockT_rel : ∀ (ops : List JOp) {t : AbsT} {a : Abs}, t.Rel a →
    match stepBlockT ops t, stepBlock ops a with
    | some t', some a' => t'.Rel a'
    | none, none => True
    | _, _ => False
  | [], t, a, h => h
  | o :: os, t, a, h => by
    have h1 := stepAbsT_rel h o
    simp only [stepBlockT, stepBlock]
    cases ht : stepAbsT t o with
    | none =>
      cases ha : stepAbs a o with
      | none => trivial
      | some a' => rw [ht, ha] at h1; exact h1.elim
    | some t' =>
      cases ha : stepAbs a o with
      | none => rw [ht, ha] at h1; exact h1.elim
      | some a' => rw [ht, ha] at h1; exact stepBlockT_rel os h1

/-- A block's operations, stepped on the tree and read back. -/
def stepBlockF (ops : List JOp) (a : Abs) : Option Abs :=
  (stepBlockT ops (AbsT.ofAbs a)).map AbsT.toAbs

/-- ... which is `stepBlock`. -/
theorem stepBlockF_eq (ops : List JOp) (a : Abs) : stepBlockF ops a = stepBlock ops a := by
  have h := stepBlockT_rel ops (AbsT.rel_ofAbs a)
  unfold stepBlockF
  cases ht : stepBlockT ops (AbsT.ofAbs a) with
  | none =>
    cases ha : stepBlock ops a with
    | none => rfl
    | some a' => rw [ht, ha] at h; exact h.elim
  | some t' =>
    cases ha : stepBlock ops a with
    | none => rw [ht, ha] at h; exact h.elim
    | some a' => rw [ht, ha] at h; simp [AbsT.toAbs_of_rel h]


/-- The largest group number a block stepped from `a` can meet: one its
    slots carry, or one of the `ops.length` groups `.new` may number from
    `a.nextG` on. -/
def grpBound (ops : List JOp) (a : Abs) : Nat :=
  max (a.nextG + ops.length) (a.st.foldl (fun m x => match x.grp? with | some g => max m g | none => m) 0)

/-- The block step `checkCFGF` takes: the tree's for a block of 8
    operations or more, the list's for a shorter one. Building the tree and
    reading it back costs about the number of slots times its bit length,
    and a list step about the number of slots, so the tree pays from about
    that many operations on (a function of many blocks of one operation each
    would pay it at every block). The tree's group sets are numbers with one
    bit for each group number, so a block whose groups may number past
    2^16 (`grpBound`: a witness may count its groups from anywhere) keeps the
    list too, whose cost does not grow with the numbers. Both are
    `stepBlock` (`stepBlockF_eq`). -/
def stepBlockH (ops : List JOp) (a : Abs) : Option Abs :=
  if ops.length < 8 || 65536 < grpBound ops a then stepBlock ops a else stepBlockF ops a

theorem stepBlockH_eq (ops : List JOp) (a : Abs) : stepBlockH ops a = stepBlock ops a := by
  unfold stepBlockH
  split
  · rfl
  · exact stepBlockF_eq ops a

/-! ## The edge subsumption on bit sets (AGORA-1098)

`subAbs` pairs the groups of the two states (`pairGrps`) and then asks of
that list, for every pair of pairs, whether it is one-to-one
(`mapInjective`), and, for each slot, whether a pair is in it or ends in a
group (`subSlot`'s `ps.any`): the kernel walks the list each time, so an
edge costs the square of the slots. `subAbsF` keeps the pairing as two
numbers, the pair `(a, b)` as bit `a * W + b` and its transpose
(`pairBits`), whose bit operations the kernel runs natively: a pair is one
`testBit`, "some pair ends in `gb`" a non-empty row (`rowOf`), and the
map is one-to-one when every pair's row, and its transpose's, is its own
bit (`injB`). `W` is the larger next group number of the two states; past
256 a set would pass 256² bits, and `subAbs` itself is taken, as it is
when a pair's group is not below `W`. `subAbsF_eq` says
it is `subAbs`, so `checkCFGF` stays `checkCFG` (`checkCFGF_eq`). -/

/-- A pair of `pairGrps` pairs a group of the one list with a group of the other. -/
theorem pairGrps_mem : ∀ {xs ys : List SState} {p : Nat × Nat}, p ∈ pairGrps xs ys →
    (∃ x ∈ xs, x.grp? = some p.1) ∧ (∃ y ∈ ys, y.grp? = some p.2)
  | [], _, _, h => by simp [pairGrps] at h
  | _ :: _, [], _, h => by simp [pairGrps] at h
  | x :: xs, y :: ys, p, h => by
    unfold pairGrps at h
    split at h
    · rename_i ga gb hx hy
      rcases List.mem_cons.mp h with rfl | h
      · exact ⟨⟨x, by simp, hx⟩, ⟨y, by simp, hy⟩⟩
      · obtain ⟨⟨x', hx', h1⟩, ⟨y', hy', h2⟩⟩ := pairGrps_mem h
        exact ⟨⟨x', by simp [hx'], h1⟩, ⟨y', by simp [hy'], h2⟩⟩
    · obtain ⟨⟨x', hx', h1⟩, ⟨y', hy', h2⟩⟩ := pairGrps_mem h
      exact ⟨⟨x', by simp [hx'], h1⟩, ⟨y', by simp [hy'], h2⟩⟩

/-- A set of pairs as bits: the pair `(a, b)` is bit `a * W + b`. -/
def pairBits (W : Nat) : List (Nat × Nat) → Nat
  | [] => 0
  | p :: ps => (1 <<< (p.1 * W + p.2)) ||| pairBits W ps

theorem pairBits_testBit (W : Nat) (k : Nat) : ∀ ps : List (Nat × Nat),
    (pairBits W ps).testBit k = true ↔ ∃ p ∈ ps, p.1 * W + p.2 = k
  | [] => by simp [pairBits]
  | p :: ps => by
    simp only [pairBits, Nat.testBit_or, Bool.or_eq_true, List.mem_cons, exists_eq_or_imp]
    rw [pairBits_testBit W k ps]
    simp [Nat.one_shiftLeft, Nat.testBit_two_pow, eq_comm]

/-- Below `W`, a bit number names one pair. -/
theorem idx_inj {W a b a' b' : Nat} (hb : b < W) (hb' : b' < W) (h : a * W + b = a' * W + b') :
    a = a' ∧ b = b' := by
  have hW : 0 < W := by omega
  have m1 : (a * W + b) % W = b := by
    rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hb]
  have m2 : (a' * W + b') % W = b' := by
    rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hb']
  have d1 : (a * W + b) / W = a := by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hW, Nat.div_eq_of_lt hb, Nat.zero_add]
  have d2 : (a' * W + b') / W = a' := by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hW, Nat.div_eq_of_lt hb', Nat.zero_add]
  exact ⟨by rw [← d1, ← d2, h], by rw [← m1, ← m2, h]⟩

theorem pairBits_mem {W a b : Nat} {ps : List (Nat × Nat)} (hb : b < W)
    (hps : ∀ p ∈ ps, p.2 < W) : (pairBits W ps).testBit (a * W + b) = true ↔ (a, b) ∈ ps := by
  rw [pairBits_testBit]
  constructor
  · rintro ⟨p, hp, he⟩
    obtain ⟨h1, h2⟩ := idx_inj (hps p hp) hb he
    rw [← h1, ← h2]; exact hp
  · intro h; exact ⟨(a, b), h, rfl⟩

/-- Row `a` of a pair set: the bits `b < W` of the pairs `(a, b)`. -/
def rowOf (M W a : Nat) : Nat := (M >>> (a * W)) % 2 ^ W

theorem rowOf_testBit (M W a i : Nat) :
    (rowOf M W a).testBit i = (decide (i < W) && M.testBit (a * W + i)) := by
  simp [rowOf, Nat.testBit_mod_two_pow, Nat.testBit_shiftRight]

/-- A row is empty exactly when no pair of the set starts there. -/
theorem rowOf_eq_zero {W a : Nat} {ps : List (Nat × Nat)} (hps : ∀ p ∈ ps, p.2 < W) :
    rowOf (pairBits W ps) W a = 0 ↔ ∀ p ∈ ps, p.1 ≠ a := by
  constructor
  · intro h p hp e
    have := congrArg (fun x => x.testBit p.2) h
    simp only [rowOf_testBit, Nat.zero_testBit, hps p hp, decide_true, Bool.true_and] at this
    have hm := (pairBits_mem (a := a) (hps p hp) hps).mpr (by rw [← e]; exact hp)
    rw [hm] at this; cases this
  · intro h
    apply Nat.eq_of_testBit_eq
    intro i
    simp only [rowOf_testBit, Nat.zero_testBit]
    by_cases hi : i < W
    · simp only [hi, decide_true, Bool.true_and]
      cases hb : (pairBits W ps).testBit (a * W + i) with
      | false => rfl
      | true => exact absurd rfl (h (a, i) ((pairBits_mem hi hps).mp hb))
    · simp [hi]

/-- A row is the one bit `b` exactly when `(a, b)` is the set's only pair starting at `a`. -/
theorem rowOf_eq_bit {W a b : Nat} {ps : List (Nat × Nat)} (hb : b < W) (hps : ∀ p ∈ ps, p.2 < W) :
    rowOf (pairBits W ps) W a = 1 <<< b ↔ ∀ i < W, ((a, i) ∈ ps ↔ i = b) := by
  constructor
  · intro h i hi
    have := congrArg (fun x => x.testBit i) h
    simp only [rowOf_testBit, hi, decide_true, Bool.true_and, Nat.one_shiftLeft,
      Nat.testBit_two_pow] at this
    rw [← pairBits_mem hi hps, this]
    simp [eq_comm]
  · intro h
    apply Nat.eq_of_testBit_eq
    intro i
    simp only [rowOf_testBit, Nat.one_shiftLeft, Nat.testBit_two_pow]
    by_cases hi : i < W
    · simp only [hi, decide_true, Bool.true_and]
      have := h i hi
      cases hm : (pairBits W ps).testBit (a * W + i) with
      | false =>
        have : ¬ (a, i) ∈ ps := fun hp => by rw [(pairBits_mem hi hps).mpr hp] at hm; cases hm
        simp only [Bool.false_eq, decide_eq_false_iff_not]
        intro e; subst e; exact this ((h b hb).mpr rfl)
      | true =>
        have hp := (pairBits_mem hi hps).mp hm
        simp [((h i hi).mp hp)]
    · simp only [hi, decide_false, Bool.false_and, Bool.false_eq, decide_eq_false_iff_not]
      omega

/-- `mapInjective` on bit sets: every pair's row, and its transpose's, is its own bit. -/
def injB (W F B : Nat) (ps : List (Nat × Nat)) : Bool :=
  ps.all fun p => rowOf F W p.1 == 1 <<< p.2 && rowOf B W p.2 == 1 <<< p.1

theorem beq_beq_iff (a b c d : Nat) : ((a == b) == (c == d)) = true ↔ (a = b ↔ c = d) := by
  cases hab : (a == b) <;> cases hcd : (c == d) <;> simp_all [beq_iff_eq, beq_eq_false_iff_ne]

theorem mapInjective_iff (ps : List (Nat × Nat)) :
    mapInjective ps = true ↔ ∀ p ∈ ps, ∀ q ∈ ps, (p.1 = q.1 ↔ p.2 = q.2) := by
  simp only [mapInjective, List.all_eq_true, beq_beq_iff]

theorem injB_eq {W : Nat} {ps : List (Nat × Nat)} (hps : ∀ p ∈ ps, p.1 < W ∧ p.2 < W) :
    injB W (pairBits W ps) (pairBits W (ps.map Prod.swap)) ps = mapInjective ps := by
  have h2 : ∀ p ∈ ps, p.2 < W := fun p hp => (hps p hp).2
  have h1 : ∀ p ∈ ps.map Prod.swap, p.2 < W := by
    intro p hp
    obtain ⟨q, hq, rfl⟩ := List.mem_map.mp hp
    exact (hps q hq).1
  apply Bool.eq_iff_iff.mpr
  rw [mapInjective_iff]
  simp only [injB, List.all_eq_true, Bool.and_eq_true, beq_iff_eq]
  constructor
  · intro h p hp q hq
    obtain ⟨hF, hB⟩ := h p hp
    rw [rowOf_eq_bit (hps p hp).2 h2] at hF
    rw [rowOf_eq_bit (hps p hp).1 h1] at hB
    constructor
    · intro e
      exact ((hF q.2 (hps q hq).2).mp (by rw [e]; exact hq)).symm
    · intro e
      exact ((hB q.1 (hps q hq).1).mp (List.mem_map.mpr ⟨q, hq, by simp [Prod.swap, e]⟩)).symm
  · intro h p hp
    refine ⟨(rowOf_eq_bit (hps p hp).2 h2).mpr fun i _ => ?_,
      (rowOf_eq_bit (hps p hp).1 h1).mpr fun i _ => ?_⟩
    · constructor
      · intro hq; exact ((h p hp (p.1, i) hq).mp rfl).symm
      · rintro rfl; exact hp
    · constructor
      · intro hq
        obtain ⟨q, hq, he⟩ := List.mem_map.mp hq
        simp only [Prod.swap, Prod.mk.injEq] at he
        rw [← he.2]; exact ((h p hp q hq).mpr he.1.symm).symm
      · rintro rfl; exact List.mem_map.mpr ⟨p, hp, rfl⟩

/-- `subSlot` on bit sets: a pair is one bit of `F`, and "some pair ends in `gb`"
    is a non-empty row of the transpose `B`. -/
def subSlotB (W F B : Nat) : SState → SState → Bool
  | .empty, .empty => true
  | .empty, .cleared => true
  | .empty, .rel => true
  | .empty, .maybe gb _ => rowOf B W gb == 0
  | .cleared, .cleared => true
  | .cleared, .rel => true
  | .cleared, .maybe gb false => rowOf B W gb == 0
  | .rel, .rel => true
  | .lent, .lent => true
  | .lent, .cleared => true
  | .lent, .maybe gb _ => rowOf B W gb == 0
  | .live ga, .live gb => F.testBit (ga * W + gb)
  | .live ga, .maybe gb _ => F.testBit (ga * W + gb)
  | .maybe ga rd1, .maybe gb rd2 => (!rd2 || rd1) && F.testBit (ga * W + gb)
  | _, _ => false

theorem subSlotB_eq {W : Nat} {ps : List (Nat × Nat)} (hps : ∀ p ∈ ps, p.1 < W ∧ p.2 < W)
    {x y : SState} (hy : ∀ g, y.grp? = some g → g < W) :
    subSlotB W (pairBits W ps) (pairBits W (ps.map Prod.swap)) x y = subSlot ps x y := by
  have h2 : ∀ p ∈ ps, p.2 < W := fun p hp => (hps p hp).2
  have h1 : ∀ p ∈ ps.map Prod.swap, p.2 < W := by
    intro p hp
    obtain ⟨q, hq, rfl⟩ := List.mem_map.mp hp
    exact (hps q hq).1
  -- "no pair ends in gb"
  have hnone : ∀ gb, (rowOf (pairBits W (ps.map Prod.swap)) W gb == 0) = !(ps.any fun p => p.2 == gb) := by
    intro gb
    apply Bool.eq_iff_iff.mpr
    simp only [beq_iff_eq, rowOf_eq_zero h1, Bool.not_eq_true', List.any_eq_false, beq_iff_eq]
    constructor
    · intro h p hp e
      exact h (p.2, p.1) (List.mem_map.mpr ⟨p, hp, rfl⟩) e
    · intro h q hq e
      obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
      exact h p hp e
  -- "the pair (ga, gb) is in"
  have hpair : ∀ ga gb, gb < W → (pairBits W ps).testBit (ga * W + gb) = ps.any (fun p => p.1 == ga && p.2 == gb) := by
    intro ga gb hgb
    apply Bool.eq_iff_iff.mpr
    rw [pairBits_mem hgb h2]
    simp only [List.any_eq_true, Bool.and_eq_true, beq_iff_eq]
    constructor
    · intro h; exact ⟨(ga, gb), h, rfl, rfl⟩
    · rintro ⟨p, hp, rfl, rfl⟩; exact hp
  cases x <;> cases y <;> (try cases ‹Bool›) <;> (try cases ‹Bool›) <;>
    simp only [subSlotB, subSlot, hnone, Bool.not_true, Bool.not_false, Bool.true_or,
      Bool.false_or, Bool.true_and, Bool.false_and] <;>
    rw [hpair _ _ (hy _ rfl)]

theorem zipWith_congr_mem {α β γ : Type} {f g : α → β → γ} : ∀ (xs : List α) (ys : List β),
    (∀ x ∈ xs, ∀ y ∈ ys, f x y = g x y) → List.zipWith f xs ys = List.zipWith g xs ys
  | [], _, _ => by simp
  | _ :: _, [], _ => by simp
  | x :: xs, y :: ys, h => by
    simp only [List.zipWith_cons_cons]
    rw [h x (by simp) y (by simp),
      zipWith_congr_mem xs ys (fun x' hx y' hy => h x' (by simp [hx]) y' (by simp [hy]))]

/-- `subAbs` with the group pairing as bit sets (`pairBits`) of row width
    `W`, the larger next group number of the two states. Both groups of
    every pair are asked below `W` here, in a pass over the pairs alone,
    before a set is built, so a set never passes `W²` bits. When a pair's
    group is not, or `W` passes 256 (a set would pass 256² bits), `subAbs`
    itself, which answers without a set. -/
def subAbsF (a b : Abs) : Bool :=
  let W := max a.nextG b.nextG
  let ps := pairGrps a.st b.st
  if W ≤ 256 && ps.all (fun p => p.1 < W && p.2 < W) then
    let F := pairBits W ps
    let B := pairBits W (ps.map Prod.swap)
    a.st.length == b.st.length &&
    a.jr == b.jr &&
    injB W F B ps &&
    (List.zipWith (subSlotB W F B) a.st b.st).all id &&
    b.st.all fun y => match y.grp? with | some gb => gb < b.nextG | none => true
  else subAbs a b

/-- ... which is `subAbs`: where the last part fails both are false, and
    where it holds every pair is below `W` in both groups, so a bit is a
    pair. -/
theorem subAbsF_eq (a b : Abs) : subAbsF a b = subAbs a b := by
  unfold subAbsF subAbs
  dsimp only
  split
  · rename_i hg
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at hg
    obtain ⟨-, hpw⟩ := hg
    cases hlast : (b.st.all fun y => match y.grp? with | some gb => gb < b.nextG | none => true) with
    | false => simp only [Bool.and_false]
    | true =>
      have hyb : ∀ y ∈ b.st, ∀ g, y.grp? = some g → g < b.nextG := by
        intro y hy g hg
        have := List.all_eq_true.mp hlast y hy
        rw [hg] at this
        simpa using this
      have hps : ∀ p ∈ pairGrps a.st b.st,
          p.1 < max a.nextG b.nextG ∧ p.2 < max a.nextG b.nextG := hpw
      rw [injB_eq hps, zipWith_congr_mem a.st b.st (fun x _ y hy =>
        subSlotB_eq hps (fun g hg => by have := hyb y hy g hg; omega))]
  · rfl

/-- `checkCFG` with each block stepped by `stepBlockH` and each edge checked by `subAbsF`. -/
def checkCFGF (n : Nat) (cfg : CFG) (invs : List Abs) : Bool :=
  cfg.length > 0 &&
  invs.length == cfg.length &&
  match invs[0]? with
  | none => false
  | some inv0 =>
    subAbsF (Abs.init n) inv0 &&
    (List.range cfg.length).all fun i =>
      match cfg[i]?, invs[i]? with
      | some blk, some inv =>
        match stepBlockH blk.ops inv with
        | none => false
        | some post =>
          if blk.succs.isEmpty then
            if blk.isRet then retOK post else true
          else blk.succs.all fun j =>
            match invs[j]? with
            | some invJ => subAbsF post invJ
            | none => false
      | _, _ => false

/-- ... which is `checkCFG`: the same graphs accepted, the same refused. -/
theorem checkCFGF_eq (n : Nat) (cfg : CFG) (invs : List Abs) : checkCFGF n cfg invs = checkCFG n cfg invs := by
  unfold checkCFGF checkCFG
  simp only [stepBlockH_eq, subAbsF_eq]

/-! ## Soundness proof of `checkCFG` -/

/-- Agreement of a single slot `s` with its abstract state under group map `gBlk`. -/
def SlotAgrees (gBlk : Nat → Option Nat) (fr : Fr) (_live lentB : List Nat) (s : Slot) : SState → Prop
  | .empty => fr.flg s = false ∧ fr.val s = none
  | .cleared => fr.flg s = false
  | .rel => True
  | .lent => fr.flg s = false ∧ ∃ b, b ∈ lentB ∧ fr.val s = some b
  | .live g => ∃ b, gBlk g = some b ∧ fr.val s = some b ∧ fr.flg s = true
  | .maybe g rd =>
    match gBlk g with
    | some b => fr.val s = some b ∧ fr.flg s = true
    | none => fr.flg s = false ∧ (rd = true → ∀ b, fr.val s = some b → b ∈ lentB)

/-- Soundness invariant linking abstract state `abs` to concrete state `st`. -/
structure AbsInv (abs : Abs) (st : JState) : Type where
  gBlk : Nat → Option Nat
  valMade : ∀ s b, st.fr.val s = some b → b < st.fr.next
  liveMade : ∀ b, b ∈ st.live → b < st.fr.next
  lentMade : ∀ b, b ∈ st.lentB → b < st.fr.next
  disj : ∀ b, b ∈ st.live → b ∉ st.lentB
  nodup : st.live.Nodup
  gBlkLive : ∀ g b, gBlk g = some b → b ∈ st.live ∧ g < abs.nextG
  gBlkInj : ∀ g1 g2 b, gBlk g1 = some b → gBlk g2 = some b → g1 = g2
  held : ∀ b, b ∈ st.live → ∃ (s : Nat) (g : Nat), abs.st[s]?.bind SState.grp? = some g ∧ gBlk g = some b
  grpBound : ∀ (s : Nat) (g : Nat), abs.st[s]?.bind SState.grp? = some g → g < abs.nextG
  slots : ∀ (s : Nat) x, abs.st[s]? = some x → SlotAgrees gBlk st.fr st.live st.lentB s x
  jrEq : st.jr = abs.jr.map (fun s => (s, s))
  jrNodup : abs.jr.Nodup
  jrBound : ∀ s, s ∈ abs.jr → s < abs.st.length

def absInv_init (n : Nat) : AbsInv (Abs.init n) JState.init where
  gBlk := fun _ => none
  valMade := fun _ _ h => by simp [JState.init, Fr.init] at h
  liveMade := fun _ h => by simp [JState.init] at h
  lentMade := fun _ h => by simp [JState.init] at h
  disj := fun _ h => by simp [JState.init] at h
  nodup := List.nodup_nil
  gBlkLive := fun _ _ h => by cases h
  gBlkInj := fun _ _ _ h => by cases h
  held := fun _ h => by simp [JState.init] at h
  grpBound := fun s g h => by
    simp only [Abs.init] at h
    by_cases hs : s < n
    · simp [hs, SState.grp?] at h
    · simp [hs] at h
  slots := fun s x h => by
    simp only [Abs.init] at h
    by_cases hs : s < n
    · simp [hs] at h
      subst h; exact ⟨rfl, rfl⟩
    · simp [hs] at h
  jrEq := rfl
  jrNodup := List.nodup_nil
  jrBound := fun _ h => by simp [Abs.init] at h

/-- Helper: `hasOtherGrp` produces a distinct slot carrying `g`. -/
theorem hasOtherGrp_spec {st : List SState} {s g : Nat} (h : hasOtherGrp st s g = true) :
    ∃ t, t ≠ s ∧ st[t]?.bind SState.grp? = some g := by
  unfold hasOtherGrp at h
  simp only [List.any_eq_true, List.mem_range, Bool.and_eq_true, bne_iff_ne, ne_eq,
    beq_iff_eq] at h
  obtain ⟨t, _, hne, hg⟩ := h
  exact ⟨t, hne, hg⟩

/-- Helper: if `canOverwrite st s = true`, every live group is still held by some slot `t ≠ s`. -/
theorem canOverwrite_other {abs : Abs} {st : JState} (hi : AbsInv abs st) {s : Nat}
    (hc : canOverwrite abs.st s = true) {b : Nat} (hb : b ∈ st.live) :
    ∃ t g, t ≠ s ∧ abs.st[t]?.bind SState.grp? = some g ∧ hi.gBlk g = some b := by
  obtain ⟨t, g, htg, hgb⟩ := hi.held b hb
  by_cases hts : t = s
  · subst hts
    cases hx : abs.st[t]? with
    | none => simp [hx] at htg
    | some x =>
      simp only [hx, Option.bind_some] at htg
      unfold canOverwrite at hc
      rw [hx] at hc
      cases x with
      | live g' =>
        simp [SState.grp?] at htg; subst htg
        obtain ⟨u, hne, hu⟩ := hasOtherGrp_spec hc
        exact ⟨u, g', hne, hu, hgb⟩
      | maybe g' rd =>
        simp [SState.grp?] at htg; subst htg
        obtain ⟨u, hne, hu⟩ := hasOtherGrp_spec hc
        exact ⟨u, g', hne, hu, hgb⟩
      | _ => simp [SState.grp?] at htg
  · exact ⟨t, g, hts, htg, hgb⟩

/-- Updating a slot's value/flag preserves `SlotAgrees` at every other slot. -/
theorem slotAgrees_other {gBlk : Nat → Option Nat} {fr : Fr} {live lentB : List Nat}
    {s t : Slot} {x : SState} (hne : t ≠ s)
    (v' : Option Nat) (f' : Bool) (n' : Nat)
    (h : SlotAgrees gBlk fr live lentB t x) :
    SlotAgrees gBlk ⟨upd fr.val s v', upd fr.flg s f', n'⟩ live lentB t x := by
  cases x with
  | empty => simpa [SlotAgrees, upd, hne] using h
  | cleared => simpa [SlotAgrees, upd, hne] using h
  | rel => trivial
  | lent => simpa [SlotAgrees, upd, hne] using h
  | live g => simpa [SlotAgrees, upd, hne] using h
  | maybe g rd =>
    unfold SlotAgrees at h ⊢
    cases hg : gBlk g with
    | none => simpa [hg, upd, hne] using h
    | some b => simpa [hg, upd, hne] using h

/-- Adding a fresh block `b0` preserves `SlotAgrees` for all existing slots under an updated `gBlk`. -/
theorem slotAgrees_addLive {gBlk : Nat → Option Nat} {fr : Fr} {live lentB : List Nat}
    {t : Slot} {x : SState} {b0 : Nat} {g0 : Nat}
    (hg0 : x.grp? ≠ some g0)
    (h : SlotAgrees gBlk fr live lentB t x) :
    SlotAgrees (fun g => if g = g0 then some b0 else gBlk g)
      fr (b0 :: live) lentB t x := by
  cases x with
  | empty => exact h
  | cleared => exact h
  | rel => trivial
  | lent => exact h
  | live g =>
    have hne : g ≠ g0 := by simpa [SState.grp?] using hg0
    simpa [SlotAgrees, hne] using h
  | maybe g rd =>
    have hne : g ≠ g0 := by simpa [SState.grp?] using hg0
    simpa [SlotAgrees, hne] using h

/-- Adding a fresh borrowed block `b0` preserves `SlotAgrees`. -/
theorem slotAgrees_addLent {gBlk : Nat → Option Nat} {fr : Fr} {live lentB : List Nat}
    {t : Slot} {x : SState} {b0 : Nat}
    (h : SlotAgrees gBlk fr live lentB t x) :
    SlotAgrees gBlk fr live (b0 :: lentB) t x := by
  cases x with
  | empty => exact h
  | cleared => exact h
  | rel => trivial
  | lent =>
    obtain ⟨hf, b, hb, hv⟩ := h
    exact ⟨hf, b, List.mem_cons_of_mem _ hb, hv⟩
  | live g => exact h
  | maybe g rd =>
    unfold SlotAgrees at h ⊢
    cases hg : gBlk g with
    | none =>
      simp only [hg] at h ⊢
      exact ⟨h.1, fun hrd b hv => List.mem_cons_of_mem _ (h.2 hrd b hv)⟩
    | some b => simpa [hg] using h

/-- Key lemma for `drainGo`: removing one group's block per journal entry. -/
theorem drainGo_spec (fr : Fr) (st : List SState) (lentB : List Nat) :
    ∀ (jr : List Slot) (gBlk : Nat → Option Nat) (live : List Nat),
      live.Nodup →
      (∀ s ∈ jr, ∃ x, st[s]? = some x ∧ x ≠ .rel ∧ SlotAgrees gBlk fr live lentB s x) →
      (∀ g1 g2 b, gBlk g1 = some b → gBlk g2 = some b → g1 = g2) →
      (∀ g b, gBlk g = some b → b ∈ live) →
      (jr.filterMap (fun s => st[s]?.bind SState.grp?)).Nodup →
      ∃ rem, drainGo fr (jr.map fun s => (s, s)) live = some rem ∧
        ∀ b, b ∈ rem ↔ b ∈ live ∧ ¬ (∃ s ∈ jr, ∃ g, st[s]?.bind SState.grp? = some g ∧ gBlk g = some b) := by
  intro jr
  induction jr with
  | nil =>
    intro gBlk live _ _ _ _ _
    exact ⟨live, rfl, fun b => by simp⟩
  | cons s rest ih =>
    intro gBlk live hnd hJr hInj hGL hGrps
    obtain ⟨x, hx, hneRel, hAg⟩ := hJr s (List.mem_cons_self ..)
    simp only [List.map_cons, drainGo]
    cases hx' : x with
    | empty =>
      subst hx'; rw [hAg.1]; simp only [Bool.false_eq_true, ↓reduceIte]
      have hGrps' : (rest.filterMap (fun t => st[t]?.bind SState.grp?)).Nodup := by
        simpa [hx, SState.grp?] using hGrps
      obtain ⟨rem, hD, hR⟩ := ih gBlk live hnd (fun t ht => hJr t (List.mem_cons_of_mem _ ht)) hInj hGL hGrps'
      refine ⟨rem, hD, fun b => ?_⟩
      rw [hR b]; constructor
      · rintro ⟨hb, hno⟩; refine ⟨hb, ?_⟩
        rintro ⟨t, ht, g, htg, hgb⟩
        rcases List.mem_cons.mp ht with rfl | ht
        · simp [hx, SState.grp?] at htg
        · exact hno ⟨t, ht, g, htg, hgb⟩
      · rintro ⟨hb, hno⟩; exact ⟨hb, fun ⟨t, ht, g, htg, hgb⟩ => hno ⟨t, List.mem_cons_of_mem _ ht, g, htg, hgb⟩⟩
    | cleared =>
      subst hx'; rw [hAg]; simp only [Bool.false_eq_true, ↓reduceIte]
      have hGrps' : (rest.filterMap (fun t => st[t]?.bind SState.grp?)).Nodup := by
        simpa [hx, SState.grp?] using hGrps
      obtain ⟨rem, hD, hR⟩ := ih gBlk live hnd (fun t ht => hJr t (List.mem_cons_of_mem _ ht)) hInj hGL hGrps'
      refine ⟨rem, hD, fun b => ?_⟩
      rw [hR b]; constructor
      · rintro ⟨hb, hno⟩; refine ⟨hb, ?_⟩
        rintro ⟨t, ht, g, htg, hgb⟩
        rcases List.mem_cons.mp ht with rfl | ht
        · simp [hx, SState.grp?] at htg
        · exact hno ⟨t, ht, g, htg, hgb⟩
      · rintro ⟨hb, hno⟩; exact ⟨hb, fun ⟨t, ht, g, htg, hgb⟩ => hno ⟨t, List.mem_cons_of_mem _ ht, g, htg, hgb⟩⟩
    | rel => exact absurd hx' hneRel
    | lent =>
      subst hx'; rw [hAg.1]; simp only [Bool.false_eq_true, ↓reduceIte]
      have hGrps' : (rest.filterMap (fun t => st[t]?.bind SState.grp?)).Nodup := by
        simpa [hx, SState.grp?] using hGrps
      obtain ⟨rem, hD, hR⟩ := ih gBlk live hnd (fun t ht => hJr t (List.mem_cons_of_mem _ ht)) hInj hGL hGrps'
      refine ⟨rem, hD, fun b => ?_⟩
      rw [hR b]; constructor
      · rintro ⟨hb, hno⟩; refine ⟨hb, ?_⟩
        rintro ⟨t, ht, g, htg, hgb⟩
        rcases List.mem_cons.mp ht with rfl | ht
        · simp [hx, SState.grp?] at htg
        · exact hno ⟨t, ht, g, htg, hgb⟩
      · rintro ⟨hb, hno⟩; exact ⟨hb, fun ⟨t, ht, g, htg, hgb⟩ => hno ⟨t, List.mem_cons_of_mem _ ht, g, htg, hgb⟩⟩
    | live g =>
      subst hx'
      obtain ⟨b0, hgb0, hv0, hf0⟩ := hAg
      have hb0L : b0 ∈ live := hGL g b0 hgb0
      rw [hf0, hv0]; simp only [↓reduceIte, hb0L]
      have hGrpsC : (g :: rest.filterMap (fun t => st[t]?.bind SState.grp?)).Nodup := by
        simpa [hx, SState.grp?] using hGrps
      obtain ⟨hgNotIn, hGrps'⟩ := List.nodup_cons.mp hGrpsC
      let gBlk' : Nat → Option Nat := fun g' => if g' = g then none else gBlk g'
      have hInj' : ∀ g1 g2 b, gBlk' g1 = some b → gBlk' g2 = some b → g1 = g2 := by
        intro g1 g2 b h1 h2
        simp only [gBlk'] at h1 h2
        split at h1; · cases h1
        split at h2; · cases h2
        exact hInj g1 g2 b h1 h2
      have hGL' : ∀ g' b, gBlk' g' = some b → b ∈ live.erase b0 := by
        intro g' b h1
        simp only [gBlk'] at h1
        split at h1
        · cases h1
        · rename_i hne
          rw [hnd.mem_erase_iff]
          exact ⟨fun heq => hne (by subst heq; exact hInj g' g b h1 hgb0), hGL g' b h1⟩
      have hJr' : ∀ t ∈ rest, ∃ y, st[t]? = some y ∧ y ≠ .rel ∧ SlotAgrees gBlk' fr (live.erase b0) lentB t y := by
        intro t ht
        obtain ⟨y, hy, hny, hAy⟩ := hJr t (List.mem_cons_of_mem _ ht)
        refine ⟨y, hy, hny, ?_⟩
        cases y with
        | empty => exact hAy
        | cleared => exact hAy
        | rel => exact absurd rfl hny
        | lent => exact hAy
        | live g' =>
          have hne : g' ≠ g := fun heq => hgNotIn (by
            subst heq; exact List.mem_filterMap.mpr ⟨t, ht, by simp [hy, SState.grp?]⟩)
          simpa [SlotAgrees, gBlk', hne] using hAy
        | maybe g' rd =>
          have hne : g' ≠ g := fun heq => hgNotIn (by
            subst heq; exact List.mem_filterMap.mpr ⟨t, ht, by simp [hy, SState.grp?]⟩)
          simpa [SlotAgrees, gBlk', hne] using hAy
      obtain ⟨rem, hD, hR⟩ := ih gBlk' (live.erase b0) (hnd.erase b0) hJr' hInj' hGL' hGrps'
      refine ⟨rem, hD, fun b => ?_⟩
      rw [hR b, hnd.mem_erase_iff]
      constructor
      · rintro ⟨⟨hbne, hbL⟩, hno⟩
        refine ⟨hbL, ?_⟩
        rintro ⟨t, ht, g', htg', hgb'⟩
        rcases List.mem_cons.mp ht with rfl | ht
        · simp [hx, SState.grp?] at htg'; subst htg'
          rw [hgb0] at hgb'; cases hgb'; exact hbne rfl
        · have hne : g' ≠ g := fun heq => hgNotIn (by
            subst heq; exact List.mem_filterMap.mpr ⟨t, ht, htg'⟩)
          exact hno ⟨t, ht, g', htg', by dsimp [gBlk']; rw [ite_eq_right_iff.mpr (fun heq => absurd heq hne)]; exact hgb'⟩
      · rintro ⟨hbL, hno⟩
        refine ⟨⟨?_, hbL⟩, ?_⟩
        · intro heq; subst heq
          exact hno ⟨s, List.mem_cons_self .., g, by simp [hx, SState.grp?], hgb0⟩
        · rintro ⟨t, ht, g', htg', hgb'⟩
          dsimp only [gBlk'] at hgb'
          split at hgb'
          · cases hgb'
          · exact hno ⟨t, List.mem_cons_of_mem _ ht, g', htg', hgb'⟩
    | maybe g rd =>
      subst hx'
      have hGrpsC : (g :: rest.filterMap (fun t => st[t]?.bind SState.grp?)).Nodup := by
        simpa [hx, SState.grp?] using hGrps
      obtain ⟨hgNotIn, hGrps'⟩ := List.nodup_cons.mp hGrpsC
      unfold SlotAgrees at hAg
      cases hgb : gBlk g with
      | none =>
        simp only [hgb] at hAg
        rw [hAg.1]; simp only [Bool.false_eq_true, ↓reduceIte]
        obtain ⟨rem, hD, hR⟩ := ih gBlk live hnd (fun t ht => hJr t (List.mem_cons_of_mem _ ht)) hInj hGL hGrps'
        refine ⟨rem, hD, fun b => ?_⟩
        rw [hR b]; constructor
        · rintro ⟨hb, hno⟩; refine ⟨hb, ?_⟩
          rintro ⟨t, ht, g', htg', hgb'⟩
          rcases List.mem_cons.mp ht with rfl | ht
          · simp [hx, SState.grp?] at htg'; subst htg'; rw [hgb] at hgb'; cases hgb'
          · exact hno ⟨t, ht, g', htg', hgb'⟩
        · rintro ⟨hb, hno⟩; exact ⟨hb, fun ⟨t, ht, g', htg', hgb'⟩ => hno ⟨t, List.mem_cons_of_mem _ ht, g', htg', hgb'⟩⟩
      | some b0 =>
        simp only [hgb] at hAg
        obtain ⟨hv0, hf0⟩ := hAg
        have hb0L : b0 ∈ live := hGL g b0 hgb
        rw [hf0, hv0]; simp only [↓reduceIte, hb0L]
        let gBlk' : Nat → Option Nat := fun g' => if g' = g then none else gBlk g'
        have hInj' : ∀ g1 g2 b, gBlk' g1 = some b → gBlk' g2 = some b → g1 = g2 := by
          intro g1 g2 b h1 h2
          simp only [gBlk'] at h1 h2
          split at h1; · cases h1
          split at h2; · cases h2
          exact hInj g1 g2 b h1 h2
        have hGL' : ∀ g' b, gBlk' g' = some b → b ∈ live.erase b0 := by
          intro g' b h1
          simp only [gBlk'] at h1
          split at h1
          · cases h1
          · rename_i hne
            rw [hnd.mem_erase_iff]
            exact ⟨fun heq => hne (by subst heq; exact hInj g' g b h1 hgb), hGL g' b h1⟩
        have hJr' : ∀ t ∈ rest, ∃ y, st[t]? = some y ∧ y ≠ .rel ∧ SlotAgrees gBlk' fr (live.erase b0) lentB t y := by
          intro t ht
          obtain ⟨y, hy, hny, hAy⟩ := hJr t (List.mem_cons_of_mem _ ht)
          refine ⟨y, hy, hny, ?_⟩
          cases y with
          | empty => exact hAy
          | cleared => exact hAy
          | rel => exact absurd rfl hny
          | lent => exact hAy
          | live g' =>
            have hne : g' ≠ g := fun heq => hgNotIn (by
              subst heq; exact List.mem_filterMap.mpr ⟨t, ht, by simp [hy, SState.grp?]⟩)
            simpa [SlotAgrees, gBlk', hne] using hAy
          | maybe g' rd' =>
            have hne : g' ≠ g := fun heq => hgNotIn (by
              subst heq; exact List.mem_filterMap.mpr ⟨t, ht, by simp [hy, SState.grp?]⟩)
            simpa [SlotAgrees, gBlk', hne] using hAy
        obtain ⟨rem, hD, hR⟩ := ih gBlk' (live.erase b0) (hnd.erase b0) hJr' hInj' hGL' hGrps'
        refine ⟨rem, hD, fun b => ?_⟩
        rw [hR b, hnd.mem_erase_iff]
        constructor
        · rintro ⟨⟨hbne, hbL⟩, hno⟩
          refine ⟨hbL, ?_⟩
          rintro ⟨t, ht, g', htg', hgb'⟩
          rcases List.mem_cons.mp ht with rfl | ht
          · simp [hx, SState.grp?] at htg'; subst htg'
            rw [hgb] at hgb'; cases hgb'; exact hbne rfl
          · have hne : g' ≠ g := fun heq => hgNotIn (by
              subst heq; exact List.mem_filterMap.mpr ⟨t, ht, htg'⟩)
            exact hno ⟨t, ht, g', htg', by dsimp [gBlk']; rw [ite_eq_right_iff.mpr (fun heq => absurd heq hne)]; exact hgb'⟩
        · rintro ⟨hbL, hno⟩
          refine ⟨⟨?_, hbL⟩, ?_⟩
          · intro heq; subst heq
            exact hno ⟨s, List.mem_cons_self .., g, by simp [hx, SState.grp?], hgb⟩
          · rintro ⟨t, ht, g', htg', hgb'⟩
            dsimp only [gBlk'] at hgb'
            split at hgb'
            · cases hgb'
            · exact hno ⟨t, List.mem_cons_of_mem _ ht, g', htg', hgb'⟩

/-- `panicOK abs = true` implies `drainJ st.fr st.jr st.live = true`. -/
theorem panicOK_sound {abs : Abs} {st : JState} (hi : AbsInv abs st) (hp : panicOK abs = true) :
    drainJ st.fr st.jr st.live = true := by
  unfold panicOK at hp
  simp only [Bool.and_eq_true, List.all_eq_true, List.mem_range] at hp
  obtain ⟨⟨hNoRel, hNoDupB⟩, hCov⟩ := hp
  have hGrpsNodup : (abs.jr.filterMap fun s => abs.st[s]?.bind SState.grp?).Nodup :=
    noDupB_sound _ hNoDupB
  have hJr : ∀ s ∈ abs.jr, ∃ x, abs.st[s]? = some x ∧ x ≠ .rel ∧
      SlotAgrees hi.gBlk st.fr st.live st.lentB s x := by
    intro s hs
    have hnr := hNoRel s hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hnr
    | some x =>
      refine ⟨x, rfl, ?_, hi.slots s x hx⟩
      intro heq; subst heq; simp [hx] at hnr
  obtain ⟨rem, hD, hR⟩ :=
    drainGo_spec st.fr abs.st st.lentB abs.jr hi.gBlk st.live hi.nodup hJr
      hi.gBlkInj (fun g b h => (hi.gBlkLive g b h).1) hGrpsNodup
  have hremNil : rem = [] := by
    apply List.eq_nil_iff_forall_not_mem.mpr
    intro b hb
    obtain ⟨hbL, hno⟩ := (hR b).mp hb
    obtain ⟨s, g, hsg, hgb⟩ := hi.held b hbL
    have hsLt : s < abs.st.length := by
      cases hx : abs.st[s]? with
      | none => simp [hx] at hsg
      | some _ => exact (List.getElem?_eq_some_iff.mp hx).1
    have hc := hCov s hsLt
    simp only [hsg] at hc
    obtain ⟨t, ht, htg⟩ := List.mem_filterMap.mp (List.contains_iff_mem.mp hc)
    exact hno ⟨t, ht, g, htg, hgb⟩
  unfold drainJ
  rw [hi.jrEq, hD, hremNil]

/-- Helper: killing group `g` in `st` (whether its block was `some b0` or `none`)
    preserves `SlotAgrees` under `gBlk'` that maps `g ↦ none`. -/
theorem slotAgrees_killGrp {gBlk : Nat → Option Nat} {fr : Fr} {live live' lentB : List Nat}
    {g : Nat} {t : Slot} {x : SState}
    (h : SlotAgrees gBlk fr live lentB t x) :
    SlotAgrees (fun g' => if g' = g then none else gBlk g')
      fr live' lentB t (if x.grp? == some g then .rel else x) := by
  by_cases hg : x.grp? = some g
  · simp only [hg, beq_self_eq_true, ↓reduceIte, SlotAgrees]
  · have hbeq : (x.grp? == some g) = false := beq_false_of_ne hg
    simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
    cases x with
    | empty => exact h
    | cleared => exact h
    | rel => trivial
    | lent => exact h
    | live g' =>
      have hne : g' ≠ g := by simpa [SState.grp?] using hg
      simpa [SlotAgrees, hne] using h
    | maybe g' rd =>
      have hne : g' ≠ g := by simpa [SState.grp?] using hg
      simpa [SlotAgrees, hne] using h

/-- Helper: releasing group `g` (when `gBlk g = some b0`) into `killGrp`. -/
def absInv_killGrp_some {abs : Abs} {st : JState} (hi : AbsInv abs st)
    {g b0 : Nat} (hgb0 : hi.gBlk g = some b0) :
    AbsInv ⟨killGrp abs.st g, abs.jr, abs.nextG⟩
      ⟨st.fr, st.live.erase b0, st.lentB, st.jr⟩ where
  gBlk := fun g' => if g' = g then none else hi.gBlk g'
  valMade := hi.valMade
  liveMade := fun b hb => hi.liveMade b (List.mem_of_mem_erase hb)
  lentMade := hi.lentMade
  disj := fun b hb => hi.disj b (List.mem_of_mem_erase hb)
  nodup := hi.nodup.erase b0
  gBlkLive := fun g' b h => by
    split at h; · cases h
    rename_i hne
    have ⟨hbL, hlt⟩ := hi.gBlkLive g' b h
    refine ⟨?_, hlt⟩
    rw [hi.nodup.mem_erase_iff]
    exact ⟨fun heq => hne (by subst heq; exact hi.gBlkInj g' g b h hgb0), hbL⟩
  gBlkInj := fun g1 g2 b h1 h2 => by
    split at h1; · cases h1
    split at h2; · cases h2
    exact hi.gBlkInj g1 g2 b h1 h2
  held := fun b hb => by
    rw [hi.nodup.mem_erase_iff] at hb
    obtain ⟨t, g', htg', hgb'⟩ := hi.held b hb.2
    have hne : g' ≠ g := fun heq => hb.1 (by subst heq; rw [hgb0] at hgb'; cases hgb'; rfl)
    cases hx : abs.st[t]? with
    | none => simp [hx] at htg'
    | some x =>
      simp only [hx, Option.bind_some] at htg'
      refine ⟨t, g', ?_, by simp [hne, hgb']⟩
      simp [killGrp, hx, htg', hne]
  grpBound := fun t g' h => by
    simp only [killGrp, List.getElem?_map] at h
    cases hx : abs.st[t]? with
    | none => simp [hx] at h
    | some x =>
      simp only [hx, Option.map_some, Option.bind_some] at h
      split at h
      · simp [SState.grp?] at h
      · exact hi.grpBound t g' (by simp [hx, h])
  slots := fun t y hy => by
    simp only [killGrp, List.getElem?_map] at hy
    cases hx : abs.st[t]? with
    | none => simp [hx] at hy
    | some x =>
      simp only [hx, Option.map_some, Option.some.injEq] at hy
      subst hy
      exact slotAgrees_killGrp (hi.slots t x hx)
  jrEq := hi.jrEq
  jrNodup := hi.jrNodup
  jrBound := fun s hs => by simp [killGrp, hi.jrBound s hs]

/-- Helper: releasing group `g` when `gBlk g = none` (inactive `maybe`) into `killGrp`. -/
def absInv_killGrp_none {abs : Abs} {st : JState} (hi : AbsInv abs st)
    {g : Nat} (hgb0 : hi.gBlk g = none) :
    AbsInv ⟨killGrp abs.st g, abs.jr, abs.nextG⟩ st where
  gBlk := fun g' => if g' = g then none else hi.gBlk g'
  valMade := hi.valMade
  liveMade := hi.liveMade
  lentMade := hi.lentMade
  disj := hi.disj
  nodup := hi.nodup
  gBlkLive := fun g' b h => by
    split at h; · cases h
    exact hi.gBlkLive g' b h
  gBlkInj := fun g1 g2 b h1 h2 => by
    split at h1; · cases h1
    split at h2; · cases h2
    exact hi.gBlkInj g1 g2 b h1 h2
  held := fun b hb => by
    obtain ⟨t, g', htg', hgb'⟩ := hi.held b hb
    have hne : g' ≠ g := fun heq => by subst heq; rw [hgb0] at hgb'; cases hgb'
    cases hx : abs.st[t]? with
    | none => simp [hx] at htg'
    | some x =>
      simp only [hx, Option.bind_some] at htg'
      refine ⟨t, g', ?_, by simp [hne, hgb']⟩
      simp [killGrp, hx, htg', hne]
  grpBound := fun t g' h => by
    simp only [killGrp, List.getElem?_map] at h
    cases hx : abs.st[t]? with
    | none => simp [hx] at h
    | some x =>
      simp only [hx, Option.map_some, Option.bind_some] at h
      split at h
      · simp [SState.grp?] at h
      · exact hi.grpBound t g' (by simp [hx, h])
  slots := fun t y hy => by
    simp only [killGrp, List.getElem?_map] at hy
    cases hx : abs.st[t]? with
    | none => simp [hx] at hy
    | some x =>
      simp only [hx, Option.map_some, Option.some.injEq] at hy
      subst hy
      exact slotAgrees_killGrp (hi.slots t x hx)
  jrEq := hi.jrEq
  jrNodup := hi.jrNodup
  jrBound := fun s hs => by simp [killGrp, hi.jrBound s hs]

/-- Indexing helper for `killGrpExcept`. -/
theorem killGrpExcept_getElem? (st : List SState) (s g : Nat) (ns : SState) (t : Nat) :
    (killGrpExcept st s g ns)[t]? =
      if t < st.length then
        if t = s then some ns
        else (st[t]?).map (fun x => if x.grp? == some g then .rel else x)
      else none := by
  unfold killGrpExcept
  rw [List.getElem?_map]
  by_cases hlt : t < st.length
  · rw [List.getElem?_range hlt]
    simp only [hlt, ↓reduceIte, Option.map_some]
    by_cases hts : t = s
    · simp [hts]
    · have hbeq : (t == s) = false := beq_false_of_ne hts
      simp only [hts, hbeq, Bool.false_eq_true, ↓reduceIte]
      cases hx : st[t]? with
      | none => exact absurd (List.getElem?_eq_none_iff.mp hx) (Nat.not_le.mpr hlt)
      | some x => rfl
  · simp [hlt]

theorem killGrpExcept_length (st : List SState) (s g : Nat) (ns : SState) :
    (killGrpExcept st s g ns).length = st.length := by
  simp [killGrpExcept]

/-- Soundness of one abstract step `stepAbs`. -/
theorem stepAbs_sound {abs abs' : Abs} {st : JState} {o : JOp}
    (hi : AbsInv abs st) (hs : stepAbs abs o = some abs') :
    ∃ st', stepJC st o = some st' ∧ Nonempty (AbsInv abs' st') := by
  cases o with
  | new s =>
    simp only [stepAbs, Bool.and_eq_true, decide_eq_true_eq] at hs
    split at hs
    · rename_i hcond
      obtain ⟨hslt, hcan⟩ := hcond
      simp only [Option.some.injEq] at hs; subst hs
      refine ⟨_, rfl, ⟨?_⟩⟩
      refine
        { gBlk := fun g => if g = abs.nextG then some st.fr.next else hi.gBlk g
          valMade := fun t b hv => by
            dsimp only [upd] at hv ⊢
            split at hv
            · cases hv; omega
            · have := hi.valMade t b hv; omega
          liveMade := fun b hb => by
            dsimp only at hb ⊢
            rcases List.mem_cons.mp hb with rfl | hb
            · omega
            · have := hi.liveMade b hb; omega
          lentMade := fun b hb => by dsimp only at hb ⊢; have := hi.lentMade b hb; omega
          disj := fun b hb hl => by
            dsimp only at hb hl
            rcases List.mem_cons.mp hb with rfl | hb
            · have := hi.lentMade _ hl; omega
            · exact hi.disj b hb hl
          nodup := List.nodup_cons.mpr ⟨fun hm => by have := hi.liveMade _ hm; omega, hi.nodup⟩
          gBlkLive := fun g b hg => by
            dsimp only at hg ⊢
            split at hg
            · rename_i heq; subst heq; cases hg; exact ⟨List.mem_cons_self .., by omega⟩
            · have ⟨hb, hlt⟩ := hi.gBlkLive g b hg
              exact ⟨List.mem_cons_of_mem _ hb, by omega⟩
          gBlkInj := fun g1 g2 b h1 h2 => by
            split at h1 <;> split at h2
            · omega
            · cases h1; have := hi.liveMade _ (hi.gBlkLive g2 _ h2).1; omega
            · cases h2; have := hi.liveMade _ (hi.gBlkLive g1 _ h1).1; omega
            · exact hi.gBlkInj g1 g2 b h1 h2
          held := fun b hb => by
            dsimp only at hb ⊢
            rcases List.mem_cons.mp hb with rfl | hb
            · exact ⟨s, abs.nextG, by simp [List.getElem?_set_self hslt, SState.grp?], by simp⟩
            · obtain ⟨t, g, hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
              have hglt : g < abs.nextG := (hi.gBlkLive g b hgb).2
              exact ⟨t, g, by simp [List.getElem?_set_ne (Ne.symm hne), htg], by simp [Nat.ne_of_lt hglt, hgb]⟩
          grpBound := fun t g h => by
            dsimp only at h ⊢
            by_cases hts : t = s
            · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h; subst h; omega
            · rw [List.getElem?_set_ne (Ne.symm hts)] at h
              have := hi.grpBound t g h; omega
          slots := fun t x hx => by
            by_cases hts : t = s
            · subst hts; rw [List.getElem?_set_self hslt] at hx; cases hx
              exact ⟨st.fr.next, by simp, by simp [upd], by simp [upd]⟩
            · rw [List.getElem?_set_ne (Ne.symm hts)] at hx
              have hg0 : x.grp? ≠ some abs.nextG := by
                intro heq; have := hi.grpBound t abs.nextG (by simp [hx, heq]); omega
              have h1 := slotAgrees_other hts (some st.fr.next) true (st.fr.next + 1) (hi.slots t x hx)
              exact slotAgrees_addLive hg0 h1
          jrEq := hi.jrEq
          jrNodup := hi.jrNodup
          jrBound := fun t ht => by simp [hi.jrBound t ht] }
    · cases hs
  | put s =>
    simp only [stepAbs, Bool.and_eq_true, decide_eq_true_eq] at hs
    split at hs
    · rename_i hcond
      obtain ⟨hslt, hcan⟩ := hcond
      simp only [Option.some.injEq] at hs; subst hs
      refine ⟨_, rfl, ⟨?_⟩⟩
      refine
        { gBlk := hi.gBlk
          valMade := fun t b hv => by
            simp only [upd] at hv; split at hv; · cases hv
            exact hi.valMade t b hv
          liveMade := hi.liveMade
          lentMade := hi.lentMade
          disj := hi.disj
          nodup := hi.nodup
          gBlkLive := hi.gBlkLive
          gBlkInj := hi.gBlkInj
          held := fun b hb => by
            obtain ⟨t, g, hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
            exact ⟨t, g, by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
          grpBound := fun t g h => by
            by_cases hts : t = s
            · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h
            · rw [List.getElem?_set_ne (Ne.symm hts)] at h; exact hi.grpBound t g h
          slots := fun t x hx => by
            by_cases hts : t = s
            · subst hts; rw [List.getElem?_set_self hslt] at hx; cases hx
              exact ⟨by simp [upd], by simp [upd]⟩
            · rw [List.getElem?_set_ne (Ne.symm hts)] at hx
              exact slotAgrees_other hts none false st.fr.next (hi.slots t x hx)
          jrEq := hi.jrEq
          jrNodup := hi.jrNodup
          jrBound := fun t ht => by simp [hi.jrBound t ht] }
    · cases hs
  | lent s =>
    simp only [stepAbs, Bool.and_eq_true, decide_eq_true_eq] at hs
    split at hs
    · rename_i hcond
      obtain ⟨hslt, hcan⟩ := hcond
      simp only [Option.some.injEq] at hs; subst hs
      refine ⟨_, rfl, ⟨?_⟩⟩
      refine
        { gBlk := hi.gBlk
          valMade := fun t b hv => by
            dsimp only [upd] at hv ⊢; split at hv; · cases hv; omega
            have := hi.valMade t b hv; omega
          liveMade := fun b hb => by dsimp only at hb ⊢; have := hi.liveMade b hb; omega
          lentMade := fun b hb => by
            dsimp only at hb ⊢
            rcases List.mem_cons.mp hb with rfl | hb
            · omega
            · have := hi.lentMade b hb; omega
          disj := fun b hb hl => by
            dsimp only at hb hl
            rcases List.mem_cons.mp hl with rfl | hl
            · have := hi.liveMade _ hb; omega
            · exact hi.disj b hb hl
          nodup := hi.nodup
          gBlkLive := hi.gBlkLive
          gBlkInj := hi.gBlkInj
          held := fun b hb => by
            obtain ⟨t, g, hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
            exact ⟨t, g, by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
          grpBound := fun t g h => by
            by_cases hts : t = s
            · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h
            · rw [List.getElem?_set_ne (Ne.symm hts)] at h; exact hi.grpBound t g h
          slots := fun t x hx => by
            by_cases hts : t = s
            · subst hts; rw [List.getElem?_set_self hslt] at hx; cases hx
              exact ⟨by simp [upd], st.fr.next, List.mem_cons_self .., by simp [upd]⟩
            · rw [List.getElem?_set_ne (Ne.symm hts)] at hx
              exact slotAgrees_addLent (slotAgrees_other hts (some st.fr.next) false (st.fr.next + 1) (hi.slots t x hx))
          jrEq := hi.jrEq
          jrNodup := hi.jrNodup
          jrBound := fun t ht => by simp [hi.jrBound t ht] }
    · cases hs
  | clr s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      have hslt : s < abs.st.length := (List.getElem?_eq_some_iff.mp hx).1
      have hAg := hi.slots s x hx
      rw [hx] at hs
      cases x with
      | empty =>
        simp only [Option.some.injEq] at hs; subst hs
        exact ⟨st, by simp [stepJC, hAg.1], ⟨hi⟩⟩
      | cleared =>
        simp only [Option.some.injEq] at hs; subst hs
        simp only [SlotAgrees] at hAg
        exact ⟨st, by simp [stepJC, hAg], ⟨hi⟩⟩
      | lent =>
        simp only [Option.some.injEq] at hs; subst hs
        exact ⟨st, by simp [stepJC, hAg.1], ⟨hi⟩⟩
      | rel => simp at hs
      | live g =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨b0, hgb0, hv0, hf0⟩ := hAg
        have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
        refine ⟨⟨⟨st.fr.val, upd st.fr.flg s false, st.fr.next⟩, st.live.erase b0, st.lentB, st.jr⟩,
          by simp [stepJC, hf0, hv0, hb0L], ⟨?_⟩⟩
        have hK := absInv_killGrp_some hi hgb0
        refine
          { gBlk := hK.gBlk
            valMade := hK.valMade
            liveMade := hK.liveMade
            lentMade := hK.lentMade
            disj := hK.disj
            nodup := hK.nodup
            gBlkLive := hK.gBlkLive
            gBlkInj := hK.gBlkInj
            held := fun b hb => by
              obtain ⟨t, g', htg', hgb'⟩ := hK.held b hb
              have hts : t ≠ s := fun heq => by
                subst heq; simp [killGrp, hx, SState.grp?] at htg'
              have htlt : t < abs.st.length := by
                cases hy : (killGrp abs.st g)[t]? with
                | none => simp [hy] at htg'
                | some _ => have := (List.getElem?_eq_some_iff.mp hy).1; simpa [killGrp] using this
              refine ⟨t, g', ?_, hgb'⟩
              rw [killGrpExcept_getElem?]; simp only [htlt, ↓reduceIte, hts]
              simpa [killGrp, List.getElem?_map] using htg'
            grpBound := fun t g' h => by
              rw [killGrpExcept_getElem?] at h
              split at h
              · split at h
                · simp [SState.grp?] at h
                · exact hK.grpBound t g' (by simpa [killGrp, List.getElem?_map] using h)
              · simp at h
            slots := fun t y hy => by
              rw [killGrpExcept_getElem?] at hy
              split at hy
              · split at hy
                · rename_i hts; subst hts; cases hy; simp [SlotAgrees, upd]
                · rename_i hlt hts
                  have hky : (killGrp abs.st g)[t]? = some y := by simpa [killGrp, List.getElem?_map] using hy
                  have hAt := hK.slots t y hky
                  have h2 := slotAgrees_other hts (st.fr.val s) false st.fr.next hAt
                  -- `upd st.fr.val s (st.fr.val s) = st.fr.val`
                  have hvalEq : upd st.fr.val s (st.fr.val s) = st.fr.val := by
                    funext u; simp only [upd]; split <;> simp [*]
                  simpa [hvalEq] using h2
              · cases hy
            jrEq := hi.jrEq
            jrNodup := hi.jrNodup
            jrBound := fun t ht => by rw [killGrpExcept_length]; exact hi.jrBound t ht }
      | maybe g rd =>
        simp only [Option.some.injEq] at hs; subst hs
        unfold SlotAgrees at hAg
        cases hgb0 : hi.gBlk g with
        | none =>
          simp only [hgb0] at hAg
          refine ⟨st, by simp [stepJC, hAg.1], ⟨?_⟩⟩
          have hK := absInv_killGrp_none hi hgb0
          refine
            { gBlk := hK.gBlk
              valMade := hK.valMade
              liveMade := hK.liveMade
              lentMade := hK.lentMade
              disj := hK.disj
              nodup := hK.nodup
              gBlkLive := hK.gBlkLive
              gBlkInj := hK.gBlkInj
              held := fun b hb => by
                obtain ⟨t, g', htg', hgb'⟩ := hK.held b hb
                have hts : t ≠ s := fun heq => by subst heq; simp [killGrp, hx, SState.grp?] at htg'
                have htlt : t < abs.st.length := by
                  cases hy : (killGrp abs.st g)[t]? with
                  | none => simp [hy] at htg'
                  | some _ => have := (List.getElem?_eq_some_iff.mp hy).1; simpa [killGrp] using this
                refine ⟨t, g', ?_, hgb'⟩
                rw [killGrpExcept_getElem?]; simp only [htlt, ↓reduceIte, hts]
                simpa [killGrp, List.getElem?_map] using htg'
              grpBound := fun t g' h => by
                rw [killGrpExcept_getElem?] at h
                split at h
                · split at h
                  · simp [SState.grp?] at h
                  · exact hK.grpBound t g' (by simpa [killGrp, List.getElem?_map] using h)
                · simp at h
              slots := fun t y hy => by
                rw [killGrpExcept_getElem?] at hy
                split at hy
                · split at hy
                  · rename_i hts; subst hts; cases hy; exact hAg.1
                  · rename_i hlt hts
                    have hky : (killGrp abs.st g)[t]? = some y := by simpa [killGrp, List.getElem?_map] using hy
                    exact hK.slots t y hky
                · cases hy
              jrEq := hi.jrEq
              jrNodup := hi.jrNodup
              jrBound := fun t ht => by rw [killGrpExcept_length]; exact hi.jrBound t ht }
        | some b0 =>
          simp only [hgb0] at hAg
          obtain ⟨hv0, hf0⟩ := hAg
          have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
          refine ⟨⟨⟨st.fr.val, upd st.fr.flg s false, st.fr.next⟩, st.live.erase b0, st.lentB, st.jr⟩,
            by simp [stepJC, hf0, hv0, hb0L], ⟨?_⟩⟩
          have hK := absInv_killGrp_some hi hgb0
          refine
            { gBlk := hK.gBlk
              valMade := hK.valMade
              liveMade := hK.liveMade
              lentMade := hK.lentMade
              disj := hK.disj
              nodup := hK.nodup
              gBlkLive := hK.gBlkLive
              gBlkInj := hK.gBlkInj
              held := fun b hb => by
                obtain ⟨t, g', htg', hgb'⟩ := hK.held b hb
                have hts : t ≠ s := fun heq => by subst heq; simp [killGrp, hx, SState.grp?] at htg'
                have htlt : t < abs.st.length := by
                  cases hy : (killGrp abs.st g)[t]? with
                  | none => simp [hy] at htg'
                  | some _ => have := (List.getElem?_eq_some_iff.mp hy).1; simpa [killGrp] using this
                refine ⟨t, g', ?_, hgb'⟩
                rw [killGrpExcept_getElem?]; simp only [htlt, ↓reduceIte, hts]
                simpa [killGrp, List.getElem?_map] using htg'
              grpBound := fun t g' h => by
                rw [killGrpExcept_getElem?] at h
                split at h
                · split at h
                  · simp [SState.grp?] at h
                  · exact hK.grpBound t g' (by simpa [killGrp, List.getElem?_map] using h)
                · simp at h
              slots := fun t y hy => by
                rw [killGrpExcept_getElem?] at hy
                split at hy
                · split at hy
                  · rename_i hts; subst hts; cases hy; simp [SlotAgrees, upd]
                  · rename_i hlt hts
                    have hky : (killGrp abs.st g)[t]? = some y := by simpa [killGrp, List.getElem?_map] using hy
                    have hAt := hK.slots t y hky
                    have h2 := slotAgrees_other hts (st.fr.val s) false st.fr.next hAt
                    have hvalEq : upd st.fr.val s (st.fr.val s) = st.fr.val := by
                      funext u; simp only [upd]; split <;> simp [*]
                    simpa [hvalEq] using h2
                · cases hy
              jrEq := hi.jrEq
              jrNodup := hi.jrNodup
              jrBound := fun t ht => by rw [killGrpExcept_length]; exact hi.jrBound t ht }
  | sink s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      rw [hx] at hs
      cases x with
      | live g =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨b0, hgb0, hv0, _⟩ := hi.slots s (.live g) hx
        have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
        exact ⟨_, by simp [stepJC, hv0, hb0L], ⟨absInv_killGrp_some hi hgb0⟩⟩
      | _ => simp at hs
  | copy d s =>
    simp only [stepAbs, Bool.and_eq_true, decide_eq_true_eq] at hs
    split at hs
    · rename_i hcond
      obtain ⟨hdlt, hcan⟩ := hcond
      cases hx : abs.st[s]? with
      | none => simp [hx] at hs
      | some x =>
        simp only [hx, Option.some.injEq] at hs; subst hs
        refine ⟨_, rfl, ⟨?_⟩⟩
        refine
          { gBlk := hi.gBlk
            valMade := fun t b hv => by
              simp only [upd] at hv; split at hv
              · exact hi.valMade s b hv
              · exact hi.valMade t b hv
            liveMade := hi.liveMade
            lentMade := hi.lentMade
            disj := hi.disj
            nodup := hi.nodup
            gBlkLive := hi.gBlkLive
            gBlkInj := hi.gBlkInj
            held := fun b hb => by
              obtain ⟨t, g, hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
              exact ⟨t, g, by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
            grpBound := fun t g h => by
              by_cases htd : t = d
              · subst htd; rw [List.getElem?_set_self hdlt] at h
                exact hi.grpBound s g (by simp [hx, h])
              · rw [List.getElem?_set_ne (Ne.symm htd)] at h
                exact hi.grpBound t g h
            slots := fun t y hy => by
              by_cases htd : t = d
              · subst htd; rw [List.getElem?_set_self hdlt] at hy; cases hy
                have hAs := hi.slots s x hx
                cases x with
                | empty => simpa [SlotAgrees, upd] using hAs
                | cleared => simpa [SlotAgrees, upd] using hAs
                | rel => trivial
                | lent => simpa [SlotAgrees, upd] using hAs
                | live g => simpa [SlotAgrees, upd] using hAs
                | maybe g rd =>
                  unfold SlotAgrees at hAs ⊢
                  cases hg : hi.gBlk g <;> simpa [hg, upd] using hAs
              · rw [List.getElem?_set_ne (Ne.symm htd)] at hy
                exact slotAgrees_other htd (st.fr.val s) (st.fr.flg s) st.fr.next (hi.slots t y hy)
            jrEq := hi.jrEq
            jrNodup := hi.jrNodup
            jrBound := fun t ht => by simp [hi.jrBound t ht] }
    · cases hs
  | off s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      have hslt : s < abs.st.length := (List.getElem?_eq_some_iff.mp hx).1
      have hAg := hi.slots s x hx
      rw [hx] at hs
      cases x with
      | empty =>
        simp only [Option.some.injEq] at hs; subst hs
        have hflgEq : upd st.fr.flg s false = st.fr.flg := by
          funext u; simp only [upd]; split
          · rename_i h; subst h; exact hAg.1.symm
          · rfl
        refine ⟨_, rfl, ⟨?_⟩⟩
        simpa [hflgEq] using hi
      | cleared | rel | lent =>
        simp only [Option.some.injEq] at hs; subst hs
        have hcan : canOverwrite abs.st s = true := by simp [canOverwrite, hx]
        refine ⟨_, rfl, ⟨?_⟩⟩
        refine
          { gBlk := hi.gBlk
            valMade := hi.valMade
            liveMade := hi.liveMade
            lentMade := hi.lentMade
            disj := hi.disj
            nodup := hi.nodup
            gBlkLive := hi.gBlkLive
            gBlkInj := hi.gBlkInj
            held := fun b hb => by
              obtain ⟨t, g, hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
              exact ⟨t, g, by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
            grpBound := fun t g h => by
              by_cases hts : t = s
              · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h
              · rw [List.getElem?_set_ne (Ne.symm hts)] at h; exact hi.grpBound t g h
            slots := fun t y hy => by
              by_cases hts : t = s
              · subst hts; rw [List.getElem?_set_self hslt] at hy; cases hy; simp [SlotAgrees, upd]
              · rw [List.getElem?_set_ne (Ne.symm hts)] at hy
                have h2 := slotAgrees_other hts (st.fr.val s) false st.fr.next (hi.slots t y hy)
                have hvalEq : upd st.fr.val s (st.fr.val s) = st.fr.val := by
                  funext u; simp only [upd]; split <;> simp [*]
                simpa [hvalEq] using h2
            jrEq := hi.jrEq
            jrNodup := hi.jrNodup
            jrBound := fun t ht => by simp [hi.jrBound t ht] }
      | live g =>
        dsimp only at hs
        split at hs
        · rename_i hoth
          simp only [Option.some.injEq] at hs; subst hs
          have hcan : canOverwrite abs.st s = true := by simp [canOverwrite, hx, hoth]
          refine ⟨_, rfl, ⟨?_⟩⟩
          refine
            { gBlk := hi.gBlk
              valMade := hi.valMade
              liveMade := hi.liveMade
              lentMade := hi.lentMade
              disj := hi.disj
              nodup := hi.nodup
              gBlkLive := hi.gBlkLive
              gBlkInj := hi.gBlkInj
              held := fun b hb => by
                obtain ⟨t, g', hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
                exact ⟨t, g', by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
              grpBound := fun t g' h => by
                by_cases hts : t = s
                · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h
                · rw [List.getElem?_set_ne (Ne.symm hts)] at h; exact hi.grpBound t g' h
              slots := fun t y hy => by
                by_cases hts : t = s
                · subst hts; rw [List.getElem?_set_self hslt] at hy; cases hy; simp [SlotAgrees, upd]
                · rw [List.getElem?_set_ne (Ne.symm hts)] at hy
                  have h2 := slotAgrees_other hts (st.fr.val s) false st.fr.next (hi.slots t y hy)
                  have hvalEq : upd st.fr.val s (st.fr.val s) = st.fr.val := by
                    funext u; simp only [upd]; split <;> simp [*]
                  simpa [hvalEq] using h2
              jrEq := hi.jrEq
              jrNodup := hi.jrNodup
              jrBound := fun t ht => by simp [hi.jrBound t ht] }
        · cases hs
      | maybe g rd =>
        dsimp only at hs
        split at hs
        · rename_i hoth
          simp only [Option.some.injEq] at hs; subst hs
          have hcan : canOverwrite abs.st s = true := by simp [canOverwrite, hx, hoth]
          refine ⟨_, rfl, ⟨?_⟩⟩
          refine
            { gBlk := hi.gBlk
              valMade := hi.valMade
              liveMade := hi.liveMade
              lentMade := hi.lentMade
              disj := hi.disj
              nodup := hi.nodup
              gBlkLive := hi.gBlkLive
              gBlkInj := hi.gBlkInj
              held := fun b hb => by
                obtain ⟨t, g', hne, htg, hgb⟩ := canOverwrite_other hi hcan hb
                exact ⟨t, g', by simp [List.getElem?_set_ne (Ne.symm hne), htg], hgb⟩
              grpBound := fun t g' h => by
                by_cases hts : t = s
                · subst hts; simp [List.getElem?_set_self hslt, SState.grp?] at h
                · rw [List.getElem?_set_ne (Ne.symm hts)] at h; exact hi.grpBound t g' h
              slots := fun t y hy => by
                by_cases hts : t = s
                · subst hts; rw [List.getElem?_set_self hslt] at hy; cases hy; simp [SlotAgrees, upd]
                · rw [List.getElem?_set_ne (Ne.symm hts)] at hy
                  have h2 := slotAgrees_other hts (st.fr.val s) false st.fr.next (hi.slots t y hy)
                  have hvalEq : upd st.fr.val s (st.fr.val s) = st.fr.val := by
                    funext u; simp only [upd]; split <;> simp [*]
                  simpa [hvalEq] using h2
              jrEq := hi.jrEq
              jrNodup := hi.jrNodup
              jrBound := fun t ht => by simp [hi.jrBound t ht] }
        · cases hs
  | drop s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      have hAg := hi.slots s x hx
      rw [hx] at hs
      cases x with
      | empty =>
        simp only [Option.some.injEq] at hs; subst hs
        exact ⟨st, by simp [stepJC, hAg.1], ⟨hi⟩⟩
      | cleared =>
        simp only [Option.some.injEq] at hs; subst hs
        simp only [SlotAgrees] at hAg
        exact ⟨st, by simp [stepJC, hAg], ⟨hi⟩⟩
      | lent =>
        simp only [Option.some.injEq] at hs; subst hs
        exact ⟨st, by simp [stepJC, hAg.1], ⟨hi⟩⟩
      | rel => simp at hs
      | live g =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨b0, hgb0, hv0, hf0⟩ := hAg
        have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
        exact ⟨_, by simp [stepJC, hf0, hv0, hb0L], ⟨absInv_killGrp_some hi hgb0⟩⟩
      | maybe g rd =>
        simp only [Option.some.injEq] at hs; subst hs
        unfold SlotAgrees at hAg
        cases hgb0 : hi.gBlk g with
        | none =>
          simp only [hgb0] at hAg
          exact ⟨st, by simp [stepJC, hAg.1], ⟨absInv_killGrp_none hi hgb0⟩⟩
        | some b0 =>
          simp only [hgb0] at hAg
          have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
          exact ⟨_, by simp [stepJC, hAg.2, hAg.1, hb0L], ⟨absInv_killGrp_some hi hgb0⟩⟩
  | dropForce s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      rw [hx] at hs
      cases x with
      | live g =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨b0, hgb0, hv0, _⟩ := hi.slots s (.live g) hx
        have hb0L : b0 ∈ st.live := (hi.gBlkLive g b0 hgb0).1
        exact ⟨_, by simp [stepJC, hv0, hb0L], ⟨absInv_killGrp_some hi hgb0⟩⟩
      | _ => simp at hs
  | read s =>
    simp only [stepAbs] at hs
    cases hx : abs.st[s]? with
    | none => simp [hx] at hs
    | some x =>
      have hAg := hi.slots s x hx
      rw [hx] at hs
      cases x with
      | empty =>
        simp only [Option.some.injEq] at hs; subst hs
        exact ⟨st, by simp [stepJC, hAg.2], ⟨hi⟩⟩
      | lent =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨_, b, hb, hv⟩ := hAg
        exact ⟨st, by simp [stepJC, hv, hb], ⟨hi⟩⟩
      | live g =>
        simp only [Option.some.injEq] at hs; subst hs
        obtain ⟨b, hgb, hv, _⟩ := hAg
        have hbL := (hi.gBlkLive g b hgb).1
        exact ⟨st, by simp [stepJC, hv, hbL], ⟨hi⟩⟩
      | maybe g rd =>
        cases rd with
        | false => simp at hs
        | true =>
          simp only [Option.some.injEq] at hs; subst hs
          unfold SlotAgrees at hAg
          cases hgb : hi.gBlk g with
          | some b =>
            simp only [hgb] at hAg
            have hbL := (hi.gBlkLive g b hgb).1
            exact ⟨st, by simp [stepJC, hAg.1, hbL], ⟨hi⟩⟩
          | none =>
            simp only [hgb] at hAg
            cases hv : st.fr.val s with
            | none => exact ⟨st, by simp [stepJC, hv], ⟨hi⟩⟩
            | some b =>
              have hbL := hAg.2 trivial b hv
              exact ⟨st, by simp [stepJC, hv, hbL], ⟨hi⟩⟩
      | _ => simp at hs
  | jpush s f =>
    simp only [stepAbs, Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq, Bool.not_eq_true'] at hs
    split at hs
    · rename_i hcond
      obtain ⟨⟨hslt, hfs⟩, hnotc⟩ := hcond
      subst f
      simp only [Option.some.injEq] at hs; subst hs
      have hnotmem : s ∉ abs.jr := fun hm => by
        have hc := List.contains_iff_mem.mpr hm; rw [hnotc] at hc; cases hc
      have hnotany : st.jr.any (fun p => p.1 == s) = false := by
        rw [hi.jrEq]
        simp only [List.any_eq_false, List.mem_map, beq_iff_eq]
        rintro p ⟨t, ht, rfl⟩ heq
        subst heq; exact hnotmem ht
      refine ⟨⟨st.fr, st.live, st.lentB, (s, s) :: st.jr⟩, by simp [stepJC, hnotany], ⟨?_⟩⟩
      exact
        { gBlk := hi.gBlk
          valMade := hi.valMade
          liveMade := hi.liveMade
          lentMade := hi.lentMade
          disj := hi.disj
          nodup := hi.nodup
          gBlkLive := hi.gBlkLive
          gBlkInj := hi.gBlkInj
          held := hi.held
          grpBound := hi.grpBound
          slots := hi.slots
          jrEq := by simp [hi.jrEq]
          jrNodup := List.nodup_cons.mpr ⟨hnotmem, hi.jrNodup⟩
          jrBound := fun t ht => by
            rcases List.mem_cons.mp ht with rfl | ht
            · exact hslt
            · exact hi.jrBound t ht }
    · cases hs
  | jforget s =>
    simp only [stepAbs] at hs
    split at hs
    · simp only [Option.some.injEq] at hs; subst hs
      refine ⟨⟨st.fr, st.live, st.lentB, st.jr.filter (fun p => p.1 != s)⟩, rfl, ⟨?_⟩⟩
      exact
        { gBlk := hi.gBlk
          valMade := hi.valMade
          liveMade := hi.liveMade
          lentMade := hi.lentMade
          disj := hi.disj
          nodup := hi.nodup
          gBlkLive := hi.gBlkLive
          gBlkInj := hi.gBlkInj
          held := hi.held
          grpBound := hi.grpBound
          slots := hi.slots
          jrEq := by
            rw [hi.jrEq, List.filter_map]
            rfl
          jrNodup := hi.jrNodup.filter _
          jrBound := fun t ht => hi.jrBound t (List.mem_filter.mp ht).1 }
    · cases hs
  | panicPt =>
    simp only [stepAbs] at hs
    split at hs
    · rename_i hp
      simp only [Option.some.injEq] at hs; subst hs
      exact ⟨st, by simp [stepJC, panicOK_sound hi hp], ⟨hi⟩⟩
    · cases hs

/-- Soundness of `stepBlock` over a list of operations. -/
theorem stepBlock_sound {os : List JOp} {abs abs' : Abs} {st : JState}
    (hi : AbsInv abs st) (hs : stepBlock os abs = some abs') :
    ∀ rest, (∀ st', AbsInv abs' st' → runJC rest st' = true) →
      runJC (os ++ rest) st = true := by
  induction os generalizing abs st with
  | nil =>
    intro rest hrest
    simp only [stepBlock, Option.some.injEq] at hs; subst hs
    exact hrest st hi
  | cons o os ih =>
    intro rest hrest
    simp only [stepBlock] at hs
    cases h1 : stepAbs abs o with
    | none => simp [h1] at hs
    | some abs1 =>
      simp only [h1] at hs
      obtain ⟨st1, hsc, ⟨hi1⟩⟩ := stepAbs_sound hi h1
      simp only [List.cons_append, runJC, hsc]
      exact ih hi1 hs rest hrest

/-- Soundness of `retOK`. -/
theorem retOK_sound {abs : Abs} {st : JState} (hi : AbsInv abs st) (hr : retOK abs = true) :
    runJC [] st = true := by
  simp only [retOK, Bool.and_eq_true, List.isEmpty_iff, List.all_eq_true, Option.isNone_iff_eq_none] at hr
  obtain ⟨hjr, hno⟩ := hr
  simp only [runJC, Bool.and_eq_true, List.isEmpty_iff]
  refine ⟨?_, by simp [hi.jrEq, hjr]⟩
  apply List.eq_nil_iff_forall_not_mem.mpr
  intro b hb
  obtain ⟨s, g, hsg, _⟩ := hi.held b hb
  cases hx : abs.st[s]? with
  | none => simp [hx] at hsg
  | some x =>
    have hmem : x ∈ abs.st := List.mem_of_getElem? hx
    have hxn := hno x hmem
    simp [hx, hxn] at hsg

/-! ### Subsumption soundness `subAbs_sound` -/

/-- Helper: every index `s` in `zipWith f a b` satisfies `f a[s] b[s]`. -/
theorem zipWith_all_getElem? {α β : Type} (f : α → β → Bool) (a : List α) (b : List β)
    (hlen : a.length = b.length)
    (hall : (List.zipWith f a b).all id = true) :
    ∀ (s : Nat) x y, a[s]? = some x → b[s]? = some y → f x y = true := by
  induction a generalizing b with
  | nil => intro s x y hx; simp at hx
  | cons xa as ih =>
    cases b with
    | nil => simp at hlen
    | cons xb bs =>
      simp only [List.zipWith_cons_cons, List.all_cons, id_eq, Bool.and_eq_true] at hall
      intro s x y hx hy
      cases s with
      | zero => simp at hx hy; subst hx hy; exact hall.1
      | succ s' => exact ih bs (by simpa using hlen) hall.2 s' x y hx hy

/-- Helper: `pairGrps a b` contains `(ga, gb)` whenever `a[s]?.grp? = some ga` and `b[s]?.grp? = some gb`. -/
theorem mem_pairGrps {a b : List SState} {s ga gb : Nat}
    (ha : a[s]?.bind SState.grp? = some ga) (hb : b[s]?.bind SState.grp? = some gb) :
    (ga, gb) ∈ pairGrps a b := by
  induction a generalizing b s with
  | nil => simp at ha
  | cons xa as ih =>
    cases b with
    | nil => simp at hb
    | cons xb bs =>
      cases s with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.bind_some] at ha hb
        simp [pairGrps, ha, hb]
      | succ s' =>
        simp only [List.getElem?_cons_succ] at ha hb
        unfold pairGrps
        have hrec := ih ha hb
        split
        · exact List.mem_cons_of_mem _ hrec
        · exact hrec

/-- Helper: `mapInjective ps` means `ps` is functional and injective on pairs in `ps`. -/
theorem mapInjective_spec {ps : List (Nat × Nat)} (h : mapInjective ps = true)
    {p q : Nat × Nat} (hp : p ∈ ps) (hq : q ∈ ps) :
    (p.1 = q.1 ↔ p.2 = q.2) := by
  unfold mapInjective at h
  simp only [List.all_eq_true, beq_iff_eq] at h
  have hpq := h p hp q hq
  constructor
  · intro h1; have : (p.1 == q.1) = true := beq_iff_eq.mpr h1
    rw [this] at hpq; exact beq_iff_eq.mp hpq.symm
  · intro h2; have : (p.2 == q.2) = true := beq_iff_eq.mpr h2
    rw [this] at hpq; exact beq_iff_eq.mp hpq

/-- Helper: lookup inverse of `ps` for a target group `gb`. -/
def invGrp (ps : List (Nat × Nat)) (gb : Nat) : Option Nat :=
  (ps.find? (fun p => p.2 == gb)).map Prod.fst

theorem invGrp_some {ps : List (Nat × Nat)} {ga gb : Nat}
    (hinj : mapInjective ps = true) (hmem : (ga, gb) ∈ ps) :
    invGrp ps gb = some ga := by
  unfold invGrp
  cases hf : ps.find? (fun p => p.2 == gb) with
  | none =>
    have := List.find?_eq_none.mp hf (ga, gb) hmem
    simp at this
  | some p =>
    simp only [Option.map_some, Option.some.injEq]
    have hpMem : p ∈ ps := List.mem_of_find?_eq_some hf
    have hp2b : (p.2 == gb) = true := List.find?_some (p := fun (q : Nat × Nat) => q.2 == gb) hf
    have hp2 : p.2 = gb := beq_iff_eq.mp hp2b
    exact (mapInjective_spec hinj hpMem hmem).mpr hp2

theorem invGrp_none {ps : List (Nat × Nat)} {gb : Nat}
    (hno : ps.any (fun p => p.2 == gb) = false) :
    invGrp ps gb = none := by
  unfold invGrp
  cases hf : ps.find? (fun p => p.2 == gb) with
  | none => rfl
  | some p =>
    have hpMem : p ∈ ps := List.mem_of_find?_eq_some hf
    have hp2 : (p.2 == gb) = true := List.find?_some (p := fun (q : Nat × Nat) => q.2 == gb) hf
    have hany : ps.any (fun q => q.2 == gb) = true := List.any_eq_true.mpr ⟨p, hpMem, hp2⟩
    rw [hno] at hany; cases hany

theorem invGrp_mem {ps : List (Nat × Nat)} {ga gb : Nat} (h : invGrp ps gb = some ga) :
    (ga, gb) ∈ ps := by
  unfold invGrp at h
  cases hf : ps.find? (fun p => p.2 == gb) with
  | none => simp [hf] at h
  | some p =>
    simp only [hf, Option.map_some, Option.some.injEq] at h
    have hpMem : p ∈ ps := List.mem_of_find?_eq_some hf
    have hp2b : (p.2 == gb) = true := List.find?_some (p := fun (q : Nat × Nat) => q.2 == gb) hf
    have hp2 : p.2 = gb := beq_iff_eq.mp hp2b
    cases p with
    | mk p1 p2 =>
      simp only at h hp2; subst h hp2; exact hpMem

/-- Soundness of `subAbs a b`: every concrete state satisfying `a` satisfies `b`. -/
def subAbs_sound {a b : Abs} {st : JState}
    (hi : AbsInv a st) (hsub : subAbs a b = true) :
    AbsInv b st := by
  unfold subAbs at hsub
  simp only [Bool.and_eq_true, beq_iff_eq] at hsub
  obtain ⟨⟨⟨⟨hlen, hjr⟩, hinj⟩, hzip⟩, hbndB⟩ := hsub
  have hbnd := List.all_eq_true.mp hbndB
  let ps := pairGrps a.st b.st
  have hinjPs : mapInjective ps = true := hinj
  let gBlkB : Nat → Option Nat := fun gb => (invGrp ps gb).bind hi.gBlk
  have hslotPair : ∀ s x y, a.st[s]? = some x → b.st[s]? = some y → subSlot ps x y = true :=
    zipWith_all_getElem? (subSlot ps) a.st b.st hlen hzip
  have hmem_pairGrps_sub : ∀ s ga gb, a.st[s]?.bind SState.grp? = some ga →
      b.st[s]?.bind SState.grp? = some gb → (ga, gb) ∈ ps :=
    fun s ga gb ha hb => mem_pairGrps ha hb
  refine
    { gBlk := gBlkB
      valMade := hi.valMade
      liveMade := hi.liveMade
      lentMade := hi.lentMade
      disj := hi.disj
      nodup := hi.nodup
      gBlkLive := fun gb blk h => by
        simp only [gBlkB] at h
        cases hinv : invGrp ps gb with
        | none => simp [hinv] at h
        | some ga =>
          simp only [hinv, Option.bind_some] at h
          have hbL := (hi.gBlkLive ga blk h).1
          -- `gb < b.nextG`: since `(ga, gb) ∈ pairGrps a.st b.st`, some `y ∈ b.st` has `y.grp? = some gb`
          have hmem := invGrp_mem hinv
          have hexY : ∃ y ∈ b.st, y.grp? = some gb := by
            clear hinv h hbL hslotPair hmem_pairGrps_sub gBlkB
            revert hmem
            suffices ∀ (xs ys : List SState), (ga, gb) ∈ pairGrps xs ys → ∃ y ∈ ys, y.grp? = some gb from
              this a.st b.st
            intro xs
            induction xs with
            | nil => intro ys hm; simp [pairGrps] at hm
            | cons x xs ih =>
              intro ys hm
              cases ys with
              | nil => simp [pairGrps] at hm
              | cons y ys =>
                unfold pairGrps at hm
                split at hm
                · rename_i ga' gb' h1 h2
                  rcases List.mem_cons.mp hm with heq | hm
                  · cases heq; exact ⟨y, List.mem_cons_self .., h2⟩
                  · obtain ⟨y', hy', hgy'⟩ := ih ys hm
                    exact ⟨y', List.mem_cons_of_mem _ hy', hgy'⟩
                · obtain ⟨y', hy', hgy'⟩ := ih ys hm
                  exact ⟨y', List.mem_cons_of_mem _ hy', hgy'⟩
          obtain ⟨y, hy, hgy⟩ := hexY
          have hlt := hbnd y hy
          simp only [hgy, decide_eq_true_eq] at hlt
          exact ⟨hbL, hlt⟩
      gBlkInj := fun gb1 gb2 blk h1 h2 => by
        simp only [gBlkB] at h1 h2
        cases hi1 : invGrp ps gb1 with
        | none => simp [hi1] at h1
        | some ga1 =>
          cases hi2 : invGrp ps gb2 with
          | none => simp [hi2] at h2
          | some ga2 =>
            simp only [hi1, hi2, Option.bind_some] at h1 h2
            have hga : ga1 = ga2 := hi.gBlkInj ga1 ga2 blk h1 h2
            subst hga
            exact (mapInjective_spec hinj (invGrp_mem hi1) (invGrp_mem hi2)).mp rfl
      held := fun blk hblk => by
        obtain ⟨s, ga, hga, hgb⟩ := hi.held blk hblk
        cases hx : a.st[s]? with
        | none => simp [hx] at hga
        | some x =>
          have hslt : s < b.st.length := by rw [← hlen]; exact (List.getElem?_eq_some_iff.mp hx).1
          cases hy : b.st[s]? with
          | none => exact absurd (List.getElem?_eq_none_iff.mp hy) (Nat.not_le.mpr hslt)
          | some y =>
            have hsubS := hslotPair s x y hx hy
            simp only [hx, Option.bind_some] at hga
            cases x with
            | live ga' =>
              simp [SState.grp?] at hga; subst hga
              cases y with
              | live gb =>
                have hpair : (ga', gb) ∈ ps := hmem_pairGrps_sub s ga' gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
                exact ⟨s, gb, by simp [hy, SState.grp?], by simp only [gBlkB]; rw [invGrp_some hinjPs hpair]; exact hgb⟩
              | maybe gb rd =>
                have hpair : (ga', gb) ∈ ps := hmem_pairGrps_sub s ga' gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
                exact ⟨s, gb, by simp [hy, SState.grp?], by simp only [gBlkB]; rw [invGrp_some hinjPs hpair]; exact hgb⟩
              | _ => simp [subSlot] at hsubS
            | maybe ga' rd1 =>
              simp [SState.grp?] at hga; subst hga
              cases y with
              | maybe gb rd2 =>
                have hpair : (ga', gb) ∈ ps := hmem_pairGrps_sub s ga' gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
                exact ⟨s, gb, by simp [hy, SState.grp?], by simp only [gBlkB]; rw [invGrp_some hinjPs hpair]; exact hgb⟩
              | _ => simp [subSlot] at hsubS
            | _ => simp [SState.grp?] at hga
      grpBound := fun s gb h => by
        cases hy : b.st[s]? with
        | none => simp [hy] at h
        | some y =>
          simp only [hy, Option.bind_some] at h
          have hlt := hbnd y (List.mem_of_getElem? hy)
          simpa [h] using hlt
      slots := fun s y hy => by
        have hslt : s < a.st.length := by rw [hlen]; exact (List.getElem?_eq_some_iff.mp hy).1
        cases hx : a.st[s]? with
        | none => exact absurd (List.getElem?_eq_none_iff.mp hx) (Nat.not_le.mpr hslt)
        | some x =>
          have hsubS := hslotPair s x y hx hy
          have hAg := hi.slots s x hx
          cases x <;> cases y <;> simp only [subSlot, Bool.not_eq_true'] at hsubS <;> try cases hsubS
          · exact hAg
          · exact hAg.1
          · trivial
          · simp only [SlotAgrees, gBlkB, invGrp_none hsubS, Option.bind_none]
            exact ⟨hAg.1, fun _ b hv => by rw [hAg.2] at hv; cases hv⟩
          · exact hAg
          · trivial
          · rename_i gb rd
            cases rd with
            | true => simp at hsubS
            | false =>
              simp only [Bool.not_eq_true'] at hsubS
              simp only [SlotAgrees, gBlkB, invGrp_none hsubS, Option.bind_none]
              exact ⟨hAg, fun h => by cases h⟩
          · trivial
          · exact hAg.1
          · exact hAg
          · simp only [SlotAgrees, gBlkB, invGrp_none hsubS, Option.bind_none]
            obtain ⟨hf, b0, hb0, hv0⟩ := hAg
            exact ⟨hf, fun _ b hv => by rw [hv0] at hv; cases hv; exact hb0⟩
          · rename_i ga gb
            have hpair : (ga, gb) ∈ ps := hmem_pairGrps_sub s ga gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
            obtain ⟨blk, hgb, hv, hf⟩ := hAg
            exact ⟨blk, by simp only [gBlkB]; rw [invGrp_some hinjPs hpair]; exact hgb, hv, hf⟩
          · rename_i ga gb rd
            have hpair : (ga, gb) ∈ ps := hmem_pairGrps_sub s ga gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
            obtain ⟨blk, hgb, hv, hf⟩ := hAg
            simp only [SlotAgrees, gBlkB]
            rw [invGrp_some hinjPs hpair]; simp only [Option.bind_some, hgb]
            exact ⟨hv, hf⟩
          · rename_i ga rd1 gb rd2
            simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at hsubS
            have hpair : (ga, gb) ∈ ps := hmem_pairGrps_sub s ga gb (by simp [hx, SState.grp?]) (by simp [hy, SState.grp?])
            simp only [SlotAgrees, gBlkB]
            rw [invGrp_some hinjPs hpair]; simp only [Option.bind_some]
            unfold SlotAgrees at hAg
            cases hgb : hi.gBlk ga with
            | some blk => simpa [hgb] using hAg
            | none =>
              simp only [hgb] at hAg ⊢
              refine ⟨hAg.1, fun hrd2 => ?_⟩
              have hrd1 : rd1 = true := by
                rcases hsubS.1 with h | h
                · rw [hrd2] at h; cases h
                · exact h
              exact hAg.2 hrd1
      jrEq := by rw [← hjr]; exact hi.jrEq
      jrNodup := by rw [← hjr]; exact hi.jrNodup
      jrBound := fun s hs => by rw [← hlen]; rw [← hjr] at hs; exact hi.jrBound s hs }

/-- Inductive path soundness for `checkCFG`. -/
theorem checkCFG_path_sound {cfg : CFG} {invs : List Abs}
    (hblks : ∀ i, i < cfg.length →
      match cfg[i]?, invs[i]? with
      | some blk, some inv =>
        match stepBlock blk.ops inv with
        | none => False
        | some post =>
          if blk.succs.isEmpty then (blk.isRet = true → retOK post = true)
          else ∀ j ∈ blk.succs, ∃ invJ, invs[j]? = some invJ ∧ subAbs post invJ = true
      | _, _ => False) :
    ∀ {i : Nat} {ops : List JOp}, PathIn cfg i ops →
      ∀ {inv : Abs} {st : JState}, invs[i]? = some inv → AbsInv inv st →
        runJC ops st = true := by
  intro i ops hp
  induction hp with
  | @ret i blk hci hsucc hret =>
    intro inv st hinv hi
    have hilt : i < cfg.length := (List.getElem?_eq_some_iff.mp hci).1
    have hb := hblks i hilt
    rw [hci, hinv] at hb
    cases hsb : stepBlock blk.ops inv with
    | none => simp [hsb] at hb
    | some post =>
      simp only [hsb, hsucc, List.isEmpty_nil, ↓reduceIte] at hb
      have := stepBlock_sound hi hsb [] (fun st' hi' => retOK_sound hi' (hb hret))
      simpa using this
  | @edge i j blk rest hci hmem hrest ih =>
    intro inv st hinv hi
    have hilt : i < cfg.length := (List.getElem?_eq_some_iff.mp hci).1
    have hb := hblks i hilt
    rw [hci, hinv] at hb
    cases hsb : stepBlock blk.ops inv with
    | none => simp [hsb] at hb
    | some post =>
      have hne : blk.succs.isEmpty = false := by
        cases h : blk.succs with
        | nil => rw [h] at hmem; cases hmem
        | cons _ _ => rfl
      simp only [hsb, hne, Bool.false_eq_true, ↓reduceIte] at hb
      obtain ⟨invJ, hinvJ, hsub⟩ := hb j hmem
      exact stepBlock_sound hi hsb rest (fun st' hi' => ih hinvJ (subAbs_sound hi' hsub))

/-- **D3 Crown Theorem (`checkCFG_sound`)**: If `checkCFG n cfg invs = true`,
    then every path `ops` of any length through `cfg` from entry block `0`
    to a return block (`PathIn`) runs safely (`runJC ops JState.init = true`): no double
    free, no use-after-free, no read-after-release, no borrowed-parameter drop
    or sink handover, no double sink handover, no leak at return, and at every
    panicking call the panic journal drains every live block exactly once.
    Executions that do not reach a return are `checkCFG_prefix_sound`'s. -/
theorem checkCFG_sound (n : Nat) (cfg : CFG) (invs : List Abs)
    (h : checkCFG n cfg invs = true) :
    ∀ ops, PathIn cfg 0 ops → runJC ops JState.init = true := by
  unfold checkCFG at h
  simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at h
  obtain ⟨⟨hpos, hlen⟩, hrest⟩ := h
  cases h0 : invs[0]? with
  | none => simp [h0] at hrest
  | some inv0 =>
    simp only [h0, Bool.and_eq_true, List.all_eq_true, List.mem_range] at hrest
    obtain ⟨hsub0, hblksB⟩ := hrest
    have hblks : ∀ i, i < cfg.length →
        match cfg[i]?, invs[i]? with
        | some blk, some inv =>
          match stepBlock blk.ops inv with
          | none => False
          | some post =>
            if blk.succs.isEmpty then (blk.isRet = true → retOK post = true)
            else ∀ j ∈ blk.succs, ∃ invJ, invs[j]? = some invJ ∧ subAbs post invJ = true
        | _, _ => False := by
      intro i hi
      have hb := hblksB i hi
      cases hci : cfg[i]? with
      | none => simp [hci] at hb
      | some blk =>
        cases hinvi : invs[i]? with
        | none => simp [hci, hinvi] at hb
        | some inv =>
          simp only [hci, hinvi] at hb ⊢
          cases hsb : stepBlock blk.ops inv with
          | none => simp [hsb] at hb
          | some post =>
            simp only [hsb] at hb ⊢
            cases hemp : blk.succs.isEmpty
            · simp only [hemp, Bool.false_eq_true, ↓reduceIte, List.all_eq_true] at hb ⊢
              intro j hj
              have hbj := hb j hj
              cases hjinv : invs[j]? with
              | none => simp [hjinv] at hbj
              | some invJ => exact ⟨invJ, rfl, by simpa [hjinv] using hbj⟩
            · simp only [hemp, ↓reduceIte] at hb ⊢
              intro hret
              simpa [hret] using hb
    intro ops hp
    exact checkCFG_path_sound hblks hp h0 (subAbs_sound (absInv_init n) hsub0)

/-- Whole-program CFG entry: slot count, CFG, and witnessed block invariants for one function. -/
structure FnCFG where
  slots : Nat
  cfg : CFG
  invs : List Abs
deriving DecidableEq, Repr

/-- Check every function CFG in a program's `Drops.lean` certificate. -/
def checkCFGs (fns : List FnCFG) : Bool :=
  fns.all fun f => checkCFGF f.slots f.cfg f.invs

/-- Soundness for a whole program's checked function CFGs: every path through
    every checked function runs safely and leak-free with a sound panic journal. -/
theorem checkCFGs_sound (fns : List FnCFG) (h : checkCFGs fns = true) :
    ∀ f ∈ fns, ∀ ops, PathIn f.cfg 0 ops → runJC ops JState.init = true := by
  intro f hf ops hp
  unfold checkCFGs at h
  exact checkCFG_sound f.slots f.cfg f.invs (checkCFGF_eq _ _ _ ▸ List.all_eq_true.mp h f hf) ops hp

/-! ## Prefix safety: every finite execution, not only those that return

`checkCFG_sound` speaks of paths that end in a return block. A run can also
stop part way: at a panicking call (whose `panicPt` drained the journal),
inside a block that ends in `unreachable`, or anywhere on a path that never
returns. `checkCFG` checks the operations of every block whatever its
terminator, so every such prefix is safe as well: no step of it is a double
free, a use after release, a release of a borrowed block, or a journal drain
that frees a block twice, frees a borrowed one, or leaves one live. -/

/-- No step of the run fails (the run may stop anywhere; nothing is required
    of the state it stops in). -/
def runJCPre : List JOp → JState → Bool
  | [], _ => true
  | o :: os, st =>
    match stepJC st o with
    | some st' => runJCPre os st'
    | none => false

/-- Finite executions from block `i`: a prefix of one block's operations, or a
    whole block followed by an execution from one of its successors. -/
inductive PathPre (cfg : CFG) : Nat → List JOp → Prop where
  | stop {i : Nat} {blk : Block} {pre : List JOp} :
      cfg[i]? = some blk → pre <+: blk.ops → PathPre cfg i pre
  | edge {i j : Nat} {blk : Block} {rest : List JOp} :
      cfg[i]? = some blk → j ∈ blk.succs → PathPre cfg j rest →
      PathPre cfg i (blk.ops ++ rest)

/-- Every path to a return block is, in particular, a finite execution. -/
theorem PathIn.toPathPre {cfg : CFG} {i : Nat} {ops : List JOp} (h : PathIn cfg i ops) :
    PathPre cfg i ops := by
  induction h with
  | ret hci _ _ => exact .stop hci (List.prefix_refl _)
  | edge hci hj _ ih => exact .edge hci hj ih

/-- `stepBlock` soundness for runs that may stop anywhere in the block or go
    on with `rest` from any state the post-invariant describes. -/
theorem stepBlock_pre {os : List JOp} {abs abs' : Abs} {st : JState}
    (hi : AbsInv abs st) (hs : stepBlock os abs = some abs') :
    (∀ pre, pre <+: os → runJCPre pre st = true) ∧
    (∀ rest, (∀ st', AbsInv abs' st' → runJCPre rest st' = true) →
      runJCPre (os ++ rest) st = true) := by
  induction os generalizing abs st with
  | nil =>
    simp only [stepBlock, Option.some.injEq] at hs; subst hs
    refine ⟨fun pre hp => ?_, fun rest hrest => hrest st hi⟩
    rw [List.prefix_nil.mp hp]; rfl
  | cons o os ih =>
    simp only [stepBlock] at hs
    cases h1 : stepAbs abs o with
    | none => simp [h1] at hs
    | some abs1 =>
      simp only [h1] at hs
      obtain ⟨st1, hsc, ⟨hi1⟩⟩ := stepAbs_sound hi h1
      obtain ⟨ihp, ihr⟩ := ih hi1 hs
      refine ⟨fun pre hp => ?_, fun rest hrest => ?_⟩
      · cases pre with
        | nil => rfl
        | cons p ps =>
          obtain ⟨rfl, hps⟩ := List.cons_prefix_cons.mp hp
          simp only [runJCPre, hsc]
          exact ihp ps hps
      · simp only [List.cons_append, runJCPre, hsc]
        exact ihr rest hrest

/-- The per-block facts `checkCFG` establishes, as a proposition. -/
theorem checkCFG_blocks {n : Nat} {cfg : CFG} {invs : List Abs}
    (h : checkCFG n cfg invs = true) :
    (∃ inv0, invs[0]? = some inv0 ∧ subAbs (Abs.init n) inv0 = true) ∧
    ∀ i, i < cfg.length →
      ∃ blk inv post, cfg[i]? = some blk ∧ invs[i]? = some inv ∧
        stepBlock blk.ops inv = some post ∧
        (blk.succs = [] → blk.isRet = true → retOK post = true) ∧
        ∀ j ∈ blk.succs, ∃ invJ, invs[j]? = some invJ ∧ subAbs post invJ = true := by
  unfold checkCFG at h
  simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at h
  obtain ⟨⟨_, _⟩, hrest⟩ := h
  cases h0 : invs[0]? with
  | none => simp [h0] at hrest
  | some inv0 =>
    simp only [h0, Bool.and_eq_true, List.all_eq_true, List.mem_range] at hrest
    obtain ⟨hsub0, hblksB⟩ := hrest
    refine ⟨⟨inv0, rfl, hsub0⟩, fun i hi => ?_⟩
    have hb := hblksB i hi
    cases hci : cfg[i]? with
    | none => simp [hci] at hb
    | some blk =>
      cases hinvi : invs[i]? with
      | none => simp [hci, hinvi] at hb
      | some inv =>
        simp only [hci, hinvi] at hb
        cases hsb : stepBlock blk.ops inv with
        | none => simp [hsb] at hb
        | some post =>
          simp only [hsb] at hb
          refine ⟨blk, inv, post, rfl, rfl, hsb, fun hnil hret => ?_, fun j hj => ?_⟩
          · simpa [hnil, hret] using hb
          · have hne : blk.succs.isEmpty = false := by
              cases h : blk.succs with
              | nil => rw [h] at hj; cases hj
              | cons _ _ => rfl
            simp only [hne, Bool.false_eq_true, ↓reduceIte, List.all_eq_true] at hb
            have hbj := hb j hj
            cases hjinv : invs[j]? with
            | none => simp [hjinv] at hbj
            | some invJ => exact ⟨invJ, rfl, by simpa [hjinv] using hbj⟩

/-- **Prefix safety (`checkCFG_prefix_sound`)**: if `checkCFG n cfg invs = true`,
    no finite execution from entry block `0` — one that returns, one that stops
    at a panicking call, one that ends in a block terminated by `unreachable`,
    or one cut off anywhere — performs a failing step: no double free, no use
    after release, no release or sink handover of a borrowed block, and at every
    `panicPt` the journal drains every live block exactly once. -/
theorem checkCFG_prefix_sound (n : Nat) (cfg : CFG) (invs : List Abs)
    (h : checkCFG n cfg invs = true) :
    ∀ ops, PathPre cfg 0 ops → runJCPre ops JState.init = true := by
  obtain ⟨⟨inv0, h0, hsub0⟩, hblks⟩ := checkCFG_blocks h
  suffices key : ∀ {i : Nat} {ops : List JOp}, PathPre cfg i ops →
      ∀ {inv : Abs} {st : JState}, invs[i]? = some inv → AbsInv inv st →
        runJCPre ops st = true from
    fun ops hp => key hp h0 (subAbs_sound (absInv_init n) hsub0)
  intro i ops hp
  induction hp with
  | @stop i blk pre hci hpre =>
    intro inv st hinv hi
    obtain ⟨blk', inv', post, hci', hinv', hsb, _, _⟩ :=
      hblks i (List.getElem?_eq_some_iff.mp hci).1
    rw [hci] at hci'; cases hci'
    rw [hinv] at hinv'; cases hinv'
    exact (stepBlock_pre hi hsb).1 pre hpre
  | @edge i j blk rest hci hj _ ih =>
    intro inv st hinv hi
    obtain ⟨blk', inv', post, hci', hinv', hsb, _, hsucc⟩ :=
      hblks i (List.getElem?_eq_some_iff.mp hci).1
    rw [hci] at hci'; cases hci'
    rw [hinv] at hinv'; cases hinv'
    obtain ⟨invJ, hinvJ, hsub⟩ := hsucc j hj
    exact (stepBlock_pre hi hsb).2 rest (fun st' hi' => ih hinvJ (subAbs_sound hi' hsub))

/-- Prefix safety for every function of a program's `Drops.lean` certificate. -/
theorem checkCFGs_prefix_sound (fns : List FnCFG) (h : checkCFGs fns = true) :
    ∀ f ∈ fns, ∀ ops, PathPre f.cfg 0 ops → runJCPre ops JState.init = true := by
  intro f hf ops hp
  unfold checkCFGs at h
  exact checkCFG_prefix_sound f.slots f.cfg f.invs (checkCFGF_eq _ _ _ ▸ List.all_eq_true.mp h f hf) ops hp

/-! ## Refutations: a concrete failing run, checked by the kernel (AGORA-1056)

When nurl-cert's checker refuses a function (a *mismatch*), the refusal is
not left to it: it writes the graph it read and a run along it that fails,
and the kernel checks that run. A refuted graph has no invariants at all
under which `checkCFG` accepts it (`refutesPre_no_witness`,
`refutesRet_no_witness`): whatever witness a faulty checker produced, Lean
would refuse it. -/

/-- The operations of the run that starts in block `i`, follows the edges to
    the blocks `bs` in turn, and stops after the first `k` operations of the
    last block. `none` when a step is not an edge of `cfg`. -/
def walkOps (cfg : CFG) : Nat → List Nat → Nat → Option (List JOp)
  | i, [], k => (cfg[i]?).map fun b => b.ops.take k
  | i, j :: bs, k =>
    match cfg[i]? with
    | some b => if j ∈ b.succs then (walkOps cfg j bs k).map (b.ops ++ ·) else none
    | none => none

theorem walkOps_pathPre {cfg : CFG} :
    ∀ {i : Nat} {bs : List Nat} {k : Nat} {ops : List JOp},
      walkOps cfg i bs k = some ops → PathPre cfg i ops
  | i, [], k, ops, h => by
    unfold walkOps at h
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb, Option.map_some, Option.some.injEq] at h
      subst h
      exact .stop hb (List.take_prefix k b.ops)
  | i, j :: bs, k, ops, h => by
    unfold walkOps at h
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb] at h
      by_cases hj : j ∈ b.succs
      · simp only [hj, ↓reduceIte] at h
        cases hw : walkOps cfg j bs k with
        | none => simp [hw] at h
        | some rest =>
          simp only [hw, Option.map_some, Option.some.injEq] at h
          subst h
          exact .edge hb hj (walkOps_pathPre hw)
      · simp [hj] at h

/-- The operations of the run from block `i` along the blocks `bs`, whole,
    ending in a return block. -/
def walkRet (cfg : CFG) : Nat → List Nat → Option (List JOp)
  | i, [] =>
    match cfg[i]? with
    | some b => if b.succs = [] ∧ b.isRet = true then some b.ops else none
    | none => none
  | i, j :: bs =>
    match cfg[i]? with
    | some b => if j ∈ b.succs then (walkRet cfg j bs).map (b.ops ++ ·) else none
    | none => none

theorem walkRet_pathIn {cfg : CFG} :
    ∀ {i : Nat} {bs : List Nat} {ops : List JOp},
      walkRet cfg i bs = some ops → PathIn cfg i ops
  | i, [], ops, h => by
    unfold walkRet at h
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb] at h
      by_cases hr : b.succs = [] ∧ b.isRet = true
      · simp only [hr, and_self, ↓reduceIte, Option.some.injEq] at h
        subst h
        exact .ret hb hr.1 hr.2
      · simp [hr] at h
  | i, j :: bs, ops, h => by
    unfold walkRet at h
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb] at h
      by_cases hj : j ∈ b.succs
      · simp only [hj, ↓reduceIte] at h
        cases hw : walkRet cfg j bs with
        | none => simp [hw] at h
        | some rest =>
          simp only [hw, Option.map_some, Option.some.injEq] at h
          subst h
          exact .edge hb hj (walkRet_pathIn hw)
      · simp [hj] at h

/-- A finite run from the entry along `bs`, stopped after `k` operations of
    its last block, takes a failing step: a double free, a use after release,
    a release or hand-on of a borrowed block, or a journal drain that is not
    exact. -/
def refutesPre (cfg : CFG) (bs : List Nat) (k : Nat) : Bool :=
  match walkOps cfg 0 bs k with
  | some ops => !runJCPre ops JState.init
  | none => false

/-- A run from the entry along `bs` to a return fails: a step fails, or a
    block is left live or registered at the return. -/
def refutesRet (cfg : CFG) (bs : List Nat) : Bool :=
  match walkRet cfg 0 bs with
  | some ops => !runJC ops JState.init
  | none => false

theorem refutesPre_sound {cfg : CFG} {bs : List Nat} {k : Nat}
    (h : refutesPre cfg bs k = true) :
    ∃ ops, PathPre cfg 0 ops ∧ runJCPre ops JState.init = false := by
  unfold refutesPre at h
  cases hw : walkOps cfg 0 bs k with
  | none => simp [hw] at h
  | some ops =>
    simp only [hw, Bool.not_eq_true'] at h
    exact ⟨ops, walkOps_pathPre hw, h⟩

theorem refutesRet_sound {cfg : CFG} {bs : List Nat}
    (h : refutesRet cfg bs = true) :
    ∃ ops, PathIn cfg 0 ops ∧ runJC ops JState.init = false := by
  unfold refutesRet at h
  cases hw : walkRet cfg 0 bs with
  | none => simp [hw] at h
  | some ops =>
    simp only [hw, Bool.not_eq_true'] at h
    exact ⟨ops, walkRet_pathIn hw, h⟩

/-- **A refuted graph has no witness**: no invariants make `checkCFG` accept
    a graph with a failing finite run. -/
theorem refutesPre_no_witness {cfg : CFG} {bs : List Nat} {k : Nat}
    (h : refutesPre cfg bs k = true) : ∀ n invs, checkCFG n cfg invs = false := by
  intro n invs
  obtain ⟨ops, hp, hf⟩ := refutesPre_sound h
  cases hc : checkCFG n cfg invs with
  | false => rfl
  | true =>
    have := checkCFG_prefix_sound n cfg invs hc ops hp
    rw [hf] at this; cases this

theorem refutesRet_no_witness {cfg : CFG} {bs : List Nat}
    (h : refutesRet cfg bs = true) : ∀ n invs, checkCFG n cfg invs = false := by
  intro n invs
  obtain ⟨ops, hp, hf⟩ := refutesRet_sound h
  cases hc : checkCFG n cfg invs with
  | false => rfl
  | true =>
    have := checkCFG_sound n cfg invs hc ops hp
    rw [hf] at this; cases this

/-! ### Protections: a value moved that the source never moves

D0b and D0d compare the LLVM with the core IR: a binding the program never
moves (D0b), or moves on one arm only (D0d), or a temporary it never moves
(D0d), must not be handed on by the LLVM elsewhere. Such a graph can be
memory-safe, so `checkCFG` may accept it; what it breaks is the source's
moves. Its refutation is a run along it that hands such a slot's live block
on (`off`, `clr` or `sink` while its flag is set and its block live) in a
block the protection does not allow. -/

/-- A protection: a slot, and the blocks it may be handed on in (none for a
    binding or temporary never moved, the arm's blocks for a one-arm move). -/
abbrev Prot := List (Slot × List Nat)

/-- Does `op`, run in block `blk` from `st`, hand on a protected slot's live block? -/
def handsOn (prot : Prot) (blk : Nat) (st : JState) : JOp → Bool
  | .off s | .clr s | .sink s =>
    prot.any (fun p => p.1 == s && !(p.2.contains blk)) && st.fr.flg s &&
      (match st.fr.val s with | some b => st.live.contains b | none => false)
  | _ => false

/-- Some step of the run (each op with its block) hands a protected block on,
    every step before it running without failure. -/
def runHandsOn (prot : Prot) : List (Nat × JOp) → JState → Bool
  | [], _ => false
  | (blk, o) :: os, st =>
    handsOn prot blk st o ||
      match stepJC st o with
      | some st' => runHandsOn prot os st'
      | none => false

/-- `walkOps`, each op tagged with its block. -/
def walkOpsB (cfg : CFG) : Nat → List Nat → Nat → Option (List (Nat × JOp))
  | i, [], k => (cfg[i]?).map fun b => (b.ops.take k).map (i, ·)
  | i, j :: bs, k =>
    match cfg[i]? with
    | some b => if j ∈ b.succs then (walkOpsB cfg j bs k).map (b.ops.map (i, ·) ++ ·) else none
    | none => none

theorem walkOpsB_walkOps {cfg : CFG} :
    ∀ {i : Nat} {bs : List Nat} {k : Nat} {l : List (Nat × JOp)},
      walkOpsB cfg i bs k = some l → walkOps cfg i bs k = some (l.map Prod.snd)
  | i, [], k, l, h => by
    unfold walkOpsB at h; unfold walkOps
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb, Option.map_some, Option.some.injEq] at h ⊢
      subst h; simp [List.map_map, Function.comp_def]
  | i, j :: bs, k, l, h => by
    unfold walkOpsB at h; unfold walkOps
    cases hb : cfg[i]? with
    | none => simp [hb] at h
    | some b =>
      simp only [hb] at h ⊢
      by_cases hj : j ∈ b.succs
      · simp only [hj, ↓reduceIte] at h ⊢
        cases hw : walkOpsB cfg j bs k with
        | none => simp [hw] at h
        | some rest =>
          simp only [hw, Option.map_some, Option.some.injEq] at h
          subst h
          rw [walkOpsB_walkOps hw]
          simp [List.map_map, Function.comp_def]
      · simp [hj] at h

/-- A run from the entry along `bs`, stopped after `k` operations of its last
    block, hands a protected slot's live block on where `prot` forbids it. -/
def refutesKeep (cfg : CFG) (prot : Prot) (bs : List Nat) (k : Nat) : Bool :=
  match walkOpsB cfg 0 bs k with
  | some l => runHandsOn prot l JState.init
  | none => false

theorem refutesKeep_sound {cfg : CFG} {prot : Prot} {bs : List Nat} {k : Nat}
    (h : refutesKeep cfg prot bs k = true) :
    ∃ l : List (Nat × JOp), PathPre cfg 0 (l.map Prod.snd) ∧ runHandsOn prot l JState.init = true := by
  unfold refutesKeep at h
  cases hw : walkOpsB cfg 0 bs k with
  | none => simp [hw] at h
  | some l =>
    simp only [hw] at h
    exact ⟨l, walkOps_pathPre (walkOpsB_walkOps hw), h⟩

example : refutesKeep [⟨[.new 0, .copy 1 0, .off 0, .sink 1], [], true⟩] [(0, [])] [] 4 = true := by
  decide +kernel

/-- A refutation witness: a double release, and a value left live at a return. -/
example : refutesPre [⟨[.new 0, .drop 0, .dropForce 0], [], true⟩] [] 3 = true := by decide +kernel
example : refutesRet [⟨[.new 0, .new 1], [1, 2], false⟩, ⟨[.drop 0, .drop 1], [], true⟩,
    ⟨[.drop 0], [], true⟩] [2] = true := by decide +kernel

/-! ## Witnesses -/

/-- Branch-move witness (`owner_assigned_on_one_branch`): `v` and `w` allocated;
    on branch 1 `w` is dropped, `v` moves into `w` (`copy w v; off v`); on
    branch 2 nothing moves; at join `v` is `maybe`, `w` is `live`; both drop
    safely at exit. -/
def wBranchCFG : CFG :=
  [ ⟨[.new 0, .new 1], [1, 2], false⟩,
    ⟨[.drop 1, .copy 1 0, .off 0], [3], false⟩,
    ⟨[], [3], false⟩,
    ⟨[.drop 0, .drop 1], [], true⟩ ]

def wBranchInvs : List Abs :=
  [ Abs.init 2,
    ⟨[.live 0, .live 1], [], 2⟩,
    ⟨[.live 0, .live 1], [], 2⟩,
    ⟨[.maybe 0 false, .live 1], [], 2⟩ ]

theorem wBranch_ok : checkCFG 2 wBranchCFG wBranchInvs = true := by decide +kernel

theorem wBranch_safe : ∀ ops, PathIn wBranchCFG 0 ops → runJC ops JState.init = true :=
  checkCFG_sound 2 wBranchCFG wBranchInvs wBranch_ok

/-- Journal witness: slot 0 allocated, journaled under its own flag, across a
    panicking call, then forgotten and dropped. -/
def wJournalCFG : CFG :=
  [ ⟨[.new 0, .jpush 0 0, .panicPt, .jforget 0, .drop 0], [], true⟩ ]

theorem wJournal_ok : checkCFG 1 wJournalCFG [Abs.init 1] = true := by decide +kernel

theorem wJournal_safe : ∀ ops, PathIn wJournalCFG 0 ops → runJC ops JState.init = true :=
  checkCFG_sound 1 wJournalCFG [Abs.init 1] wJournal_ok

/-- Negative witnesses: every bug class is rejected by `checkCFG`! -/
example : checkCFG 1 [⟨[.new 0, .drop 0, .read 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 1 [⟨[.lent 0, .sink 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 1 [⟨[.lent 0, .dropForce 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 1 [⟨[.new 0, .sink 0, .drop 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 1 [⟨[.new 0, .sink 0, .sink 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 1 [⟨[.new 0, .panicPt, .drop 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 2 [⟨[.new 0, .jpush 0 1, .panicPt, .jforget 0, .drop 0], [], true⟩] [Abs.init 2] = false := by decide
example : checkCFG 1 [⟨[.new 0, .jpush 0 0, .sink 0, .panicPt, .jforget 0], [], true⟩] [Abs.init 1] = false := by decide
example : checkCFG 2 [⟨[.new 0, .jpush 0 0, .copy 1 0, .jpush 1 1, .panicPt, .jforget 1, .jforget 0, .drop 0], [], true⟩] [Abs.init 2] = false := by decide

/-- (AGORA-1082) A witness may count its groups from anywhere: a block of 8
    operations from a state whose next group is 2^31 is stepped on the list
    (`stepBlockH`), where the tree's group sets would be numbers of 2^31
    bits, and `checkCFGs` accepts it, as `checkCFG` does. -/
example : checkCFGs [⟨1, [⟨[.read 0, .read 0, .read 0, .read 0, .read 0, .read 0, .new 0, .drop 0], [], true⟩],
    [⟨[.empty], [], 2147483648⟩]⟩] = true := by decide +kernel

end D

