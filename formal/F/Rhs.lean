module

public import A2.Semantics
public import F.Expr

@[expose] public section

/-!
# F — right-hand sides with values: structs and options (AGORA-1022)

A binding's or an assignment's right-hand side in the value layer: an
integer expression (`F/Expr.lean`), or a struct or an enum built from
bindings, a field read, a payload taken by a match. These are A2's own
right-hand sides (`A2.Rhs`): A2 already carries a struct's and an enum's
values in its store (`Val.pair`, `Val.inl`, `Val.inr`), so the layer adds
nothing to them but a deterministic choice of A2's rule, and the proof that
it is one (`F.VRhs.eval_sound`).

This cut covers values built from numbers by structs and enums (`Val.flat`):
the trees that own no buffer and no share, so taking, copying and dropping
them frees nothing. An `Option i` is A2's `sum int int` (`none` is `inl 0`).
-/

namespace F

open A2

/-- A value built from numbers by structs and enums: it owns no buffer, no
    share and no code. -/
def Val.flat : Val → Bool
  | .int _ => true
  | .pair v w => Val.flat v && Val.flat w
  | .inl v => Val.flat v
  | .inr v => Val.flat v
  | _ => false

theorem Val.flat_frees {a : Nat → Bool} : ∀ {v : Val}, Val.flat v = true → Frees a v a
  | .int _, _ => .int
  | .pair v w, h => by
    simp only [Val.flat, Bool.and_eq_true] at h
    exact .pair (Val.flat_frees h.1) (Val.flat_frees h.2)
  | .inl v, h => .inl (Val.flat_frees (v := v) h)
  | .inr v, h => .inr (Val.flat_frees (v := v) h)
  | .node .., h => by simp [Val.flat] at h
  | .href _, h => by simp [Val.flat] at h
  | .view .., h => by simp [Val.flat] at h
  | .pkg .., h => by simp [Val.flat] at h
  | .arc .., h => by simp [Val.flat] at h
  | .lk _, h => by simp [Val.flat] at h
  | .cell _, h => by simp [Val.flat] at h

theorem Val.flat_lend : ∀ {v : Val}, Val.flat v = true → lendOf v = v
  | .int _, _ => rfl
  | .pair v w, h => by
    simp only [Val.flat, Bool.and_eq_true] at h
    simp only [lendOf, Val.flat_lend h.1, Val.flat_lend h.2]
  | .inl v, h => by simp only [lendOf, Val.flat_lend (v := v) h]
  | .inr v, h => by simp only [lendOf, Val.flat_lend (v := v) h]
  | .node .., h => by simp [Val.flat] at h
  | .href _, h => by simp [Val.flat] at h
  | .view .., h => by simp [Val.flat] at h
  | .pkg .., h => by simp [Val.flat] at h
  | .arc .., h => by simp [Val.flat] at h
  | .lk _, h => by simp [Val.flat] at h
  | .cell _, h => by simp [Val.flat] at h

theorem Val.flat_noCell {k : Nat} : ∀ {v : Val}, Val.flat v = true → ¬ Sub (.cell k) v
  | .int _, _, hs => by cases hs
  | .pair v w, h, hs => by
    simp only [Val.flat, Bool.and_eq_true] at h
    cases hs with
    | fst hs => exact Val.flat_noCell h.1 hs
    | snd hs => exact Val.flat_noCell h.2 hs
  | .inl v, h, hs => by cases hs with | inl hs => exact Val.flat_noCell (v := v) h hs
  | .inr v, h, hs => by cases hs with | inr hs => exact Val.flat_noCell (v := v) h hs
  | .node .., h, _ => by simp [Val.flat] at h
  | .href _, h, _ => by simp [Val.flat] at h
  | .view .., h, _ => by simp [Val.flat] at h
  | .pkg .., h, _ => by simp [Val.flat] at h
  | .arc .., h, _ => by simp [Val.flat] at h
  | .lk _, h, _ => by simp [Val.flat] at h
  | .cell _, h, _ => by simp [Val.flat] at h

theorem flat_freesL {a : Nat → Bool} : ∀ {es : List Val}, es.all Val.flat = true → FreesL a es a
  | [], _ => .nil
  | e :: es, h => by
    simp only [List.all_cons, Bool.and_eq_true] at h
    exact .cons (Val.flat_frees h.1) (flat_freesL h.2)

/-- A value a binding of this cut may own: a flat one, or a `Vec` of flat
    elements. -/
def Val.simple : Val → Bool
  | .node _ _ _ es => es.all Val.flat
  | .view _ _ _ => true
  | v => Val.flat v

/-- AGORA-1253: a view, which owns nothing: a borrowed binding holding one is
    copied as A2's `EvalR.copy` copies any lent value (a view binding given
    another's value, `: s c b`). -/
def Val.isView : Val → Bool
  | .view _ _ _ => true
  | _ => false

theorem Val.simple_of_flat_or_view {v : Val} (h : (Val.flat v || Val.isView v) = true) :
    Val.simple v = true := by
  cases v <;> simp_all [Val.simple, Val.flat, Val.isView]

/-- AGORA-1117: a text's node holds numbers only, so every element is flat
    (what `dropAlloc` asks of a `Vec` at its scope's end). -/
theorem Val.all_flat_map_int (l : List Nat) : (l.map Val.int).all Val.flat = true := by
  induction l with
  | nil => rfl
  | cons a l ih => simp [Val.flat]

theorem Val.simple_of_flat {v : Val} (h : Val.flat v = true) : Val.simple v = true := by
  cases v <;> simp_all [Val.simple, Val.flat]

/-- What the end of a binding's scope frees, computed: nothing for a borrow,
    a moved slot or a flat value; a `Vec`'s two addresses for a `Vec` of
    flat elements (A2's `DropSlot`, `Frees.node`). -/
def dropAlloc (a : Nat → Bool) : Slot → Option (Nat → Bool)
  | ⟨false, _⟩ => some a
  | ⟨true, none⟩ => some a
  | ⟨true, some (.node _ c d es)⟩ =>
    if es.all Val.flat && a c && upd a c false d then some (upd (upd a c false) d false) else none
  | ⟨true, some v⟩ => if Val.flat v then some a else none

theorem dropAlloc_sound {a a' : Nat → Bool} {sl : Slot} (h : dropAlloc a sl = some a') :
    DropSlot a sl a' := by
  rcases sl with ⟨o, w⟩
  cases o with
  | false => simp only [dropAlloc, Option.some.injEq] at h; subst h; exact .borrowed
  | true =>
    cases w with
    | none => simp only [dropAlloc, Option.some.injEq] at h; subst h; exact .moved
    | some v =>
      cases v with
      | node t c d es =>
        simp only [dropAlloc] at h
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true] at hc
          cases h
          exact .owned (.node hc.1.2 hc.2 (flat_freesL hc.1.1))
        · cases h
      | _ =>
        simp only [dropAlloc] at h
        split at h
        · rename_i hf; cases h; exact .owned (Val.flat_frees hf)
        · cases h

/-- AGORA-1117: a piece of a text a library call makes (`nurl_str_cat`,
    `string_from`, `nurl_str_int`): a literal's bytes, the bytes of a string
    a binding holds, or the decimal digits of a number a binding holds. -/
inductive TPart where
  | lit (bs : List Nat)
  | str (y : Var)
  | num (y : Var)
deriving DecidableEq, Repr

def TPart.rename (ρ : Var → Var) : TPart → TPart
  | .lit bs => .lit bs
  | .str y => .str (ρ y)
  | .num y => .num (ρ y)

/-- The decimal digits of `n`, as bytes, before `acc`, with `f` digits at
    most (20 hold any 64-bit word). -/
def decDigits : Nat → Nat → List Nat → List Nat
  | 0, _, acc => acc
  | f + 1, n, acc => if n < 10 then (48 + n) :: acc else decDigits f (n / 10) ((48 + n % 10) :: acc)

/-- The decimal digits, as bytes, of a 64-bit word read as a signed number
    (the runtime's `nurl_str_int`). -/
def decBytes (n : Nat) : List Nat :=
  if n < 2 ^ 63 then decDigits 20 n [] else 45 :: decDigits 20 (2 ^ 64 - n) []

theorem decDigits_length_le : ∀ (f n : Nat) (acc : List Nat), (decDigits f n acc).length ≤ f + acc.length
  | 0, _, _ => by simp [decDigits]
  | f + 1, n, acc => by
    simp only [decDigits]
    split
    · simp; omega
    · have := decDigits_length_le f (n / 10) ((48 + n % 10) :: acc)
      simp at this ⊢; omega

/-- A number's digits fit a length the `i64` length reads (`VExpr.len` of
    the text `nurl_str_int` makes). -/
theorem decBytes_length_lt (n : Nat) : (decBytes n).length < 18446744073709551616 := by
  unfold decBytes
  split
  · have := decDigits_length_le 20 n []
    simp at this ⊢; omega
  · have := decDigits_length_le 20 (2 ^ 64 - n) []
    simp at this ⊢; omega

/-- A list of integer values, as the numbers they are. -/
def intsOf : List Val → Option (List Nat)
  | [] => some []
  | .int k :: es => (intsOf es).map (k :: ·)
  | _ => none

theorem intsOf_map_int : ∀ bs : List Nat, intsOf (bs.map .int) = some bs
  | [] => rfl
  | b :: bs => by simp [intsOf, intsOf_map_int bs]

/-- A right-hand side with its values. -/
inductive VRhs where
  | expr (e : VExpr)            -- an integer expression
  | var (y : Var)               -- an owner moves, anything else is copied
  | pair (y z : Var)            -- a struct literal
  | fst (y : Var)               -- a field read
  | snd (y : Var)
  | field (p : List Bool) (y : Var)
  | inl (y : Var) (b : Ty)      -- an enum's first variant (`none`: `inl` of a 0)
  | inr (a : Ty) (y : Var)      -- its second (`some y`)
  | takel (y : Var)             -- a match by value on the first variant: the other panics
  | taker (y : Var)
  | getl (y : Var)              -- a match that lends the first variant's payload: the other panics
  | getr (y : Var)
  | new (t : Ty)                -- `vec_new [t]`
  | at (y : Var) (i : VExpr)    -- `vec_at y i`: bounds-checked
  | pop (y : Var)               -- `vec_pop y`: the last element moves out; an empty `Vec` panics
  | text (ps : List TPart)      -- AGORA-1117: a fresh string of the pieces' bytes, in order
  | view (y : Var)              -- AGORA-1022: `string_data` / a text lent to a call: a view of
                                -- the whole buffer an owned `Vec` or text holds
  | slit (bs : List Nat)        -- AGORA-1252: a literal's text, bound as its static text
                                -- (A2's `Rhs.slit`): a view of a fresh static block
deriving DecidableEq, Repr

def VRhs.erase : VRhs → Rhs
  | .expr e => .expr e.erase
  | .var y => .var y
  | .pair y z => .pair y z
  | .fst y => .fst y
  | .snd y => .snd y
  | .field p y => .field p y
  | .inl y b => .inl y b
  | .inr a y => .inr a y
  | .takel y => .takel y
  | .taker y => .taker y
  | .getl y => .getl y
  | .getr y => .getr y
  | .new t => .new t
  | .at y i => .at y i.erase
  | .pop y => .pop y
  | .text _ => .new .int
  | .view y => .view y
  | .slit bs => .slit bs

/-- Does the right-hand side hold a checked operator? -/
def VRhs.checks : VRhs → Bool
  | .expr e => e.checks
  | .at _ i => i.checks
  | _ => false

/-- What a right-hand side gives: a value, whether its binding owns it, and
    the store after (a move empties its source); or a panic. -/
inductive RVal where
  | ok (v : Val) (o : Bool) (m : Mem)
  | panic (p : Panic)

/-- Handing a binding's value on (A2's `TakeVal`): an owner gives it up,
    anything else is copied. -/
def takeVal (m : Mem) (y : Var) : Option (Val × Mem) :=
  match m.st y with
  | some ⟨true, some v⟩ => if Val.flat v then some (v, m.set y ⟨true, none⟩) else none
  | some ⟨false, some v⟩ => if Val.flat v then some (v, m) else none
  | _ => none

/-- A binding's flat value, whoever owns it. -/
def flatAt (m : Mem) (y : Var) : Option (Bool × Val) :=
  match m.st y with
  | some ⟨o, some v⟩ => if Val.flat v then some (o, v) else none
  | _ => none

/-- The `Vec` a binding owns, with both its addresses live (A2's `VecOf`,
    its owner's case). -/
def ownVec (m : Mem) (y : Var) : Option (Ty × Nat × Nat × List Val) :=
  match m.st y with
  | some ⟨true, some (.node t c d es)⟩ => if m.alloc c && m.alloc d then some (t, c, d, es) else none
  | _ => none

theorem ownVec_sound {m : Mem} {y : Var} {t : Ty} {c d : Nat} {es : List Val}
    (h : ownVec m y = some (t, c, d, es)) :
    m.st y = some ⟨true, some (.node t c d es)⟩ ∧ m.alloc c = true ∧ m.alloc d = true := by
  unfold ownVec at h
  split at h
  · split at h
    · rename_i hy ha; simp only [Bool.and_eq_true] at ha; cases h; exact ⟨hy, ha⟩
    · cases h
  · cases h

/-- AGORA-1022: the elements of the buffer `d`, held at the top of an owned
    binding's slot below `n` (A2's `DataAt`, searched from the top binding
    down). A view's bytes are read through it. -/
def dataOf (m : Mem) (d : Nat) : Nat → Option (List Val)
  | 0 => none
  | i + 1 => match m.st i with
    | some ⟨true, some (.node _ _ d' es)⟩ => if d' = d then some es else dataOf m d i
    | _ => dataOf m d i

/-- AGORA-1252: the elements of the buffer `d` of a literal's static text, in
    a block below `k` (A2's `DataAt`, its block case). -/
def staticData (m : Mem) (d : Nat) : Nat → Option (List Val)
  | 0 => none
  | k + 1 => match m.blk k with
    | some ⟨_, .static, some (.node _ _ d' es)⟩ => if d' = d then some es else staticData m d k
    | _ => staticData m d k

/-- The elements of the buffer `d` a view reads: an owned binding's, or a
    literal's static text's. -/
def viewData (m : Mem) (d : Nat) : Option (List Val) :=
  match dataOf m d m.nv with
  | some es => some es
  | none => staticData m d m.nid

/-- The bytes of a text piece in a store. -/
def TPart.bytes (m : Mem) : TPart → Option (List Nat)
  | .lit bs => some bs
  | .str y => match m.st y with
    | some ⟨_, some (.node _ _ _ es)⟩ => intsOf es
    | some ⟨false, some (.view d o l)⟩ => match viewData m d with
      | some es => intsOf ((es.drop o).take l)
      | none => none
    | _ => none
  | .num y => match m.st y with
    | some ⟨_, some (.int n)⟩ => some (decBytes n)
    | _ => none

/-- The bytes of a text's pieces, in order. -/
def textBytes (m : Mem) : List TPart → Option (List Nat)
  | [] => some []
  | p :: ps => match p.bytes m, textBytes m ps with
    | some a, some b => some (a ++ b)
    | _, _ => none

/-- The store a literal's static text leaves (A2's `EvalR.slit`): its bytes
    a node at two fresh addresses, in a fresh static block. -/
def slitStore (m : Mem) (bs : List Nat) : Mem :=
  { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 3,
           blk := upd m.blk (m.nid + 2)
             (some ⟨.vec .int, .static, some (.node .int m.nid (m.nid + 1) (bs.map .int))⟩) }

/-- **The right-hand side's evaluator.** -/
def VRhs.eval (m : Mem) : VRhs → Option RVal
  | .expr e => match e.eval m with
    | some (.ok n) => some (.ok (.int n) false m)
    | some (.error p) => some (.panic p)
    | none => none
  | .var y => match m.st y with
    | some ⟨true, some v⟩ => if Val.simple v then some (.ok v true (m.set y ⟨true, none⟩)) else none
    | some ⟨false, some v⟩ => if Val.flat v || Val.isView v then some (.ok v false m) else none
    | _ => none
  | .pair y z => match takeVal m y with
    | some (v, m1) => match takeVal m1 z with
      | some (w, m2) => some (.ok (.pair v w) true m2)
      | none => none
    | none => none
  | .fst y => match flatAt m y with
    | some (_, .pair v _) => some (.ok v false m)
    | _ => none
  | .snd y => match flatAt m y with
    | some (_, .pair _ w) => some (.ok w false m)
    | _ => none
  -- (AGORA-2256: a field at a path)
  | .field p y => match p, flatAt m y with
    | _ :: _, some (_, v) => match fieldAt p v with
      | some w => some (.ok w false m)
      | none => none
    | _, _ => none
  | .inl y _ => match takeVal m y with
    | some (v, m1) => some (.ok (.inl v) true m1)
    | none => none
  | .inr _ y => match takeVal m y with
    | some (v, m1) => some (.ok (.inr v) true m1)
    | none => none
  | .takel y => match flatAt m y with
    | some (true, .inl v) => some (.ok v (Val.owns v) (m.set y ⟨true, none⟩))
    | some (true, .inr _) => some (.panic .variant)
    | _ => none
  | .taker y => match flatAt m y with
    | some (true, .inr v) => some (.ok v (Val.owns v) (m.set y ⟨true, none⟩))
    | some (true, .inl _) => some (.panic .variant)
    | _ => none
  | .getl y => match flatAt m y with
    | some (_, .inl v) => some (.ok v false m)
    | some (_, .inr _) => some (.panic .variant)
    | _ => none
  | .getr y => match flatAt m y with
    | some (_, .inr v) => some (.ok v false m)
    | some (_, .inl _) => some (.panic .variant)
    | _ => none
  | .new t => some (.ok (.node t m.nid (m.nid + 1) []) true
      { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 })
  | .at y i => match i.eval m with
    | some (.error p) => some (.panic p)
    | some (.ok n) => match ownVec m y with
      | some (_, _, _, es) =>
        match es[n]? with
        | some e => if Val.flat e then some (.ok e false m) else none
        | none => some (.panic .bounds)
      | none => none
    | none => none
  | .pop y => match ownVec m y with
    | some (t, c, d, es) =>
      match es.getLast? with
      | some e => if Val.flat e then some (.ok e (Val.owns e) (m.set y ⟨true, some (.node t c d es.dropLast)⟩))
                  else none
      | none => some (.panic .empty)
    | none => none
  | .text ps => match textBytes m ps with
    | some bs => some (.ok (.node .int m.nid (m.nid + 1) (bs.map .int)) true
        { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 })
    | none => none
  | .view y => match ownVec m y with
    | some (_, _, d, es) => some (.ok (.view d 0 es.length) false m)
    | none => none
  | .slit bs => match m.blk (m.nid + 2) with
    | none => some (.ok (.view (m.nid + 1) 0 bs.length) false (slitStore m bs))
    | some _ => none

theorem takeVal_sound {m : Mem} {y : Var} {v : Val} {m1 : Mem} (h : takeVal m y = some (v, m1)) :
    TakeVal m y v m1 ∧ Val.flat v = true ∧ m1.blk = m.blk := by
  unfold takeVal at h
  split at h
  · rename_i v' hy; split at h
    · rename_i hf; cases h; exact ⟨.own hy, hf, rfl⟩
    · cases h
  · rename_i v' hy; split at h
    · rename_i hf; cases h; exact ⟨.bor hy (fun _ => Val.flat_noCell hf), hf, rfl⟩
    · cases h
  · cases h

theorem flatAt_sound {m : Mem} {y : Var} {o : Bool} {v : Val} (h : flatAt m y = some (o, v)) :
    m.st y = some ⟨o, some v⟩ ∧ Val.flat v = true := by
  unfold flatAt at h
  split at h
  · split at h
    · rename_i hy hf; cases h; exact ⟨hy, hf⟩
    · cases h
  · cases h

/-- **Soundness**: a value the evaluator gives is the one A2's `EvalR` gives
    for the erased right-hand side, of this cut's values, with the store's
    blocks as they were. -/
theorem VRhs.eval_sound_blk {m : Mem} {r : VRhs} {v : Val} {o : Bool} {m' : Mem} (hn : ∀ bs, r ≠ .slit bs)
    (h : r.eval m = some (.ok v o m')) : EvalR m r.erase (.ok v o m') ∧ Val.simple v = true ∧ m'.blk = m.blk := by
  cases r with
  | slit bs => exact absurd rfl (hn bs)
  | expr e =>
    simp only [VRhs.eval] at h; split at h
    · rename_i n he; cases h; exact ⟨.expr (VExpr.eval_sound he), rfl, rfl⟩
    · cases h
    · cases h
  | var y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v' hy; split at h
      · rename_i hf; cases h; exact ⟨.moveOwn hy, hf, rfl⟩
      · cases h
    · rename_i v' hy; split at h
      · rename_i hf; cases h; exact ⟨.copy hy, Val.simple_of_flat_or_view hf, rfl⟩
      · cases h
    · cases h
  | pair y z =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v1 m1 h1; split at h
      · rename_i w m2 h2; cases h
        obtain ⟨t1, f1, b1⟩ := takeVal_sound h1
        obtain ⟨t2, f2, b2⟩ := takeVal_sound h2
        exact ⟨.pair t1 t2, by simp [Val.simple, Val.flat, f1, f2], b2.trans b1⟩
      · cases h
    · cases h
  | fst y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i o' v1 w hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat, Bool.and_eq_true] at hf
      have := EvalR.fst (m := m) hy'
      rw [Val.flat_lend hf.1] at this
      exact ⟨this, Val.simple_of_flat hf.1, rfl⟩
    · cases h
  | snd y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i o' v1 w hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat, Bool.and_eq_true] at hf
      have := EvalR.snd (m := m) hy'
      rw [Val.flat_lend hf.2] at this
      exact ⟨this, Val.simple_of_flat hf.2, rfl⟩
    · cases h
  | field p y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i b p' o' v1 hy; split at h
      · rename_i hw; cases h
        obtain ⟨hy', hf⟩ := flatAt_sound hy
        have hfw : Val.flat v = true := fieldAt_ind (P := fun u => Val.flat u = true)
          (fun _ _ h => by simp only [Val.flat, Bool.and_eq_true] at h; exact h.1)
          (fun _ _ h => by simp only [Val.flat, Bool.and_eq_true] at h; exact h.2) hw hf
        have := EvalR.field (m := m) hy' (by simp) hw
        rw [Val.flat_lend hfw] at this
        exact ⟨this, Val.simple_of_flat hfw, rfl⟩
      · cases h
    · cases h
  | inl y b =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v1 m1 h1; cases h
      obtain ⟨t1, f1, b1⟩ := takeVal_sound h1
      exact ⟨.inl t1, by simp [Val.simple, Val.flat, f1], b1⟩
    · cases h
  | inr a y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v1 m1 h1; cases h
      obtain ⟨t1, f1, b1⟩ := takeVal_sound h1
      exact ⟨.inr t1, by simp [Val.simple, Val.flat, f1], b1⟩
    · cases h
  | takel y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v1 hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat] at hf
      exact ⟨.takel hy', Val.simple_of_flat hf, rfl⟩
    · cases h
    · cases h
  | taker y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i v1 hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat] at hf
      exact ⟨.taker hy', Val.simple_of_flat hf, rfl⟩
    · cases h
    · cases h
  | getl y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i o' v1 hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat] at hf
      have := EvalR.getl (m := m) hy'
      rw [Val.flat_lend hf] at this
      exact ⟨this, Val.simple_of_flat hf, rfl⟩
    · cases h
    · cases h
  | getr y =>
    simp only [VRhs.eval] at h; split at h
    · rename_i o' v1 hy; cases h
      obtain ⟨hy', hf⟩ := flatAt_sound hy
      simp only [Val.flat] at hf
      have := EvalR.getr (m := m) hy'
      rw [Val.flat_lend hf] at this
      exact ⟨this, Val.simple_of_flat hf, rfl⟩
    · cases h
    · cases h
  | new t =>
    simp only [VRhs.eval, Option.some.injEq, RVal.ok.injEq] at h
    obtain ⟨rfl, rfl, rfl⟩ := h
    exact ⟨.new (Or.inl rfl), by simp [Val.simple], rfl⟩
  | text ps =>
    simp only [VRhs.eval] at h
    split at h
    · simp only [Option.some.injEq, RVal.ok.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      refine ⟨.new (Or.inr ⟨rfl, fun e he => ?_⟩), by simp [Val.simple, Val.flat], rfl⟩
      obtain ⟨k, _, rfl⟩ := List.mem_map.mp he
      exact ⟨k, rfl⟩
    · cases h
  | view y =>
    simp only [VRhs.eval] at h
    split at h
    · rename_i t c d es hv
      obtain ⟨hy, hc, hd⟩ := ownVec_sound hv
      simp only [Option.some.injEq, RVal.ok.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      exact ⟨.view ⟨hc, hd, Or.inl hy⟩, rfl, rfl⟩
    · cases h
  | «at» y i =>
    simp only [VRhs.eval] at h
    split at h
    · cases h
    · rename_i n hi
      split at h
      · rename_i t c d es hv
        obtain ⟨hy, hc, hd⟩ := ownVec_sound hv
        split at h
        · rename_i e he
          split at h
          · rename_i hf
            cases h
            obtain ⟨hlt, heq⟩ := List.getElem?_eq_some_iff.mp he
            have := EvalR.at (m := m) hlt ⟨hc, hd, Or.inl hy⟩ (VExpr.eval_sound hi)
            rw [heq, Val.flat_lend hf] at this
            exact ⟨this, Val.simple_of_flat hf, rfl⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | pop y =>
    simp only [VRhs.eval] at h
    split at h
    · rename_i t c d es hv
      obtain ⟨hy, hc, hd⟩ := ownVec_sound hv
      split at h
      · rename_i e he
        split at h
        · rename_i hf
          have hes : es = es.dropLast ++ [e] := by
            rw [List.getLast?_eq_some_iff] at he
            obtain ⟨ys, rfl⟩ := he
            simp
          rw [hes] at hy
          cases h
          exact ⟨.pop hy hc hd, Val.simple_of_flat hf, rfl⟩
        · cases h
      · cases h
    · cases h

/-- **Soundness**: a value the evaluator gives is the one A2's `EvalR` gives
    for the erased right-hand side, of this cut's values. -/
theorem VRhs.eval_sound {m : Mem} {r : VRhs} {v : Val} {o : Bool} {m' : Mem}
    (h : r.eval m = some (.ok v o m')) : EvalR m r.erase (.ok v o m') ∧ Val.simple v = true := by
  cases r with
  | slit bs =>
    simp only [VRhs.eval] at h
    split at h
    · rename_i hb
      simp only [Option.some.injEq, RVal.ok.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      exact ⟨.slit hb, rfl⟩
    · cases h
  | _ =>
    obtain ⟨h1, h2, -⟩ := VRhs.eval_sound_blk (fun _ hc => by cases hc) h
    exact ⟨h1, h2⟩

/-- A right-hand side that panics holds a checked operator (its panic point
    is the guard's, `F.guard`), or A2's `EvalR` panics there itself (a match
    on the other variant). -/
theorem VRhs.eval_panic {m : Mem} {r : VRhs} {p : Panic} (h : r.eval m = some (.panic p)) :
    r.checks = true ∨ EvalR m r.erase .panic := by
  cases r with
  | slit bs => simp only [VRhs.eval] at h; split at h <;> cases h
  | expr e =>
    left
    simp only [VRhs.eval] at h; split at h
    · cases h
    · rename_i p' he
      cases hc : e.checks
      · exact absurd he (VExpr.eval_no_panic hc)
      · simpa [VRhs.checks] using hc
    · cases h
  | takel y =>
    right
    simp only [VRhs.eval] at h; split at h
    · cases h
    · rename_i v1 hy; exact .takelP (flatAt_sound hy).1
    · cases h
  | taker y =>
    right
    simp only [VRhs.eval] at h; split at h
    · cases h
    · rename_i v1 hy; exact .takerP (flatAt_sound hy).1
    · cases h
  | getl y =>
    right
    simp only [VRhs.eval] at h; split at h
    · cases h
    · rename_i o' v1 hy; exact .getlP (flatAt_sound hy).1
    · cases h
  | getr y =>
    right
    simp only [VRhs.eval] at h; split at h
    · cases h
    · rename_i o' v1 hy; exact .getrP (flatAt_sound hy).1
    · cases h
  | var y => simp only [VRhs.eval] at h; split at h <;> (try split at h) <;> cases h
  | pair y z => simp only [VRhs.eval] at h; split at h <;> (try split at h) <;> cases h
  | fst y => simp only [VRhs.eval] at h; split at h <;> cases h
  | snd y => simp only [VRhs.eval] at h; split at h <;> cases h
  | field p y => simp only [VRhs.eval] at h; split at h <;> (try split at h) <;> cases h
  | inl y b => simp only [VRhs.eval] at h; split at h <;> cases h
  | inr a y => simp only [VRhs.eval] at h; split at h <;> cases h
  | new t => simp [VRhs.eval] at h
  | text ps => simp only [VRhs.eval] at h; split at h <;> cases h
  | view y => simp only [VRhs.eval] at h; split at h <;> cases h
  | «at» y i =>
    simp only [VRhs.eval] at h
    split at h
    · rename_i p' hi
      left
      cases hc : i.checks
      · exact absurd hi (VExpr.eval_no_panic hc)
      · simpa [VRhs.checks] using hc
    · rename_i n hi
      split at h
      · rename_i t c d es hv
        split at h
        · split at h <;> cases h
        · rename_i hn
          right
          obtain ⟨hy, hc, hd⟩ := ownVec_sound hv
          exact .atOOB ⟨hc, hd, Or.inl hy⟩ (VExpr.eval_sound hi) (List.getElem?_eq_none_iff.mp hn)
      · cases h
    · cases h
  | pop y =>
    simp only [VRhs.eval] at h
    split at h
    · rename_i t c d es hv
      split at h
      · split at h <;> cases h
      · rename_i hn
        right
        obtain ⟨hy, -, -⟩ := ownVec_sound hv
        rw [List.getLast?_eq_none_iff] at hn
        subst hn
        exact .popEmpty hy
    · cases h

def VRhs.rename (ρ : Var → Var) : VRhs → VRhs
  | .expr e => .expr (e.rename ρ)
  | .var y => .var (ρ y)
  | .pair y z => .pair (ρ y) (ρ z)
  | .fst y => .fst (ρ y)
  | .snd y => .snd (ρ y)
  | .field p y => .field p (ρ y)
  | .inl y b => .inl (ρ y) b
  | .inr a y => .inr a (ρ y)
  | .takel y => .takel (ρ y)
  | .taker y => .taker (ρ y)
  | .getl y => .getl (ρ y)
  | .getr y => .getr (ρ y)
  | .new t => .new t
  | .at y i => .at (ρ y) (i.rename ρ)
  | .pop y => .pop (ρ y)
  | .text ps => .text (ps.map (TPart.rename ρ))
  | .view y => .view (ρ y)
  | .slit bs => .slit bs

theorem VRhs.erase_rename (ρ : Var → Var) (r : VRhs) : (r.rename ρ).erase = r.erase.rename ρ := by
  cases r <;> simp [VRhs.rename, VRhs.erase, Rhs.rename, VExpr.erase_rename]

theorem VRhs.checks_rename (ρ : Var → Var) (r : VRhs) : (r.rename ρ).checks = r.checks := by
  cases r <;> simp [VRhs.rename, VRhs.checks, VExpr.checks_rename]

end F
