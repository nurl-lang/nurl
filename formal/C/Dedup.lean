module

@[expose] public section

/-!
# Duplicate-free dependency lists (AGORA-988)

A1's and A2's typing rules build dependency lists by concatenation: a push
appends what the pushed value depends on, a call appends what its arguments
hold, in every kind. The checkers compute those contexts exactly, so a
dependency already listed is listed again. github#2242's review showed the
growth is geometric: a slice read from a `Vec` of slices and pushed back,
15 times over, leaves 14,348,907 entries for one dependency.

Every clause of `Weaker` is stated by membership, so an entry with the
duplicates dropped from its lists is weaker than the entry it came from
(`EntryWeaker.dedup2` for A2, `EntryWeaker.dedup1` for A1). The checkers
drop them where a push or a call makes them, and justify it with one `sub`
step: on the context the call's continuation starts from (`C.settleT`,
`C.settleL1`), or on the context a push ends in (`C.settleOutT`,
`C.settleOutL1`), once the checker has decided that the result is well
formed. No typing rule changes.

This file holds the parts that know nothing of A1 or A2: `dedupL`, which
keeps each element at its first occurrence, and the tables (`tblOf`,
`ctxOfTbl`) a checker reads a context into once, over its finite domain.
-/

namespace C

/-- `l` with each element kept at its first occurrence. -/
def dedupL {α : Type} [DecidableEq α] : List α → List α
  | [] => []
  | a :: l => a :: (dedupL l).filter (fun b => !decide (b = a))

theorem mem_dedupL {α : Type} [DecidableEq α] {a : α} : ∀ {l : List α}, a ∈ dedupL l ↔ a ∈ l
  | [] => by simp [dedupL]
  | b :: l => by
    have ih := @mem_dedupL α _ a l
    simp only [dedupL, List.mem_cons, List.mem_filter, ih, Bool.not_eq_true', decide_eq_false_iff_not]
    constructor
    · rintro (h | ⟨h, _⟩)
      · exact Or.inl h
      · exact Or.inr h
    · rintro (h | h)
      · exact Or.inl h
      · by_cases e : a = b
        · exact Or.inl e
        · exact Or.inr ⟨h, e⟩

theorem dedupL_sub {α : Type} [DecidableEq α] {l : List α} : dedupL l ⊆ l := fun _ h => mem_dedupL.mp h

theorem sub_dedupL {α : Type} [DecidableEq α] {l : List α} : l ⊆ dedupL l := fun _ h => mem_dedupL.mpr h

/-- A binary radix tree mapping `Nat` to `Option β`: `0` is at the root;
    `n > 0` branches on `n % 2` (`1` left, `0` right) with key `(n - 1) / 2`.
    Lookup and insert take `O(log n)` steps in the kernel (`Nat` division and
    mod are kernel primitives), rather than scanning a linear list. -/
inductive CtxT (β : Type) where
  | empty
  | node (val : Option β) (l r : CtxT β)

/-- The value at `n`. Written on the tree's recursor and the kernel's own
    number operations: a step down is one reduction and three operations on
    literals, where the same walk written as a recursive definition
    (`CtxT.getC`, which compiled code runs) costs the kernel some forty
    reductions. Every read of a context in the checkers is this walk. -/
noncomputable def CtxT.get {β : Type} (t : CtxT β) : Nat → Option β :=
  CtxT.rec (motive := fun _ => Nat → Option β) (fun _ => none)
    (fun val _ _ gl gr n => Bool.rec (motive := fun _ => Option β)
      (Bool.rec (motive := fun _ => Option β) (gr (Nat.div (Nat.sub n 1) 2)) (gl (Nat.div (Nat.sub n 1) 2))
        (Nat.beq (Nat.mod n 2) 1))
      val (Nat.beq n 0)) t

theorem CtxT.get_empty {β : Type} (n : Nat) : (CtxT.empty : CtxT β).get n = none := rfl

theorem CtxT.get_node {β : Type} (val : Option β) (l r : CtxT β) (n : Nat) :
    (CtxT.node val l r).get n =
      if n == 0 then val
      else if n % 2 == 1 then l.get ((n - 1) / 2)
      else r.get ((n - 1) / 2) := by
  have h : ∀ a b : Nat, (a == b) = Nat.beq a b := fun a b => by
    rw [Bool.eq_iff_iff, beq_iff_eq, Nat.beq_eq]
  rw [h, h]
  show Bool.rec (motive := fun _ => Option β) (Bool.rec (motive := fun _ => Option β) (r.get ((n - 1) / 2))
    (l.get ((n - 1) / 2)) (Nat.beq (n % 2) 1)) val (Nat.beq n 0) = _
  cases Nat.beq n 0 with
  | true => rfl
  | false => cases Nat.beq (n % 2) 1 <;> rfl

def CtxT.getC {β : Type} : CtxT β → Nat → Option β
  | .empty, _ => none
  | .node val l r, n =>
    if n == 0 then val
    else if n % 2 == 1 then l.getC ((n - 1) / 2)
    else r.getC ((n - 1) / 2)

@[csimp] theorem CtxT.get_eq_getC : @CtxT.get = @CtxT.getC := by
  funext β t
  induction t with
  | empty => funext n; rfl
  | node val l r hl hr => funext n; rw [CtxT.get_node, CtxT.getC, hl, hr]

/-- A node, or the empty tree for a node of nothing. (`CtxT.mkNodeC`, on
    the recursors: `CtxT.get`'s reason.) -/
noncomputable def CtxT.mkNode {β : Type} (val : Option β) (l r : CtxT β) : CtxT β :=
  Option.rec (motive := fun _ => CtxT β)
    (CtxT.rec (motive := fun _ => CtxT β)
      (CtxT.rec (motive := fun _ => CtxT β) .empty (fun v a b _ _ => .node none .empty (.node v a b)) r)
      (fun v a b _ _ => .node none (.node v a b) r) l)
    (fun x => .node (some x) l r) val

def CtxT.mkNodeC {β : Type} (val : Option β) (l r : CtxT β) : CtxT β :=
  match val, l, r with
  | none, .empty, .empty => .empty
  | _, _, _ => .node val l r

@[csimp] theorem CtxT.mkNode_eq : @CtxT.mkNode = @CtxT.mkNodeC := by
  funext β val l r
  cases val <;> cases l <;> cases r <;> rfl

theorem CtxT.get_mkNode {β : Type} (val : Option β) (l r : CtxT β) (n : Nat) :
    (CtxT.mkNode val l r).get n = (CtxT.node val l r).get n := by
  rw [CtxT.mkNode_eq]; unfold CtxT.mkNodeC
  split
  · simp only [CtxT.get_empty, CtxT.get_node]; split
    · rfl
    · split <;> rfl
  · rfl

/-- `mkNode` with its left tree `l` built first, and with its right one. A
    node that held a tree not made yet would keep the change before it
    inside, and that one the one before: a chain as long as the function,
    which the kernel then goes down at once. -/
noncomputable def CtxT.mkNodeL {β : Type} (val : Option β) (l r : CtxT β) : CtxT β :=
  CtxT.rec (motive := fun _ => CtxT β) (CtxT.mkNode val .empty r) (fun v a b _ _ => .node val (.node v a b) r) l

noncomputable def CtxT.mkNodeR {β : Type} (val : Option β) (l r : CtxT β) : CtxT β :=
  CtxT.rec (motive := fun _ => CtxT β) (CtxT.mkNode val l .empty) (fun v a b _ _ => .node val l (.node v a b)) r

theorem CtxT.mkNodeL_eq {β : Type} (val : Option β) (l r : CtxT β) : CtxT.mkNodeL val l r = CtxT.mkNode val l r := by
  cases l <;> cases val <;> cases r <;> rfl

theorem CtxT.mkNodeR_eq {β : Type} (val : Option β) (l r : CtxT β) : CtxT.mkNodeR val l r = CtxT.mkNode val l r := by
  cases r <;> cases val <;> cases l <;> rfl

/-- `t` with `v` at `n` (`fuel`: more than `n`). (`CtxT.setGoC`, on the
    recursors: `CtxT.get`'s reason.) -/
noncomputable def CtxT.setGo {β : Type} (fuel : Nat) (t : CtxT β) (n : Nat) (v : Option β) : CtxT β :=
  Nat.rec (motive := fun _ => CtxT β → Nat → CtxT β) (fun t _ => t)
    (fun _ ih t n => Bool.rec (motive := fun _ => CtxT β)
      (Bool.rec (motive := fun _ => CtxT β)
        (CtxT.rec (motive := fun _ => CtxT β)
          (Option.rec (motive := fun _ => CtxT β) .empty
            (fun _ => CtxT.mkNodeR none .empty (ih .empty (Nat.div (Nat.sub n 1) 2))) v)
          (fun val l r _ _ => CtxT.mkNodeR val l (ih r (Nat.div (Nat.sub n 1) 2))) t)
        (CtxT.rec (motive := fun _ => CtxT β)
          (Option.rec (motive := fun _ => CtxT β) .empty
            (fun _ => CtxT.mkNodeL none (ih .empty (Nat.div (Nat.sub n 1) 2)) .empty) v)
          (fun val l r _ _ => CtxT.mkNodeL val (ih l (Nat.div (Nat.sub n 1) 2)) r) t)
        (Nat.beq (Nat.mod n 2) 1))
      (CtxT.rec (motive := fun _ => CtxT β) (CtxT.mkNode v .empty .empty) (fun _ l r _ _ => CtxT.mkNode v l r) t)
      (Nat.beq n 0)) fuel t n

def CtxT.setGoC {β : Type} : Nat → CtxT β → Nat → Option β → CtxT β
  | 0, t, _, _ => t
  | fuel + 1, t, n, v =>
    if n == 0 then
      match t with
      | .empty => CtxT.mkNode v .empty .empty
      | .node _ l r => CtxT.mkNode v l r
    else if n % 2 == 1 then
      match t with
      | .empty =>
        match v with
        | none => .empty
        | some _ => CtxT.mkNode none (setGoC fuel .empty ((n - 1) / 2) v) .empty
      | .node val l r => CtxT.mkNode val (setGoC fuel l ((n - 1) / 2) v) r
    else
      match t with
      | .empty =>
        match v with
        | none => .empty
        | some _ => CtxT.mkNode none .empty (setGoC fuel .empty ((n - 1) / 2) v)
      | .node val l r => CtxT.mkNode val l (setGoC fuel r ((n - 1) / 2) v)

@[csimp] theorem CtxT.setGo_eq : @CtxT.setGo = @CtxT.setGoC := by
  have h : ∀ a b : Nat, (a == b) = Nat.beq a b := fun a b => by
    rw [Bool.eq_iff_iff, beq_iff_eq, Nat.beq_eq]
  funext β fuel
  induction fuel with
  | zero => rfl
  | succ fuel ih =>
    funext t n v
    unfold CtxT.setGoC
    rw [h, h, ← ih]
    show Bool.rec (motive := fun _ => CtxT β) (Bool.rec (motive := fun _ => CtxT β) _ _ (Nat.beq (n % 2) 1)) _
      (Nat.beq n 0) = _
    cases Nat.beq n 0 with
    | true => cases t <;> rfl
    | false =>
      cases Nat.beq (n % 2) 1 <;> cases t <;> first
        | exact CtxT.mkNodeL_eq _ _ _
        | exact CtxT.mkNodeR_eq _ _ _
        | (cases v <;> first | rfl | exact CtxT.mkNodeL_eq _ _ _ | exact CtxT.mkNodeR_eq _ _ _)

def CtxT.set {β : Type} (t : CtxT β) (n : Nat) (v : Option β) : CtxT β :=
  CtxT.setGo (n + 1) t n v

theorem CtxT.get_setGo {β : Type} : ∀ (fuel : Nat) (t : CtxT β) (n m : Nat) (v : Option β),
    n < fuel → (CtxT.setGo fuel t n v).get m = if m = n then v else t.get m
  | 0, _, _, _, _, h => by omega
  | fuel + 1, t, n, m, v, h => by
    rw [CtxT.setGo_eq]; unfold CtxT.setGoC; rw [← CtxT.setGo_eq]
    by_cases hn : n = 0
    · subst hn
      simp only [beq_self_eq_true, ↓reduceIte]
      cases t with
      | empty =>
        rw [CtxT.get_mkNode]
        by_cases hm : m = 0
        · subst hm; simp [CtxT.get_empty, CtxT.get_node]
        · have hm0 : (m == 0) = false := by simpa using hm
          simp only [CtxT.get_empty, CtxT.get_node, hm0, Bool.false_eq_true, ↓reduceIte, hm]
          split <;> rfl
      | node val l r =>
        rw [CtxT.get_mkNode]
        by_cases hm : m = 0
        · subst hm; simp [CtxT.get_empty, CtxT.get_node]
        · have hm0 : (m == 0) = false := by simpa using hm
          simp only [CtxT.get_empty, CtxT.get_node, hm0, Bool.false_eq_true, ↓reduceIte, hm]
    · have hn0 : (n == 0) = false := by simpa using hn
      simp only [hn0, Bool.false_eq_true, ↓reduceIte]
      have hlt : (n - 1) / 2 < fuel := by omega
      by_cases hnp : n % 2 = 1
      · have hnpb : (n % 2 == 1) = true := by simpa using hnp
        simp only [hnpb, ↓reduceIte]
        cases t with
        | empty =>
          cases v with
          | none =>
            simp only [CtxT.get_empty, CtxT.get_node]; split <;> rfl
          | some e =>
            rw [CtxT.get_mkNode]
            by_cases hm : m = 0
            · subst hm; simp [CtxT.get_empty, CtxT.get_node, Ne.symm hn]
            · have hm0 : (m == 0) = false := by simpa using hm
              by_cases hmp : m % 2 = 1
              · have hmpb : (m % 2 == 1) = true := by simpa using hmp
                simp only [CtxT.get_empty, CtxT.get_node, hm0, hmpb, Bool.false_eq_true, ↓reduceIte]
                rw [CtxT.get_setGo fuel .empty ((n - 1) / 2) ((m - 1) / 2) (some e) hlt]
                have heq : ((m - 1) / 2 = (n - 1) / 2) ↔ (m = n) := by omega
                simp [heq, CtxT.get_empty, CtxT.get_node]
              · have hmpb : (m % 2 == 1) = false := by simpa using hmp
                have hne : m ≠ n := by omega
                simp [CtxT.get_empty, CtxT.get_node, hm0, hmpb, hne]
        | node val l r =>
          rw [CtxT.get_mkNode]
          by_cases hm : m = 0
          · subst hm; simp [CtxT.get_empty, CtxT.get_node, Ne.symm hn]
          · have hm0 : (m == 0) = false := by simpa using hm
            by_cases hmp : m % 2 = 1
            · have hmpb : (m % 2 == 1) = true := by simpa using hmp
              simp only [CtxT.get_empty, CtxT.get_node, hm0, hmpb, Bool.false_eq_true, ↓reduceIte]
              rw [CtxT.get_setGo fuel l ((n - 1) / 2) ((m - 1) / 2) v hlt]
              have heq : ((m - 1) / 2 = (n - 1) / 2) ↔ (m = n) := by omega
              simp [heq]
            · have hmpb : (m % 2 == 1) = false := by simpa using hmp
              have hne : m ≠ n := by omega
              simp [CtxT.get_empty, CtxT.get_node, hm0, hmpb, hne]
      · have hnpb : (n % 2 == 1) = false := by simpa using hnp
        simp only [hnpb, Bool.false_eq_true, ↓reduceIte]
        cases t with
        | empty =>
          cases v with
          | none =>
            simp only [CtxT.get_empty, CtxT.get_node]; split <;> rfl
          | some e =>
            rw [CtxT.get_mkNode]
            by_cases hm : m = 0
            · subst hm; simp [CtxT.get_empty, CtxT.get_node, Ne.symm hn]
            · have hm0 : (m == 0) = false := by simpa using hm
              by_cases hmp : m % 2 = 1
              · have hmpb : (m % 2 == 1) = true := by simpa using hmp
                have hne : m ≠ n := by omega
                simp [CtxT.get_empty, CtxT.get_node, hm0, hmpb, hne]
              · have hmpb : (m % 2 == 1) = false := by simpa using hmp
                simp only [CtxT.get_empty, CtxT.get_node, hm0, hmpb, Bool.false_eq_true, ↓reduceIte]
                rw [CtxT.get_setGo fuel .empty ((n - 1) / 2) ((m - 1) / 2) (some e) hlt]
                have heq : ((m - 1) / 2 = (n - 1) / 2) ↔ (m = n) := by omega
                simp [heq, CtxT.get_empty, CtxT.get_node]
        | node val l r =>
          rw [CtxT.get_mkNode]
          by_cases hm : m = 0
          · subst hm; simp [CtxT.get_empty, CtxT.get_node, Ne.symm hn]
          · have hm0 : (m == 0) = false := by simpa using hm
            by_cases hmp : m % 2 = 1
            · have hmpb : (m % 2 == 1) = true := by simpa using hmp
              have hne : m ≠ n := by omega
              simp [CtxT.get_empty, CtxT.get_node, hm0, hmpb, hne]
            · have hmpb : (m % 2 == 1) = false := by simpa using hmp
              simp only [CtxT.get_empty, CtxT.get_node, hm0, hmpb, Bool.false_eq_true, ↓reduceIte]
              rw [CtxT.get_setGo fuel r ((n - 1) / 2) ((m - 1) / 2) v hlt]
              have heq : ((m - 1) / 2 = (n - 1) / 2) ↔ (m = n) := by omega
              simp [heq]

theorem CtxT.get_set {β : Type} (t : CtxT β) (n m : Nat) (v : Option β) :
    (t.set n v).get m = if m = n then v else t.get m :=
  CtxT.get_setGo (n + 1) t n m v (Nat.lt_succ_self n)

/-- `t` with `f` of each value. (`CtxT.mapC`, on the recursors:
    `CtxT.get`'s reason; so are the walks below.) -/
noncomputable def CtxT.map {β : Type} (f : β → β) (t : CtxT β) : CtxT β :=
  CtxT.rec (motive := fun _ => CtxT β) .empty
    (fun val _ _ ml mr => .node (Option.rec (motive := fun _ => Option β) none (fun a => some (f a)) val) ml mr) t

theorem CtxT.map_node {β : Type} (f : β → β) (val : Option β) (l r : CtxT β) :
    (CtxT.node val l r).map f = .node (val.map f) (l.map f) (r.map f) := by cases val <;> rfl

def CtxT.mapC {β : Type} (f : β → β) : CtxT β → CtxT β
  | .empty => .empty
  | .node val l r => .node (val.map f) (l.mapC f) (r.mapC f)

@[csimp] theorem CtxT.map_eq : @CtxT.map = @CtxT.mapC := by
  funext β f t
  induction t with
  | empty => rfl
  | node val l r hl hr => rw [CtxT.map_node, CtxT.mapC, hl, hr]

theorem CtxT.get_map {β : Type} (f : β → β) : ∀ (t : CtxT β) (n : Nat),
    (t.map f).get n = (t.get n).map f
  | .empty, _ => rfl
  | .node val l r, n => by
    simp only [CtxT.map_node, CtxT.get_node]
    split
    · rfl
    · split
      · exact CtxT.get_map f l _
      · exact CtxT.get_map f r _

noncomputable def CtxT.allNone {β : Type} (t : CtxT β) : Bool :=
  CtxT.rec (motive := fun _ => Bool) true
    (fun val _ _ al ar => Option.rec (motive := fun _ => Bool)
      (Bool.rec (motive := fun _ => Bool) false ar al) (fun _ => false) val) t

theorem CtxT.allNone_node {β : Type} (val : Option β) (l r : CtxT β) :
    (CtxT.node val l r).allNone = (val.isNone && l.allNone && r.allNone) := by
  cases val with
  | some _ => rfl
  | none =>
    show Bool.rec (motive := fun _ => Bool) false r.allNone l.allNone = _
    cases l.allNone <;> rfl

def CtxT.allNoneC {β : Type} : CtxT β → Bool
  | .empty => true
  | .node val l r => val.isNone && l.allNoneC && r.allNoneC

@[csimp] theorem CtxT.allNone_eq : @CtxT.allNone = @CtxT.allNoneC := by
  funext β t
  induction t with
  | empty => rfl
  | node val l r hl hr => rw [CtxT.allNone_node, CtxT.allNoneC, hl, hr]

theorem CtxT.allNone_sound {β : Type} : ∀ {t : CtxT β}, t.allNone = true → ∀ v, t.get v = none
  | .empty, _, _ => rfl
  | .node val l r, h, v => by
    simp only [CtxT.allNone_node, Bool.and_eq_true, Option.isNone_iff_eq_none] at h
    rw [CtxT.get_node]
    split
    · exact h.1.1
    · split
      · exact CtxT.allNone_sound h.1.2 _
      · exact CtxT.allNone_sound h.2 _

noncomputable def CtxT.eq {β : Type} [BEq β] (t1 : CtxT β) : CtxT β → Bool :=
  CtxT.rec (motive := fun _ => CtxT β → Bool) (fun t2 => t2.allNone)
    (fun va la ra el er t2 => CtxT.rec (motive := fun _ => Bool) (CtxT.node va la ra).allNone
      (fun vb lb rb _ _ => Bool.rec (motive := fun _ => Bool) false
        (Bool.rec (motive := fun _ => Bool) false (er rb) (el lb)) (va == vb)) t2) t1

theorem CtxT.eq_node {β : Type} [BEq β] (va vb : Option β) (la ra lb rb : CtxT β) :
    (CtxT.node va la ra).eq (.node vb lb rb) = ((va == vb) && la.eq lb && ra.eq rb) := by
  show Bool.rec (motive := fun _ => Bool) false
    (Bool.rec (motive := fun _ => Bool) false (ra.eq rb) (la.eq lb)) (va == vb) = _
  cases va == vb <;> cases la.eq lb <;> rfl

def CtxT.eqC {β : Type} [BEq β] : CtxT β → CtxT β → Bool
  | .empty, .empty => true
  | .empty, t => t.allNone
  | t, .empty => t.allNone
  | .node va la ra, .node vb lb rb => (va == vb) && la.eqC lb && ra.eqC rb

@[csimp] theorem CtxT.eq_eq : @CtxT.eq = @CtxT.eqC := by
  funext β _ t1
  induction t1 with
  | empty => funext t2; cases t2 <;> rfl
  | node va la ra hl hr =>
    funext t2
    cases t2 with
    | empty => rfl
    | node vb lb rb => rw [CtxT.eq_node, CtxT.eqC, hl, hr]

theorem CtxT.eq_sound {β : Type} [BEq β] [LawfulBEq β] : ∀ {t1 t2 : CtxT β},
    t1.eq t2 = true → t1.get = t2.get
  | .empty, .empty, _ => rfl
  | .empty, .node vb lb rb, h => by
    have h' : (CtxT.node vb lb rb).allNone = true := h
    funext v; exact (CtxT.allNone_sound h' v).symm
  | .node va la ra, .empty, h => by
    have h' : (CtxT.node va la ra).allNone = true := h
    funext v; exact CtxT.allNone_sound h' v
  | .node va la ra, .node vb lb rb, h => by
    simp only [CtxT.eq_node, Bool.and_eq_true, beq_iff_eq] at h
    have hl := CtxT.eq_sound h.1.2
    have hr := CtxT.eq_sound h.2
    funext v
    rw [CtxT.get_node, CtxT.get_node]
    split
    · exact h.1.1
    · split
      · exact congrFun hl _
      · exact congrFun hr _

def CtxT.all {β : Type} (p : β → Bool) : CtxT β → Bool
  | .empty => true
  | .node val l r =>
    (match val with | some e => p e | none => true) && l.all p && r.all p

theorem CtxT.all_sound {β : Type} {p : β → Bool} : ∀ {t : CtxT β},
    t.all p = true → ∀ v e, t.get v = some e → p e = true
  | .empty, _, _, _, h => by cases h
  | .node val l r, hall, v, e, hget => by
    simp only [CtxT.all, Bool.and_eq_true] at hall
    rw [CtxT.get_node] at hget
    split at hget
    · rw [hget] at hall; exact hall.1.1
    · split at hget
      · exact CtxT.all_sound hall.1.2 _ _ hget
      · exact CtxT.all_sound hall.2 _ _ hget

/-- `t` with what `g` gives each slot of `D`. (The match has the kernel make
    each tree before the next: a fold that nested them had it go down as many
    levels at once as the function has variables.) -/
def tblGo {β : Type} (g : Nat → Option β) : List Nat → CtxT β → CtxT β
  | [], t => t
  | v :: D, t => match t.set v (g v) with
    | .empty => tblGo g D .empty
    | .node a l r => tblGo g D (.node a l r)

/-- A context over the finite domain `D`, read once into a radix tree: each
    slot of `D` with what `g` gives it. A checker builds it once and passes on
    `ctxOfTbl` of it, so a later read takes `O(bit-length of key)` steps
    (bounded by the tree depth) and never replays how `g` was computed. -/
def tblOf {β : Type} (D : List Nat) (g : Nat → Option β) : CtxT β := tblGo g D .empty

/-- The context a tree gives: the stored entry, none for an absent slot. -/
def ctxOfTbl {β : Type} (T : CtxT β) : Nat → Option β := T.get

theorem tblGo_get {β : Type} (g : Nat → Option β) (v : Nat) :
    ∀ (D : List Nat) (t : CtxT β), (tblGo g D t).get v = if v ∈ D then g v else t.get v
  | [], t => by simp [tblGo]
  | a :: D, t => by
    have hs : tblGo g (a :: D) t = tblGo g D (t.set a (g a)) := by
      rw [tblGo]; cases t.set a (g a) <;> rfl
    rw [hs, tblGo_get g v D, CtxT.get_set]
    by_cases h : v ∈ D
    · simp [h]
    · by_cases ha : v = a
      · subst ha; simp
      · simp [h, ha]

theorem ctxOfTbl_tblOf {β : Type} (g : Nat → Option β) (v : Nat) (D : List Nat) :
    ctxOfTbl (tblOf D g) v = if v ∈ D then g v else none := by
  rw [ctxOfTbl, tblOf, tblGo_get, CtxT.get_empty]

/-- A context that names nothing outside `D`, read into a table over `D`,
    is itself. -/
theorem ctxOfTbl_self {β : Type} {D : List Nat} {Γ : Nat → Option β} (hs : ∀ v, v ∉ D → Γ v = none) :
    ctxOfTbl (tblOf D Γ) = Γ := by
  funext v
  rw [ctxOfTbl_tblOf]
  split
  · rfl
  · rename_i h; exact (hs v h).symm

/-- `Γ`'s entries of `vs` changed by `f`, the rest as they are. -/
def mapAt {β : Type} (f : β → β) (vs : List Nat) (Γ : Nat → Option β) : Nat → Option β := fun v =>
  if v ∈ vs then (Γ v).map f else Γ v

/-- A read of the table of `mapAt` is the context's own entry, or `f` of it. -/
theorem ctxOfTbl_mapAt {β : Type} {D : List Nat} {Γ : Nat → Option β} (hs : ∀ v, v ∉ D → Γ v = none)
    (f : β → β) (vs : List Nat) (v : Nat) :
    ctxOfTbl (tblOf D (mapAt f vs Γ)) v = Γ v ∨ ctxOfTbl (tblOf D (mapAt f vs Γ)) v = (Γ v).map f := by
  rw [ctxOfTbl_tblOf]
  split
  · unfold mapAt; split
    · exact Or.inr rfl
    · exact Or.inl rfl
  · rename_i h; exact Or.inl (hs v h).symm

/-- The table names nothing outside `D`. -/
theorem ctxOfTbl_none {β : Type} {D : List Nat} (g : Nat → Option β) {v : Nat} (h : v ∉ D) :
    ctxOfTbl (tblOf D g) v = none := by
  rw [ctxOfTbl_tblOf]; simp [h]

end C
