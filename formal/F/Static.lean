module

public import A2.Semantics
public import A2.Sweep

@[expose] public section

/-!
# F — stores whose only blocks are literals' static texts (AGORA-1252)

A literal's raw text is bound as its static text (`A2.Rhs.slit`,
AGORA-1243): a node of its bytes in a fresh block of kind `static`, and a
view of it. A2's sweep keeps such a block while a slot views it and frees
it, with its two addresses, the step after the last view goes
(`A2.Mem.sweepD` after every step, `A2.Mem.sweep` after a panic).

Both sweeps are classical: they ask whether anything reaches a block. The
evaluator must run, so it sweeps with `F.sweepS`, which asks the same
question of the bindings below `nv` and the blocks below `nid`, and
`F.sweepS_eq_sweepD` / `F.sweepS_eq_sweep` show it is A2's sweep on every
store of this cut (`F.SInv`): each block a literal's, none at or above
`nid`, no binding at or above `nv`.
-/

namespace F

open A2

/-! ### A computable `Sub` -/

mutual
/-- Does some part of `v` (itself included) satisfy `p`? -/
def Val.anyS (p : Val → Bool) : Val → Bool
  | .node t c d es => p (.node t c d es) || anySL p es
  | .pair a b => p (.pair a b) || Val.anyS p a || Val.anyS p b
  | .inl a => p (.inl a) || Val.anyS p a
  | .inr a => p (.inr a) || Val.anyS p a
  | .pkg fs te ms e cs => p (.pkg fs te ms e cs) || Val.anyS p e
  | .int n => p (.int n)
  | .href c => p (.href c)
  | .view d o l => p (.view d o l)
  | .arc k q => p (.arc k q)
  | .lk k => p (.lk k)
  | .cell k => p (.cell k)
/-- Does some part of an element of `es` satisfy `p`? -/
def anySL (p : Val → Bool) : List Val → Bool
  | [] => false
  | e :: es => Val.anyS p e || anySL p es
end

mutual
theorem Val.anyS_sound {p : Val → Bool} : ∀ {v : Val}, Val.anyS p v = true → ∃ w, Sub w v ∧ p w = true
  | .node t c d es, h => by
    simp only [Val.anyS, Bool.or_eq_true] at h
    rcases h with h | h
    · exact ⟨_, .refl _, h⟩
    · obtain ⟨w, e, he, hw, hp⟩ := anySL_sound h
      exact ⟨w, .child he hw, hp⟩
  | .pair a b, h => by
    simp only [Val.anyS, Bool.or_eq_true] at h
    rcases h with (h | h) | h
    · exact ⟨_, .refl _, h⟩
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, .fst hw, hp⟩
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, .snd hw, hp⟩
  | .inl a, h => by
    simp only [Val.anyS, Bool.or_eq_true] at h
    rcases h with h | h
    · exact ⟨_, .refl _, h⟩
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, .inl hw, hp⟩
  | .inr a, h => by
    simp only [Val.anyS, Bool.or_eq_true] at h
    rcases h with h | h
    · exact ⟨_, .refl _, h⟩
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, .inr hw, hp⟩
  | .pkg fs te ms e cs, h => by
    simp only [Val.anyS, Bool.or_eq_true] at h
    rcases h with h | h
    · exact ⟨_, .refl _, h⟩
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, .pkg hw, hp⟩
  | .int _, h => ⟨_, .refl _, h⟩
  | .href _, h => ⟨_, .refl _, h⟩
  | .view .., h => ⟨_, .refl _, h⟩
  | .arc .., h => ⟨_, .refl _, h⟩
  | .lk _, h => ⟨_, .refl _, h⟩
  | .cell _, h => ⟨_, .refl _, h⟩
theorem anySL_sound {p : Val → Bool} : ∀ {es : List Val}, anySL p es = true →
    ∃ w e, e ∈ es ∧ Sub w e ∧ p w = true
  | [], h => by simp [anySL] at h
  | e :: es, h => by
    simp only [anySL, Bool.or_eq_true] at h
    rcases h with h | h
    · obtain ⟨w, hw, hp⟩ := Val.anyS_sound h; exact ⟨w, e, List.mem_cons_self .., hw, hp⟩
    · obtain ⟨w, e', he, hw, hp⟩ := anySL_sound h
      exact ⟨w, e', List.mem_cons_of_mem _ he, hw, hp⟩
end

theorem anySL_of_mem {p : Val → Bool} : ∀ {es : List Val} {e : Val}, e ∈ es → Val.anyS p e = true →
    anySL p es = true
  | [], _, he, _ => by simp at he
  | e' :: es, e, he, h => by
    simp only [anySL, Bool.or_eq_true]
    rcases List.mem_cons.mp he with rfl | he
    · exact .inl h
    · exact .inr (anySL_of_mem he h)

theorem Val.anyS_self {p : Val → Bool} {v : Val} (h : p v = true) : Val.anyS p v = true := by
  cases v <;> simp [Val.anyS, h]

theorem Val.anyS_complete {p : Val → Bool} {w v : Val} (hs : Sub w v) (hp : p w = true) :
    Val.anyS p v = true := by
  induction hs with
  | refl => exact Val.anyS_self hp
  | child he _ ih => simp only [Val.anyS, Bool.or_eq_true]; exact .inr (anySL_of_mem he ih)
  | fst _ ih => simp [Val.anyS, ih]
  | snd _ ih => simp [Val.anyS, ih]
  | inl _ ih => simp [Val.anyS, ih]
  | inr _ ih => simp [Val.anyS, ih]
  | pkg _ ih => simp [Val.anyS, ih]

theorem Val.anyS_iff {p : Val → Bool} {v : Val} : Val.anyS p v = true ↔ ∃ w, Sub w v ∧ p w = true :=
  ⟨Val.anyS_sound, fun ⟨_, hs, hp⟩ => Val.anyS_complete hs hp⟩

/-! ### Which block a value refers to, computed -/

/-- The part `w` of a value is a share of block `k`, or a view into the
    addresses `ids` (a static block's text). -/
def partRefers (k : Nat) (ids : List Nat) : Val → Bool
  | .arc k' _ => k' == k
  | .lk k' => k' == k
  | .cell k' => k' == k
  | .view d _ _ => ids.contains d
  | _ => false

/-- The addresses a static block's views read; nothing for any other block. -/
def staticIds (B : Nat → Option Blk) (k : Nat) : List Nat :=
  match B k with
  | some bl => if bl.kind = .static then bl.rd.ids else []
  | none => []

/-- `A2.Refers`, computed. -/
def refersB (B : Nat → Option Blk) (v : Val) (k : Nat) : Bool :=
  Val.anyS (partRefers k (staticIds B k)) v

theorem shareIn_iff {k : Nat} {v : Val} :
    ShareIn k v ↔ ∃ w, Sub w v ∧ (∃ p, w = Val.share k p ∨ w = .cell k) := by
  constructor
  · rintro (⟨p, hp⟩ | hc)
    · exact ⟨_, hp, p, .inl rfl⟩
    · exact ⟨_, hc, none, .inr rfl⟩
  · rintro ⟨w, hw, p, rfl | rfl⟩
    · exact .inl ⟨p, hw⟩
    · exact .inr hw

theorem refersB_iff {B : Nat → Option Blk} {v : Val} {k : Nat} : refersB B v k = true ↔ Refers B v k := by
  unfold refersB Refers
  rw [Val.anyS_iff]
  constructor
  · rintro ⟨w, hw, hp⟩
    cases w with
    | arc k' q => simp [partRefers] at hp; subst hp; exact .inl (.inl ⟨some q, hw⟩)
    | lk k' => simp [partRefers] at hp; subst hp; exact .inl (.inl ⟨none, hw⟩)
    | cell k' => simp [partRefers] at hp; subst hp; exact .inl (.inr hw)
    | view d o l =>
      simp only [partRefers, List.contains_iff_mem] at hp
      unfold staticIds at hp
      split at hp
      · rename_i bl hb
        split at hp
        · rename_i hs; exact .inr ⟨bl, hb, hs, d, o, l, hw, hp⟩
        · simp at hp
      · simp at hp
    | _ => simp [partRefers] at hp
  · rintro ((⟨p, hp⟩ | hc) | ⟨bl, hb, hs, d, o, l, hw, hd⟩)
    · cases p with
      | some q => exact ⟨_, hp, by simp [Val.share, partRefers]⟩
      | none => exact ⟨_, hp, by simp [Val.share, partRefers]⟩
    · exact ⟨_, hc, by simp [partRefers]⟩
    · refine ⟨_, hw, ?_⟩
      simp only [partRefers, List.contains_iff_mem, staticIds, hb, hs, ite_true]
      exact hd

/-! ### The stores of this cut -/

/-- A literal's static text block: a node of its bytes. -/
def StaticBlk (bl : Blk) : Prop :=
  bl.kind = .static ∧ ∃ (c d : Nat) (bs : List Nat), bl.pay = some (.node .int c d (bs.map Val.int))

/-- **The stores this cut runs on**: each block a literal's text, none at or
    above the next fresh address, and no binding at or above the next fresh
    variable. -/
structure SInv (m : Mem) : Prop where
  blk : ∀ k bl, m.blk k = some bl → StaticBlk bl
  nid : ∀ k, m.nid ≤ k → m.blk k = none
  nv  : ∀ x, m.nv ≤ x → m.st x = none

/-- The parts of a literal's text: the node, and its bytes. -/
theorem sub_textNode {w : Val} {c d : Nat} {bs : List Nat} (h : Sub w (.node .int c d (bs.map Val.int))) :
    w = .node .int c d (bs.map Val.int) ∨ ∃ n, w = .int n := by
  cases h with
  | refl => exact .inl rfl
  | child he hs =>
    obtain ⟨n, _, rfl⟩ := List.mem_map.mp he
    cases hs
    exact .inr ⟨n, rfl⟩

/-- A literal's text refers to no block. -/
theorem not_refers_text {B : Nat → Option Blk} {c d : Nat} {bs : List Nat} {k : Nat} :
    ¬ Refers B (.node .int c d (bs.map Val.int)) k := by
  rintro ((⟨p, hp⟩ | hp) | ⟨bl, _, _, d', o, l, hd, _⟩)
  · rcases sub_textNode hp with h | ⟨n, h⟩ <;> cases p <;> cases h
  · rcases sub_textNode hp with h | ⟨n, h⟩ <;> cases h
  · rcases sub_textNode hd with h | ⟨n, h⟩ <;> cases h

/-- Over the blocks of this cut, a block is reached only from a root:
    no payload refers to anything. -/
theorem reached_root {R : Val → Prop} {B : Nat → Option Blk} (hB : ∀ k bl, B k = some bl → StaticBlk bl)
    {k : Nat} (h : Reached R B k) : ∃ v, R v ∧ Refers B v k := by
  cases h with
  | root hv hr => exact ⟨_, hv, hr⟩
  | pay _ hk hr =>
    obtain ⟨_, c, d, bs, hp⟩ := hB _ _ hk
    simp only [Blk.keeps, hp, Option.getD_some] at hr
    exact absurd hr not_refers_text

theorem reached_iff {R : Val → Prop} {B : Nat → Option Blk} (hB : ∀ k bl, B k = some bl → StaticBlk bl)
    {k : Nat} : Reached R B k ↔ ∃ v, R v ∧ Refers B v k :=
  ⟨reached_root hB, fun ⟨_, hv, hr⟩ => .root hv hr⟩

/-- What binding `x`'s slot roots that refers to block `k`, computed. -/
def slotRefers (B : Nat → Option Blk) (k : Nat) : Option Slot → Bool
  | some ⟨true, some v⟩ => refersB B v k
  | some ⟨false, some w⟩ =>
    Val.anyS (fun u => match u with
      | .view d o l => refersB B (.view d o l) k
      | _ => false) w
  | _ => false

/-- Is block `k` reached, computed over the bindings below `nv`. -/
def reachedS (m : Mem) (k : Nat) : Bool :=
  (List.range m.nv).any (fun x => slotRefers m.blk k (m.st x))

theorem slotRefers_iff {B : Nat → Option Blk} {k : Nat} {sl : Slot} :
    slotRefers B k (some sl) = true ↔ ∃ v, sl.Root v ∧ Refers B v k := by
  rcases sl with ⟨o, v⟩
  cases o <;> cases v with
  | none => simp [slotRefers, Slot.Root]
  | some v =>
    first
    | (simp only [slotRefers, refersB_iff]
       constructor
       · intro h; exact ⟨v, .inl rfl, h⟩
       · rintro ⟨w, hr | ⟨_, _, _, _, h, _⟩, hw⟩
         · cases hr; exact hw
         · cases h)
    | (simp only [slotRefers, Val.anyS_iff]
       constructor
       · rintro ⟨u, hu, hp⟩
         cases u with
         | view d o l => exact ⟨_, .inr ⟨v, d, o, l, rfl, rfl, hu⟩, refersB_iff.mp hp⟩
         | _ => simp at hp
       · rintro ⟨w, hr | ⟨w', d, o, l, h, rfl, hs⟩, hw⟩
         · cases hr
         · cases h; exact ⟨_, hs, refersB_iff.mpr hw⟩)

theorem reachedS_iff {m : Mem} (h : SInv m) {k : Nat} :
    reachedS m k = true ↔ Reached m.vals m.blk k := by
  rw [reached_iff h.blk]
  unfold reachedS Mem.vals
  rw [List.any_eq_true]
  constructor
  · rintro ⟨x, -, hx⟩
    cases hs : m.st x with
    | none => rw [hs] at hx; simp [slotRefers] at hx
    | some sl =>
      rw [hs] at hx
      obtain ⟨v, hr, hv⟩ := slotRefers_iff.mp hx
      exact ⟨v, ⟨x, sl, hs, hr⟩, hv⟩
  · rintro ⟨v, ⟨x, sl, hs, hr⟩, hv⟩
    have hx : x < m.nv := Nat.lt_of_not_le fun hc => by rw [h.nv x hc] at hs; cases hs
    exact ⟨x, List.mem_range.mpr hx, by rw [hs]; exact slotRefers_iff.mpr ⟨v, hr, hv⟩⟩

/-! ### The sweep, computed -/

/-- Does the sweep free address `i`: a block below `nid` that nothing reaches
    owns it. -/
def unreachedS (m : Mem) (i : Nat) : Bool :=
  (List.range m.nid).any (fun k => match m.blk k with
    | some bl => !reachedS m k && bl.tree.ids.contains i
    | none => false)

/-- **The sweep of this cut**: the blocks nothing reaches go, and the
    addresses their texts own are freed. -/
def sweepF (m : Mem) : Mem :=
  { m with alloc := fun i => m.alloc i && !unreachedS m i,
           blk := fun k => if reachedS m k then m.blk k else none }

theorem unreachedS_iff {m : Mem} (h : SInv m) {i : Nat} :
    unreachedS m i = true ↔ Unreached m.vals m.blk i := by
  unfold unreachedS Unreached
  rw [List.any_eq_true]
  constructor
  · rintro ⟨k, -, hk⟩
    split at hk
    · rename_i bl hb
      simp only [Bool.and_eq_true, Bool.not_eq_true', List.contains_iff_mem] at hk
      refine ⟨k, bl, hb, fun hr => ?_, hk.2⟩
      have := (reachedS_iff h).mpr hr
      rw [hk.1] at this; cases this
    · cases hk
  · rintro ⟨k, bl, hb, hr, hi⟩
    have hk : k < m.nid := Nat.lt_of_not_le fun hc => by rw [h.nid k hc] at hb; cases hb
    refine ⟨k, List.mem_range.mpr hk, ?_⟩
    simp only [hb, Bool.and_eq_true, Bool.not_eq_true', List.contains_iff_mem]
    refine ⟨?_, hi⟩
    cases hs : reachedS m k
    · rfl
    · exact absurd ((reachedS_iff h).mp hs) hr

open Classical in
/-- `A2.Mem.sweep` on a store of this cut is `sweepS`. -/
theorem sweepF_eq_sweep {m : Mem} (h : SInv m) : m.sweep = sweepF m := by
  have ha : sweepAlloc m.vals m.blk m.alloc = fun i => m.alloc i && !unreachedS m i := by
    funext i
    simp only [sweepAlloc]
    congr 2
    exact Bool.eq_iff_iff.mpr (by rw [decide_eq_true_iff]; exact (unreachedS_iff h).symm)
  have hb : sweepBlk m.vals m.blk = fun k => if reachedS m k then m.blk k else none := by
    funext k
    simp only [sweepBlk]
    by_cases hr : Reached m.vals m.blk k
    · rw [if_pos hr, if_pos ((reachedS_iff h).mpr hr)]
    · rw [if_neg hr, if_neg (fun h' => hr ((reachedS_iff h).mp h'))]
  simp only [Mem.sweep, sweepF, ha, hb]

/-- No block of this cut is an orphan to be, or marked. -/
theorem not_pinned {R : Val → Prop} {B : Nat → Option Blk} (hB : ∀ k bl, B k = some bl → StaticBlk bl)
    {k : Nat} : ¬ Pinned R B k := by
  rintro (⟨⟨⟨n, f, u, p, kd, hkd, hk⟩, _⟩, _⟩ | ⟨n, f, u, p, hk⟩)
  · have := (hB _ _ hk).1; simp only at this; rcases hkd with rfl | rfl <;> cases this
  · have := (hB _ _ hk).1; cases this

theorem rootsD_iff {R : Val → Prop} {B : Nat → Option Blk} (hB : ∀ k bl, B k = some bl → StaticBlk bl)
    {v : Val} : RootsD R B v ↔ R v := by
  constructor
  · rintro ((hv | ⟨k, n, f, u, hk⟩) | ⟨k, n, f, u, kd, ⟨⟨⟨_, _, _, _, kd', hkd, hk'⟩, _⟩, _⟩, _⟩)
    · exact hv
    · have := (hB _ _ hk).1; cases this
    · have := (hB _ _ hk').1; simp only at this; rcases hkd with rfl | rfl <;> cases this
  · exact fun hv => .inl (.inl hv)

theorem reachedD_iff {m : Mem} (h : SInv m) {k : Nat} :
    Reached (RootsD m.vals m.blk) m.blk k ↔ Reached m.vals m.blk k := by
  rw [reached_iff h.blk, reached_iff h.blk]
  constructor
  · rintro ⟨v, hv, hr⟩; exact ⟨v, (rootsD_iff h.blk).mp hv, hr⟩
  · rintro ⟨v, hv, hr⟩; exact ⟨v, (rootsD_iff h.blk).mpr hv, hr⟩

open Classical in
/-- `A2.Mem.sweepD` on a store of this cut is `sweepS` too: nothing is an
    orphan to mark. -/
theorem sweepF_eq_sweepD {m : Mem} (h : SInv m) : m.sweepD = sweepF m := by
  have ha : sweepAllocD m.vals m.blk m.alloc = fun i => m.alloc i && !unreachedS m i := by
    funext i
    simp only [sweepAllocD]
    congr 2
    refine Bool.eq_iff_iff.mpr ?_
    rw [decide_eq_true_iff, unreachedS_iff h]
    unfold UnreachedD Unreached
    constructor
    · rintro ⟨k, bl, hb, hr, -, hi⟩; exact ⟨k, bl, hb, fun h' => hr ((reachedD_iff h).mpr h'), hi⟩
    · rintro ⟨k, bl, hb, hr, hi⟩
      exact ⟨k, bl, hb, fun h' => hr ((reachedD_iff h).mp h'), not_pinned h.blk, hi⟩
  have hb : sweepBlkD m.vals m.blk = fun k => if reachedS m k then m.blk k else none := by
    funext k
    simp only [sweepBlkD]
    by_cases hr : Reached m.vals m.blk k
    · rw [if_pos ((reachedD_iff h).mpr hr), if_pos ((reachedS_iff h).mpr hr)]
    · rw [if_neg (fun h' => hr ((reachedD_iff h).mp h')), if_neg (not_pinned h.blk),
        if_neg (fun h' => hr ((reachedS_iff h).mp h'))]
  simp only [Mem.sweepD, sweepF, ha, hb]

/-- No orphan awaits its destructor in a store of this cut. -/
theorem SInv.noOrphan {m : Mem} (h : SInv m) : ¬ Orphan m := fun ⟨k, _, _, _, _, hk⟩ => by
  have := (h.blk _ _ hk).1; cases this

/-- The full sweep keeps the cut: it only removes blocks and frees addresses. -/
theorem SInv.sweepF {m : Mem} (h : SInv m) : SInv (sweepF m) where
  blk k bl hk := by
    simp only [F.sweepF] at hk; split at hk
    · exact h.blk _ _ hk
    · cases hk
  nid k hk := by
    simp only [F.sweepF] at hk ⊢; split
    · exact h.nid k hk
    · rfl
  nv x hx := h.nv x hx

/-! ### The sweep the evaluator runs

A store with no block (a program that binds no literal's text) is swept by
a look at its blocks below `nid`: nothing else is computed, so the runs the
kernel checks (`decide`) pay nothing for the sweep there. -/

/-- Does the store hold a block below `nid`? -/
def anyBlk (m : Mem) : Bool := (List.range m.nid).any (fun k => (m.blk k).isSome)

/-- **The evaluator's sweep**: none with no block, the full one otherwise. -/
def sweepS (m : Mem) : Mem := if anyBlk m then sweepF m else m

theorem Mem.with_same (m : Mem) : { m with alloc := m.alloc, blk := m.blk } = m := rfl

theorem sweepS_eq_sweepF {m : Mem} (h : SInv m) : sweepS m = sweepF m := by
  unfold sweepS
  split
  · rfl
  · rename_i hn
    have hb : ∀ k, m.blk k = none := fun k => by
      cases hk : m.blk k with
      | none => rfl
      | some bl =>
        have hlt : k < m.nid := Nat.lt_of_not_le fun hc => by rw [h.nid k hc] at hk; cases hk
        exact absurd (List.any_eq_true.mpr ⟨k, List.mem_range.mpr hlt, by simp [hk]⟩) hn
    have ha : (fun i => m.alloc i && !unreachedS m i) = m.alloc := by
      funext i
      have : unreachedS m i = false := by
        unfold unreachedS
        rw [List.any_eq_false]
        intro k _; simp [hb k]
      simp [this]
    have hb' : (fun k => if reachedS m k then m.blk k else none) = m.blk := by
      funext k; simp [hb k]
    simp only [sweepF, ha, hb']

theorem sweepS_eq_sweep {m : Mem} (h : SInv m) : m.sweep = sweepS m := by
  rw [sweepS_eq_sweepF h, sweepF_eq_sweep h]

theorem sweepS_eq_sweepD {m : Mem} (h : SInv m) : m.sweepD = sweepS m := by
  rw [sweepS_eq_sweepF h, sweepF_eq_sweepD h]

theorem SInv.sweepS {m : Mem} (h : SInv m) : SInv (F.sweepS m) := by
  rw [sweepS_eq_sweepF h]; exact h.sweepF

/-! ### Sweeping twice is sweeping once -/

theorem anyS_mono {p q : Val → Bool} (hpq : ∀ u, p u = true → q u = true) {v : Val}
    (h : Val.anyS p v = true) : Val.anyS q v = true := by
  obtain ⟨w, hw, hp⟩ := Val.anyS_iff.mp h
  exact Val.anyS_iff.mpr ⟨w, hw, hpq _ hp⟩

theorem partRefers_mono {k : Nat} {ids ids' : List Nat} (hs : ∀ d, d ∈ ids' → d ∈ ids) {u : Val}
    (h : partRefers k ids' u = true) : partRefers k ids u = true := by
  cases u <;> simp_all [partRefers, List.contains_iff_mem]

theorem slotRefers_mono {B B' : Nat → Option Blk} {k : Nat}
    (hs : ∀ d, d ∈ staticIds B' k → d ∈ staticIds B k) {sl : Option Slot}
    (h : slotRefers B' k sl = true) : slotRefers B k sl = true := by
  rcases sl with _ | ⟨o, _ | v⟩
  · simp [slotRefers] at h
  · cases o <;> simp [slotRefers] at h
  · cases o
    · simp only [slotRefers] at h ⊢
      refine anyS_mono (fun u hu => ?_) h
      cases u with
      | view d o l => simp only [refersB] at hu ⊢; exact anyS_mono (fun _ => partRefers_mono hs) hu
      | _ => simp at hu
    · simp only [slotRefers, refersB] at h ⊢
      exact anyS_mono (fun u => partRefers_mono hs) h

/-- The full sweep keeps exactly the reached blocks, so what reaches what
    is as it was. -/
theorem reachedS_sweepF {m : Mem} (k : Nat) : reachedS (sweepF m) k = reachedS m k := by
  have hst : (sweepF m).st = m.st := rfl
  have hnv : (sweepF m).nv = m.nv := rfl
  cases hr : reachedS m k
  · cases hr' : reachedS (sweepF m) k
    · rfl
    · exfalso
      have hids : ∀ d, d ∈ staticIds (sweepF m).blk k → d ∈ staticIds m.blk k := by
        intro d hd; simp [sweepF, staticIds, hr] at hd
      unfold reachedS at hr hr'
      rw [hnv, hst] at hr'
      obtain ⟨x, hx, hs⟩ := List.any_eq_true.mp hr'
      have := slotRefers_mono hids hs
      rw [List.any_eq_false] at hr
      exact absurd this (by simpa using hr x hx)
  · unfold reachedS at hr ⊢
    rw [hnv, hst]
    have hsame : staticIds (sweepF m).blk k = staticIds m.blk k := by
      simp [sweepF, staticIds, show reachedS m k = true from hr]
    obtain ⟨x, hx, hs⟩ := List.any_eq_true.mp hr
    refine List.any_eq_true.mpr ⟨x, hx, ?_⟩
    exact slotRefers_mono (fun d hd => by rw [hsame]; exact hd) hs

theorem sweepF_blk_reached {m : Mem} {k : Nat} {bl : Blk} (h : (sweepF m).blk k = some bl) :
    reachedS (sweepF m) k = true := by
  rw [reachedS_sweepF]
  cases hr : reachedS m k
  · simp [sweepF, hr] at h
  · rfl

theorem sweepF_idem (m : Mem) : sweepF (sweepF m) = sweepF m := by
  have hb : (fun k => if reachedS (sweepF m) k then (sweepF m).blk k else none) = (sweepF m).blk := by
    funext k
    cases hk : (sweepF m).blk k with
    | none => split <;> rfl
    | some bl => rw [sweepF_blk_reached hk]; rfl
  have ha : (fun i => (sweepF m).alloc i && !unreachedS (sweepF m) i) = (sweepF m).alloc := by
    funext i
    have : unreachedS (sweepF m) i = false := by
      unfold unreachedS
      rw [List.any_eq_false]
      intro k _
      split
      · rename_i bl hk; simp [sweepF_blk_reached hk]
      · simp
    simp [this]
  show ({ sweepF m with alloc := fun i => (sweepF m).alloc i && !unreachedS (sweepF m) i, blk := fun k => if reachedS (sweepF m) k then (sweepF m).blk k else none } : Mem) = sweepF m
  rw [hb, ha]

/-- **The evaluator's sweep is idempotent** on the stores of this cut. -/
theorem sweepS_idem {m : Mem} (h : SInv m) : sweepS (sweepS m) = sweepS m := by
  rw [sweepS_eq_sweepF h, sweepS_eq_sweepF h.sweepF, sweepF_idem]

end F
