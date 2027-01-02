module

public import A3.NodeWrite

@[expose] public section

/-! A3 — what a step reads of a block's frozen payload (AGORA-1077, item 2b).

`Step.adequate` (`A3/Adequacy.lean`) ties the footprint to A2's rules for
the address map, and `Step.node_writes` (`A3/NodeWrite.lean`) for what a
node holds.  This file ties to the rules what a step reads of another kind
of shared state: the payload of an `arc` block, or of a string literal's
`static` block.  No step writes such a payload while its block lives
(`Step.blk`, `BlkKeep`), so a read of it races with nothing; what is
checked here is that the reads are the ones listed.

**`Step.rep`**: change block `k`'s payload to any `q` that owns the same
addresses (`KeepsIds`; the addresses are the address map's, which
`Step.adequate` covers), and every share of `k` already in the store,
anywhere, to carry `q` as its ghost payload (`mrep`).  `q` is installed
unchanged, so a share of `k` inside `q` keeps the ghost payload it has.  If
the step's block footprint (`BTouch`) does
not hold `k`, the step is still a step on the changed store, to the same
outcome, and leaves the store changed the same way (`RepRes`).  So a rule
that reads a frozen payload where `BTouch` does not say fails a proof
here.  The guarantee is one way: `BTouch` is a conservative footprint,
agreement on the blocks it marks is enough to replay the step, and a block
it marks need not be read by every derivation (a `sat` out of a view's
bounds panics on the index and the length alone, `EvalR.satOOB`).
`BTouch` holds:

  * `arc_get`'s block (`RBTouch.arcGet`).  Without it the theorem is false:
    an `Arc` of `5` changed to `6` answers `6`.
  * a `Vec` found through a borrow into a payload (`atB`, `viewB`, the
    length in an expression, `EBReads`), and a view's element in one (`satB`);
  * a global's read (`RBTouch.glob`), which compares its share's payload
    with its block's (`GlobFits`);
  * the crossing checks (`lock_new`, a cell's constructor, `chan_send`,
    `locked_restore`, a lock scope's give-back: `NoGuard`), which read the
    payloads the crossing value reaches;
  * a lock scope's give-back, which checks its binding's shares against
    their blocks (`Giveable`'s `WFv` and `SharesIn`; `BTouch.giveBack`).

Comparisons of a share's ghost payload with its block's are kept by a
change that rewrites both, which is why the change rewrites every share's
too.  Lock blocks, views and orphans (`dead`) are not changed: a lock's
payload is the runtime mutex's (as in `Step.adequate`), a view's is a lock
payload read in place, and an orphan's is moved out by `reap`. -/

namespace A3
open A2

mutual
/-- Every share of block `k` carries `q` as its ghost payload; nothing else
    changes. -/
def rep (k : Nat) (q : Val) : Val → Val
  | .node t c d es => .node t c d (repL k q es)
  | .pair a b => .pair (rep k q a) (rep k q b)
  | .inl a => .inl (rep k q a)
  | .inr a => .inr (rep k q a)
  | .pkg fs te ms e cs => .pkg fs te ms (rep k q e) cs
  | .arc j p => if j = k then .arc k q else .arc j (rep k q p)
  | .int n => .int n
  | .href c => .href c
  | .view d o l => .view d o l
  | .lk j => .lk j
  | .cell j => .cell j
def repL (k : Nat) (q : Val) : List Val → List Val
  | [] => []
  | e :: es => rep k q e :: repL k q es
end

theorem repL_eq (k : Nat) (q : Val) : (es : List Val) → repL k q es = es.map (rep k q)
  | [] => rfl
  | e :: es => by simp [repL, repL_eq k q es]

mutual
theorem ids_rep (k : Nat) (q : Val) : (v : Val) → ((rep k q v)).ids = v.ids
  | .node t c d es => by simp [rep, Val.ids, idsL_rep k q es]
  | .pair a b => by simp [rep, Val.ids, ids_rep k q a, ids_rep k q b]
  | .inl a => by simp [rep, Val.ids, ids_rep k q a]
  | .inr a => by simp [rep, Val.ids, ids_rep k q a]
  | .pkg fs te ms e cs => by simp [rep, Val.ids, ids_rep k q e]
  | .arc j p => by unfold rep; split <;> simp [Val.ids]
  | .int _ | .href _ | .view _ _ _ | .lk _ | .cell _ => by simp [rep]
theorem idsL_rep (k : Nat) (q : Val) : (es : List Val) → idsL (repL k q es) = idsL es
  | [] => rfl
  | e :: es => by simp [repL, idsL, ids_rep k q e, idsL_rep k q es]
end

theorem lendOf_rep (k : Nat) (q : Val) : (v : Val) → lendOf ((rep k q v)) = rep k q (lendOf v)
  | .node t c d es => by simp [rep, lendOf]
  | .pair a b => by simp [rep, lendOf, lendOf_rep k q a, lendOf_rep k q b]
  | .inl a => by simp [rep, lendOf, lendOf_rep k q a]
  | .inr a => by simp [rep, lendOf, lendOf_rep k q a]
  | .pkg fs te ms e cs => by simp [rep, lendOf, lendOf_rep k q e]
  | .arc j p => by unfold rep; split <;> simp [lendOf, *]
  | .int _ | .href _ | .view _ _ _ | .lk _ | .cell _ => by simp [rep, lendOf]

theorem owns_rep (k : Nat) (q : Val) : (v : Val) → (rep k q v).owns = v.owns
  | .arc j p => by unfold rep; split <;> rfl
  | .node .. | .pair .. | .inl _ | .inr _ | .pkg .. | .int _ | .href _ | .view .. | .lk _ | .cell _ => rfl

theorem isNode_rep (k : Nat) (q : Val) : (v : Val) → (rep k q v).isNode = v.isNode
  | .arc j p => by unfold rep; split <;> rfl
  | .node .. | .pair .. | .inl _ | .inr _ | .pkg .. | .int _ | .href _ | .view .. | .lk _ | .cell _ => rfl

/-- `Sub` does not enter a share: a subtree of the changed tree is the
    change of a subtree. -/
theorem sub_rep {k : Nat} {q n T : Val} (h : Sub n T) : Sub ((rep k q n)) ((rep k q T)) := by
  induction h with
  | refl => exact .refl _
  | @child e t c d es he _ ih =>
    show A2.Sub _ (.node t c d (repL k q es))
    rw [repL_eq]
    exact .child (List.mem_map_of_mem he) ih
  | fst _ ih => exact .fst ih
  | snd _ ih => exact .snd ih
  | inl _ ih => exact .inl ih
  | inr _ ih => exact .inr ih
  | pkg _ ih => exact .pkg ih

theorem sub_of_rep {k : Nat} {q w : Val} : (T : Val) → Sub w ((rep k q T)) →
    ∃ w0, Sub w0 T ∧ w = (rep k q w0)
  | .node t c d es, h => by
    simp only [rep, repL_eq] at h
    rcases h.node_inv with rfl | ⟨e, he, hs⟩
    · exact ⟨_, .refl _, by simp [rep, repL_eq]⟩
    · obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp he
      obtain ⟨w0, hw0, rfl⟩ := sub_of_rep e0 hs
      exact ⟨w0, .child he0 hw0, rfl⟩
  | .pair a b, h => by
    rcases (show Sub w (.pair ((rep k q a)) ((rep k q b))) from h).pair_inv with rfl | hs | hs
    · exact ⟨_, .refl _, rfl⟩
    · obtain ⟨w0, hw0, rfl⟩ := sub_of_rep a hs; exact ⟨w0, .fst hw0, rfl⟩
    · obtain ⟨w0, hw0, rfl⟩ := sub_of_rep b hs; exact ⟨w0, .snd hw0, rfl⟩
  | .inl a, h => by
    cases (show Sub w (.inl ((rep k q a))) from h) with
    | refl => exact ⟨_, .refl _, rfl⟩
    | inl hs => obtain ⟨w0, hw0, rfl⟩ := sub_of_rep a hs; exact ⟨w0, .inl hw0, rfl⟩
  | .inr a, h => by
    cases (show Sub w (.inr ((rep k q a))) from h) with
    | refl => exact ⟨_, .refl _, rfl⟩
    | inr hs => obtain ⟨w0, hw0, rfl⟩ := sub_of_rep a hs; exact ⟨w0, .inr hw0, rfl⟩
  | .pkg fs te ms e cs, h => by
    cases (show Sub w (.pkg fs te ms ((rep k q e)) cs) from h) with
    | refl => exact ⟨_, .refl _, rfl⟩
    | pkg hs => obtain ⟨w0, hw0, rfl⟩ := sub_of_rep e hs; exact ⟨w0, .pkg hw0, rfl⟩
  | .arc j p, h => by
    refine ⟨.arc j p, .refl _, ?_⟩
    generalize hv : rep k q (.arc j p) = v at h
    have hw : ∀ j' p', v = .arc j' p' → w = v := by intro j' p' e; subst e; cases h; rfl
    unfold rep at hv; split at hv <;> exact hw _ _ hv.symm
  | .int n, h => ⟨_, .refl _, by cases h; rfl⟩
  | .href c, h => ⟨_, .refl _, by cases h; rfl⟩
  | .view d o l, h => ⟨_, .refl _, by cases h; rfl⟩
  | .lk j, h => ⟨_, .refl _, by cases h; rfl⟩
  | .cell j, h => ⟨_, .refl _, by cases h; rfl⟩

/-! ### The changed store -/

def slotRep (k : Nat) (q : Val) (sl : Slot) : Slot := ⟨sl.own, sl.val.map (rep k q)⟩

/-- Block `k`'s payload is `q`; every other payload has its shares of `k`
    carry `q`. -/
def blkRep (k : Nat) (q : Val) (j : Nat) (bl : Blk) : Blk :=
  if j = k then { bl with pay := some q } else { bl with pay := bl.pay.map (rep k q) }

def mrep (k : Nat) (q : Val) (m : Mem) : Mem :=
  { m with st := fun x => (m.st x).map (slotRep k q), blk := fun j => (m.blk j).map (blkRep k q j),
           gl := fun g => (m.gl g).map (rep k q) }

theorem mrep_st {k : Nat} {q : Val} {m : Mem} {x : Var} {o : Bool} {v : Val}
    (h : m.st x = some ⟨o, some v⟩) : (mrep k q m).st x = some ⟨o, some (rep k q v)⟩ := by
  simp [mrep, h, slotRep]

theorem mrep_st_none {k : Nat} {q : Val} {m : Mem} {x : Var} {o : Bool}
    (h : m.st x = some ⟨o, none⟩) : (mrep k q m).st x = some ⟨o, none⟩ := by
  simp [mrep, h, slotRep]

theorem mrep_st_inv {k : Nat} {q : Val} {m : Mem} {x : Var} {o : Bool} {v : Val}
    (h : (mrep k q m).st x = some ⟨o, some v⟩) : ∃ v0, m.st x = some ⟨o, some v0⟩ ∧ v = rep k q v0 := by
  simp only [mrep, Option.map_eq_some_iff] at h
  obtain ⟨⟨o0, w⟩, hx, he⟩ := h
  simp only [slotRep, Slot.mk.injEq, Option.map_eq_some_iff] at he
  obtain ⟨rfl, v0, rfl, rfl⟩ := he
  exact ⟨v0, hx, rfl⟩

theorem rep_int {k : Nat} {q : Val} {n : Nat} : rep k q (.int n) = .int n := rfl

/-- What a block's holders read, changed: the change of what they read, for
    every block but `k`. -/
theorem blkRep_rd {k : Nat} {q : Val} {j : Nat} {bl : Blk} (hj : j ≠ k) :
    (blkRep k q j bl).rd = rep k q bl.rd := by
  have he : blkRep k q j bl = { bl with pay := bl.pay.map (rep k q) } := by simp [blkRep, hj]
  rw [he]
  obtain ⟨ty, kind, pay⟩ := bl
  cases kind <;> cases pay <;> simp [Blk.rd, Blk.tree, rep]

theorem blkRep_kind {k : Nat} {q : Val} {j : Nat} {bl : Blk} : (blkRep k q j bl).kind = bl.kind := by
  unfold blkRep; split <;> rfl

theorem blkRep_ty {k : Nat} {q : Val} {j : Nat} {bl : Blk} : (blkRep k q j bl).ty = bl.ty := by
  unfold blkRep; split <;> rfl

/-! ### What a step reads of the blocks' payloads -/

/-- The blocks whose payload an expression reads: a `Vec`'s length found
    through a borrow into a payload. -/
inductive EBReads (m : Mem) : Expr → Nat → Prop
  | len {x : Var} {c d k : Nat} {t : Ty} {es : List Val} {bl : Blk} :
      m.st x = some ⟨false, some (.href c)⟩ → m.blk k = some bl → Sub (.node t c d es) bl.rd →
      EBReads m (.len x) k
  | addL {a b : Expr} {k : Nat} : EBReads m a k → EBReads m (.add a b) k
  | addR {a b : Expr} {k : Nat} : EBReads m b k → EBReads m (.add a b) k
  | ltL {a b : Expr} {k : Nat} : EBReads m a k → EBReads m (.lt a b) k
  | ltR {a b : Expr} {k : Nat} : EBReads m b k → EBReads m (.lt a b) k
  | dec {a : Expr} {k : Nat} : EBReads m a k → EBReads m (.dec a) k

/-- A node found through a borrow, in an owned tree or in a payload other
    than block `k`'s, is found in the changed store, changed. -/
theorem nodeAt_rep {m : Mem} {k : Nat} {q : Val} {c : Nat} {t : Ty} {d : Nat} {es : List Val}
    (h : NodeAt m c (.node t c d es)) (hk : ∀ bl, m.blk k = some bl → ¬ Sub (.node t c d es) bl.rd) :
    NodeAt (mrep k q m) c (.node t c d (es.map (rep k q))) := by
  rcases h with ⟨x, T, hx, hs, _⟩ | ⟨j, bl, hj, hs, _⟩
  · refine .inl ⟨x, rep k q T, mrep_st hx, ?_, t, d, _, rfl⟩
    have := sub_rep (k := k) (q := q) hs
    simpa [rep, repL_eq] using this
  · have hjk : j ≠ k := by rintro rfl; exact hk bl hj hs
    refine .inr ⟨j, blkRep k q j bl, by simp [mrep, hj], ?_, t, d, _, rfl⟩
    rw [blkRep_rd hjk]
    have := sub_rep (k := k) (q := q) hs
    simpa [rep, repL_eq] using this

theorem vecOf_rep {m : Mem} {k : Nat} {q : Val} {x : Var} {t : Ty} {c d : Nat} {es : List Val}
    (h : VecOf m x t c d es)
    (hk : ∀ bl, m.st x = some ⟨false, some (.href c)⟩ → m.blk k = some bl → ¬ Sub (.node t c d es) bl.rd) :
    VecOf (mrep k q m) x t c d (es.map (rep k q)) := by
  obtain ⟨hc, hd, hx | ⟨hx, hn⟩⟩ := h
  · refine ⟨hc, hd, .inl ?_⟩
    have := mrep_st (k := k) (q := q) hx
    simpa [rep, repL_eq] using this
  · exact ⟨hc, hd, .inr ⟨mrep_st hx, nodeAt_rep hn fun bl hb => hk bl hx hb⟩⟩

theorem eval_rep {m : Mem} {e : Expr} {n : Nat} (h : Eval m e n) {k : Nat} {q : Val}
    (hk : ¬ EBReads m e k) : Eval (mrep k q m) e n := by
  induction h with
  | lit => exact .lit
  | var hx => exact .var (mrep_st hx)
  | add _ _ ih1 ih2 => exact .add (ih1 fun h => hk (.addL h)) (ih2 fun h => hk (.addR h))
  | lt _ _ ih1 ih2 => exact .lt (ih1 fun h => hk (.ltL h)) (ih2 fun h => hk (.ltR h))
  | dec _ ih => exact .dec (ih fun h => hk (.dec h))
  | len hv =>
    have := Eval.len (vecOf_rep (k := k) (q := q) hv fun bl hx hb hs => hk (.len hx hb hs))
    simpa using this
  | slen hx => exact .slen (mrep_st hx)
  | isl hx => exact .isl (mrep_st hx)
  | isr hx => exact .isr (mrep_st hx)
  | any => exact .any

/-! ### The change commutes with the store's updates -/

theorem mrep_set {k : Nat} {q : Val} {m : Mem} {x : Var} {sl : Slot} :
    mrep k q (m.set x sl) = (mrep k q m).set x (slotRep k q sl) := by
  simp only [mrep, Mem.set]
  congr 1
  funext i
  by_cases hi : i = x
  · subst hi; simp [upd]
  · simp [upd, hi]

theorem mrep_remove {k : Nat} {q : Val} {m : Mem} {x : Var} :
    mrep k q (m.remove x) = (mrep k q m).remove x := by
  simp only [mrep, Mem.remove]
  congr 1
  funext i
  by_cases hi : i = x
  · subst hi; simp [upd]
  · simp [upd, hi]

theorem mrep_blk {k : Nat} {q : Val} {m : Mem} {j : Nat} {bl : Blk} :
    mrep k q { m with blk := upd m.blk j (some bl) } =
      { mrep k q m with blk := upd (mrep k q m).blk j (some (blkRep k q j bl)) } := by
  simp only [mrep]
  congr 1
  funext i
  by_cases hi : i = j
  · subst hi; simp [upd]
  · simp [upd, hi]

theorem rep_eq_lk {k : Nat} {q : Val} {j : Nat} : (w : Val) → rep k q w = .lk j → w = .lk j
  | .arc j' p, h => by unfold rep at h; split at h <;> cases h
  | .node .., h | .pair .., h | .inl _, h | .inr _, h | .pkg .., h | .int _, h | .href _, h
  | .view .., h | .cell _, h => by cases h
  | .lk _, h => h

theorem rep_eq_pair {k : Nat} {q : Val} {a b : Val} :
    (w : Val) → rep k q w = .pair a b → ∃ a0 b0, w = .pair a0 b0 ∧ rep k q a0 = a ∧ rep k q b0 = b
  | .arc j' p, h => by unfold rep at h; split at h <;> cases h
  | .node .., h | .inl _, h | .inr _, h | .pkg .., h | .int _, h | .href _, h
  | .view .., h | .cell _, h | .lk _, h => by cases h
  | .pair a0 b0, h => by cases h; exact ⟨a0, b0, rfl, rfl, rfl⟩

theorem mrep_nid_blk {k : Nat} {q : Val} {m : Mem} {n j : Nat} {bl : Blk} :
    mrep k q { m with nid := n, blk := upd m.blk j (some bl) } =
      { mrep k q m with nid := n, blk := upd (mrep k q m).blk j (some (blkRep k q j bl)) } := by
  simp only [mrep]
  congr 1
  funext i
  by_cases hi : i = j
  · subst hi; simp [upd]
  · simp [upd, hi]

theorem mrep_anb {k : Nat} {q : Val} {m : Mem} {a : Nat → Bool} {n j : Nat} {bl : Blk} :
    mrep k q { m with alloc := a, nid := n, blk := upd m.blk j (some bl) } =
      { mrep k q m with alloc := a, nid := n, blk := upd (mrep k q m).blk j (some (blkRep k q j bl)) } := by
  simp only [mrep]
  congr 1
  funext i
  by_cases hi : i = j
  · subst hi; simp [upd]
  · simp [upd, hi]

/-- A value the change maps to a cell share is that share. -/
theorem rep_eq_cell {k : Nat} {q : Val} {j : Nat} : (w : Val) → rep k q w = .cell j → w = .cell j
  | .arc j' p, h => by unfold rep at h; split at h <;> cases h
  | .node .., h | .pair .., h | .inl _, h | .inr _, h | .pkg .., h | .int _, h | .href _, h
  | .view .., h | .lk _, h => by cases h
  | .cell _, h => h

theorem sub_cell_rep {k : Nat} {q : Val} {j : Nat} {v : Val} :
    Sub (.cell j) (rep k q v) ↔ Sub (.cell j) v := by
  constructor
  · intro h
    obtain ⟨w0, hw0, he⟩ := sub_of_rep v h
    rw [rep_eq_cell w0 he.symm] at hw0
    exact hw0
  · intro h; exact sub_rep (k := k) (q := q) h

theorem sub_href_rep {k : Nat} {q : Val} {c : Nat} {v : Val} :
    Sub (.href c) (rep k q v) ↔ Sub (.href c) v := by
  constructor
  · intro h
    obtain ⟨w0, hw0, he⟩ := sub_of_rep v h
    have : w0 = .href c := by
      cases w0 <;> (try (unfold rep at he; split at he)) <;> cases he <;> rfl
    rw [this] at hw0; exact hw0
  · intro h; exact sub_rep (k := k) (q := q) h

theorem sub_view_rep {k : Nat} {q : Val} {d o l : Nat} {v : Val} :
    Sub (.view d o l) (rep k q v) ↔ Sub (.view d o l) v := by
  constructor
  · intro h
    obtain ⟨w0, hw0, he⟩ := sub_of_rep v h
    have : w0 = .view d o l := by
      cases w0 <;> (try (unfold rep at he; split at he)) <;> cases he <;> rfl
    rw [this] at hw0; exact hw0
  · intro h; exact sub_rep (k := k) (q := q) h

theorem sub_lk_rep {k : Nat} {q : Val} {j : Nat} {v : Val} :
    Sub (.lk j) (rep k q v) ↔ Sub (.lk j) v := by
  constructor
  · intro h
    obtain ⟨w0, hw0, he⟩ := sub_of_rep v h
    have : w0 = .lk j := by
      cases w0 <;> (try (unfold rep at he; split at he)) <;> cases he <;> rfl
    rw [this] at hw0; exact hw0
  · intro h; exact sub_rep (k := k) (q := q) h

theorem rep_arc_eq {k : Nat} {q : Val} {j : Nat} {p : Val} : ∃ p', rep k q (.arc j p) = .arc j p' := by
  unfold rep; split
  · next h => subst h; exact ⟨q, rfl⟩
  · exact ⟨_, rfl⟩

theorem rep_eq_arc {k : Nat} {q : Val} {j : Nat} {p : Val} :
    (w : Val) → rep k q w = .arc j p → ∃ p0, w = .arc j p0
  | .arc j' p0, h => by
    unfold rep at h; split at h
    · next he => subst he; cases h; exact ⟨p0, rfl⟩
    · cases h; exact ⟨p0, rfl⟩
  | .node .., h | .pair .., h | .inl _, h | .inr _, h | .pkg .., h | .int _, h | .href _, h
  | .view .., h | .lk _, h | .cell _, h => by cases h

theorem sub_arc_rep {k : Nat} {q : Val} {j : Nat} {v : Val} :
    (∃ p, Sub (.arc j p) (rep k q v)) ↔ ∃ p, Sub (.arc j p) v := by
  constructor
  · rintro ⟨p, h⟩
    obtain ⟨w0, hw0, he⟩ := sub_of_rep v h
    obtain ⟨p0, rfl⟩ := rep_eq_arc w0 he.symm
    exact ⟨p0, hw0⟩
  · rintro ⟨p, h⟩
    obtain ⟨p', he⟩ := rep_arc_eq (k := k) (q := q) (j := j) (p := p)
    exact ⟨p', he ▸ sub_rep h⟩

theorem shareIn_iff {j : Nat} {v : Val} :
    ShareIn j v ↔ (∃ p, Sub (.arc j p) v) ∨ Sub (.lk j) v ∨ Sub (.cell j) v := by
  unfold ShareIn
  constructor
  · rintro (⟨p, h⟩ | h)
    · cases p with
      | none => exact .inr (.inl h)
      | some p => exact .inl ⟨p, h⟩
    · exact .inr (.inr h)
  · rintro (⟨p, h⟩ | h | h)
    · exact .inl ⟨some p, h⟩
    · exact .inl ⟨none, h⟩
    · exact .inr h

/-- A share of a block is in the changed value exactly where it was. -/
theorem shareIn_rep {k : Nat} {q : Val} {j : Nat} {v : Val} : ShareIn j (rep k q v) ↔ ShareIn j v := by
  rw [shareIn_iff, shareIn_iff, sub_arc_rep, sub_lk_rep, sub_cell_rep]

/-! ### What the blocks reach, changed -/

/-- The blocks of the changed store. -/
def blkMap (k : Nat) (q : Val) (B : Nat → Option Blk) : Nat → Option Blk :=
  fun j => (B j).map (blkRep k q j)

theorem mrep_blk_eq {k : Nat} {q : Val} {m : Mem} : (mrep k q m).blk = blkMap k q m.blk := rfl

theorem blkMap_some {k : Nat} {q : Val} {B : Nat → Option Blk} {j : Nat} {bl : Blk} (h : B j = some bl) :
    blkMap k q B j = some (blkRep k q j bl) := by simp [blkMap, h]

theorem blkMap_inv {k : Nat} {q : Val} {B : Nat → Option Blk} {j : Nat} {bl' : Blk}
    (h : blkMap k q B j = some bl') : ∃ bl, B j = some bl ∧ bl' = blkRep k q j bl := by
  simp only [blkMap, Option.map_eq_some_iff] at h
  obtain ⟨bl, hb, rfl⟩ := h
  exact ⟨bl, hb, rfl⟩

theorem blkRep_keeps {k : Nat} {q : Val} {j : Nat} {bl : Blk} (hj : j ≠ k) :
    (blkRep k q j bl).keeps = rep k q bl.keeps := by
  have he : blkRep k q j bl = { bl with pay := bl.pay.map (rep k q) } := by simp [blkRep, hj]
  rw [he]
  obtain ⟨ty, kind, pay⟩ := bl
  cases pay <;> rfl

/-- The payload `q` owns the addresses block `k`'s did. -/
def KeepsIds (k : Nat) (q : Val) (B : Nat → Option Blk) : Prop :=
  ∀ bl, B k = some bl → (blkRep k q k bl).rd.ids = bl.rd.ids

theorem rd_ids_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hq : KeepsIds k q B) {j : Nat} {bl : Blk}
    (hj : B j = some bl) : (blkRep k q j bl).rd.ids = bl.rd.ids := by
  by_cases he : j = k
  · subst he; exact hq bl hj
  · rw [blkRep_rd he, ids_rep]

theorem refers_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hq : KeepsIds k q B) {v : Val} {j : Nat} :
    Refers (blkMap k q B) (rep k q v) j ↔ Refers B v j := by
  unfold Refers
  rw [shareIn_rep]
  constructor
  · rintro (h | ⟨bl', hb, hst, d, o, l, hv, hi⟩)
    · exact .inl h
    · obtain ⟨bl, hb0, rfl⟩ := blkMap_inv hb
      rw [rd_ids_rep hq hb0] at hi
      rw [blkRep_kind] at hst
      exact .inr ⟨bl, hb0, hst, d, o, l, sub_view_rep.mp hv, hi⟩
  · rintro (h | ⟨bl, hb, hst, d, o, l, hv, hi⟩)
    · exact .inl h
    · refine .inr ⟨_, blkMap_some hb, by rw [blkRep_kind]; exact hst, d, o, l, sub_view_rep.mpr hv, ?_⟩
      rw [rd_ids_rep hq hb]; exact hi

/-- **What the roots reach is what the changed roots reach**, when they do
    not reach the changed block. -/
theorem reached_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hq : KeepsIds k q B) {R R' : Val → Prop}
    (hR : ∀ v, R' v ↔ ∃ v0, R v0 ∧ v = rep k q v0) (hk : ¬ Reached R B k) {j : Nat} :
    Reached R' (blkMap k q B) j ↔ Reached R B j := by
  constructor
  · intro h
    induction h with
    | root hr hf =>
      obtain ⟨v0, hv0, rfl⟩ := (hR _).mp hr
      exact .root hv0 ((refers_rep hq).mp hf)
    | @pay j1 j2 bl' _ hb hf ih =>
      obtain ⟨bl, hb0, rfl⟩ := blkMap_inv hb
      have hne : j2 ≠ k := by rintro rfl; exact hk ih
      rw [blkRep_keeps hne] at hf
      exact .pay ih hb0 ((refers_rep hq).mp hf)
  · intro h
    induction h with
    | root hr hf => exact .root ((hR _).mpr ⟨_, hr, rfl⟩) ((refers_rep hq).mpr hf)
    | @pay j1 j2 bl hr hb hf ih =>
      have hne : j2 ≠ k := by rintro rfl; exact hk hr
      refine .pay ih (blkMap_some hb) ?_
      rw [blkRep_keeps hne]
      exact (refers_rep hq).mpr hf

/-! ### A share of the changed block, anywhere in a value -/

/-- `v` holds a share of block `k` somewhere, inside other shares' ghost
    payloads too: what the change would rewrite. -/
inductive GhostIn (k : Nat) : Val → Prop
  | here {p : Val} : GhostIn k (.arc k p)
  | inArc {j : Nat} {p : Val} : GhostIn k p → GhostIn k (.arc j p)
  | node {t : Ty} {c d : Nat} {es : List Val} {e : Val} : e ∈ es → GhostIn k e → GhostIn k (.node t c d es)
  | fst {a b : Val} : GhostIn k a → GhostIn k (.pair a b)
  | snd {a b : Val} : GhostIn k b → GhostIn k (.pair a b)
  | inl {a : Val} : GhostIn k a → GhostIn k (.inl a)
  | inr {a : Val} : GhostIn k a → GhostIn k (.inr a)
  | pkg {fs : List Nat} {te : Ty} {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)} :
      GhostIn k e → GhostIn k (.pkg fs te ms e cs)

mutual
/-- A value with no share of `k` is not changed. -/
theorem rep_of_not_ghost {k : Nat} {q : Val} : (v : Val) → ¬ GhostIn k v → rep k q v = v
  | .node t c d es, h => by
    simp only [rep]
    rw [repL_of_not_ghost es fun e he hg => h (.node he hg)]
  | .pair a b, h => by
    simp only [rep, rep_of_not_ghost a fun hg => h (.fst hg), rep_of_not_ghost b fun hg => h (.snd hg)]
  | .inl a, h => by simp only [rep, rep_of_not_ghost a fun hg => h (.inl hg)]
  | .inr a, h => by simp only [rep, rep_of_not_ghost a fun hg => h (.inr hg)]
  | .pkg fs te ms e cs, h => by simp only [rep, rep_of_not_ghost e fun hg => h (.pkg hg)]
  | .arc j p, h => by
    unfold rep
    split
    · next he => subst he; exact absurd .here h
    · rw [rep_of_not_ghost p fun hg => h (.inArc hg)]
  | .int _, _ | .href _, _ | .view .., _ | .lk _, _ | .cell _, _ => rfl
theorem repL_of_not_ghost {k : Nat} {q : Val} : (es : List Val) → (∀ e ∈ es, ¬ GhostIn k e) →
    repL k q es = es
  | [], _ => rfl
  | e :: es, h => by
    simp only [repL]
    rw [rep_of_not_ghost e (h e (by simp)), repL_of_not_ghost es fun e' he' => h e' (by simp [he'])]
end

/-- The change of a value holds a share of `k` where the value did. -/
theorem ghostIn_rep {k : Nat} {q : Val} : (v : Val) → GhostIn k (rep k q v) → GhostIn k v
  | .node t c d es, h => by
    simp only [rep, repL_eq] at h
    cases h with
    | node he hg =>
      obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp he
      exact .node he0 (ghostIn_rep e0 hg)
  | .pair a b, h => by
    cases (show GhostIn k (.pair (rep k q a) (rep k q b)) from h) with
    | fst hg => exact .fst (ghostIn_rep a hg)
    | snd hg => exact .snd (ghostIn_rep b hg)
  | .inl a, h => by
    cases (show GhostIn k (.inl (rep k q a)) from h) with
    | inl hg => exact .inl (ghostIn_rep a hg)
  | .inr a, h => by
    cases (show GhostIn k (.inr (rep k q a)) from h) with
    | inr hg => exact .inr (ghostIn_rep a hg)
  | .pkg fs te ms e cs, h => by
    cases (show GhostIn k (.pkg fs te ms (rep k q e) cs) from h) with
    | pkg hg => exact .pkg (ghostIn_rep e hg)
  | .arc j p, h => by
    unfold rep at h
    split at h
    · next he => subst he; exact .here
    · cases h with
      | here => exact .here
      | inArc hg => exact .inArc (ghostIn_rep p hg)
  | .int _, h | .href _, h | .view .., h | .lk _, h | .cell _, h => by cases h

/-- A value with no share of `k` is the change of itself only. -/
theorem eq_of_rep_eq {k : Nat} {q : Val} {p0 w : Val} (he : rep k q p0 = w) (hw : ¬ GhostIn k w) : p0 = w := by
  have hp : ¬ GhostIn k p0 := by
    intro hg
    apply hw
    rw [← he]
    clear he hw
    induction hg with
    | here => unfold rep; simp; exact .here
    | @inArc j p _ ih =>
      unfold rep; split
      · next he => subst he; exact .here
      · exact .inArc ih
    | @node t c d es e hm _ ih =>
      simp only [rep, repL_eq]; exact .node (List.mem_map_of_mem hm) ih
    | fst _ ih => exact .fst ih
    | snd _ ih => exact .snd ih
    | inl _ ih => exact .inl ih
    | inr _ ih => exact .inr ih
    | pkg _ ih => exact .pkg ih
  rw [← he, rep_of_not_ghost p0 hp]

/-! ### The checks that read the blocks -/

theorem noGuard_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hq : KeepsIds k q B) {vs : List Val}
    (hk : ¬ Reached (· ∈ vs) B k) :
    NoGuard (blkMap k q B) (vs.map (rep k q)) ↔ NoGuard B vs := by
  have hR : ∀ v, (v ∈ vs.map (rep k q)) ↔ ∃ v0, v0 ∈ vs ∧ v = rep k q v0 := by
    intro v; simp only [List.mem_map]; constructor
    · rintro ⟨v0, h, rfl⟩; exact ⟨v0, h, rfl⟩
    · rintro ⟨v0, h, rfl⟩; exact ⟨v0, h, rfl⟩
  unfold NoGuard
  constructor
  · intro h j hj bl hb
    have := h j ((reached_rep hq hR hk).mpr hj) _ (blkMap_some hb)
    rwa [blkRep_kind] at this
  · intro h j hj bl' hb
    obtain ⟨bl, hb0, rfl⟩ := blkMap_inv hb
    rw [blkRep_kind]
    exact h j ((reached_rep hq hR hk).mp hj) bl hb0

/-- The slots of the changed store. -/
def stMap (k : Nat) (q : Val) (st : Var → Option Slot) : Var → Option Slot := fun x => (st x).map (slotRep k q)

theorem mrep_st_eq {k : Nat} {q : Val} {m : Mem} : (mrep k q m).st = stMap k q m.st := rfl

theorem sendCheck_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hq : KeepsIds k q B) {vs : List Val}
    {st : Var → Option Slot} (hk : ¬ Reached (· ∈ vs) B k) :
    SendCheck (blkMap k q B) (vs.map (rep k q)) (stMap k q st) ↔ SendCheck B vs st := by
  unfold SendCheck
  rw [noGuard_rep hq hk]
  apply and_congr_left'
  constructor
  · intro h j ⟨v, hv, hs⟩ y w hy
    have hy' : stMap k q st y = some ⟨true, some (rep k q w)⟩ := by simp [stMap, hy, slotRep]
    have := h j ⟨rep k q v, List.mem_map_of_mem hv, sub_cell_rep.mpr hs⟩ y _ hy'
    exact fun hw => this (sub_cell_rep.mpr hw)
  · intro h j ⟨v, hv, hs⟩ y w hy
    obtain ⟨v0, hv0, rfl⟩ := List.mem_map.mp hv
    simp only [stMap, Option.map_eq_some_iff] at hy
    obtain ⟨⟨o, w0⟩, hy0, he⟩ := hy
    simp only [slotRep, Slot.mk.injEq, Option.map_eq_some_iff] at he
    obtain ⟨rfl, w1, rfl, rfl⟩ := he
    have := h j ⟨v0, hv0, sub_cell_rep.mp hs⟩ y w1 hy0
    exact fun hw => this (sub_cell_rep.mp hw)

theorem recvCheck_rep {k : Nat} {q : Val} {v : Val} {es : List Val} :
    RecvCheck (rep k q v) (es.map (rep k q)) ↔ RecvCheck v es := by
  unfold RecvCheck
  constructor
  · intro h j hj e he hs
    exact h j (sub_cell_rep.mpr hj) _ (List.mem_map_of_mem he) (sub_cell_rep.mpr hs)
  · intro h j hj e he hs
    obtain ⟨e0, he0, rfl⟩ := List.mem_map.mp he
    exact h j (sub_cell_rep.mp hj) e0 he0 (sub_cell_rep.mp hs)

/-- The changed block is no view. -/
def NotView (k : Nat) (B : Nat → Option Blk) : Prop := ∀ bl, B k = some bl → bl.kind ≠ .view

theorem hasView_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hv : NotView k B) {j : Nat} :
    HasView (blkMap k q B) j ↔ HasView B j := by
  unfold HasView
  constructor
  · rintro ⟨j', t, p, h⟩
    obtain ⟨bl, hb, he⟩ := blkMap_inv h
    have hne : j' ≠ k := by
      rintro rfl
      have := congrArg Blk.kind he
      rw [blkRep_kind] at this
      exact hv bl hb this.symm
    simp only [blkRep, hne, ite_false] at he
    obtain ⟨ty, kind, pay⟩ := bl
    simp only [Blk.mk.injEq] at he
    obtain ⟨rfl, rfl, hp⟩ := he
    cases pay with
    | none => cases hp
    | some p0 =>
      simp only [Option.map_some, Option.some.injEq] at hp
      obtain ⟨a0, b0, rfl, ha, -⟩ := rep_eq_pair p0 hp.symm
      rw [rep_eq_lk a0 ha] at hb
      exact ⟨j', _, b0, hb⟩
  · rintro ⟨j', t, p, h⟩
    refine ⟨j', t, rep k q p, ?_⟩
    have := blkMap_some (k := k) (q := q) h
    have hne : j' ≠ k := by rintro rfl; exact hv _ h rfl
    rw [this]; simp [blkRep, hne, rep]

theorem ownedCell_rep {k : Nat} {q : Val} {m : Mem} {j : Nat} : OwnedCell (mrep k q m) j ↔ OwnedCell m j := by
  unfold OwnedCell
  constructor
  · rintro ⟨x, T, hx, hs⟩
    obtain ⟨T0, hx0, rfl⟩ := mrep_st_inv hx
    exact ⟨x, T0, hx0, sub_cell_rep.mp hs⟩
  · rintro ⟨x, T, hx, hs⟩
    exact ⟨x, rep k q T, mrep_st hx, sub_cell_rep.mpr hs⟩

theorem lockAt_rep {k : Nat} {q : Val} {m : Mem} {a : Var} {j : Nat} : LockAt (mrep k q m) a j ↔ LockAt m a j := by
  unfold LockAt
  constructor
  · rintro ⟨o, h | h⟩
    · obtain ⟨v0, h0, he⟩ := mrep_st_inv h
      rw [rep_eq_lk v0 he.symm] at h0; exact ⟨o, .inl h0⟩
    · obtain ⟨v0, h0, he⟩ := mrep_st_inv h
      rw [rep_eq_cell v0 he.symm] at h0; exact ⟨o, .inr h0⟩
  · rintro ⟨o, h | h⟩
    · exact ⟨o, .inl (mrep_st h)⟩
    · exact ⟨o, .inr (mrep_st h)⟩

/-! ### The changed block: an `arc` or a `static` one -/

/-- Block `k` holds a frozen payload: an `arc` block's or a literal's text,
    which no step writes while the block lives. -/
def Frozen (k : Nat) (B : Nat → Option Blk) : Prop :=
  ∃ bl, B k = some bl ∧ (bl.kind = .arc ∨ bl.kind = .static)

theorem Frozen.notView {k : Nat} {B : Nat → Option Blk} (h : Frozen k B) : NotView k B := by
  intro bl hb hv
  obtain ⟨bl', hb', hk⟩ := h
  rw [hb] at hb'; cases hb'
  rcases hk with hk | hk <;> rw [hv] at hk <;> cases hk

theorem Frozen.ne {k : Nat} {B : Nat → Option Blk} (h : Frozen k B) {j : Nat} {bl : Blk}
    (hj : B j = some bl) (hk : bl.kind ≠ .arc ∧ bl.kind ≠ .static) : j ≠ k := by
  rintro rfl
  obtain ⟨bl', hb', hk'⟩ := h
  rw [hj] at hb'; cases hb'
  rcases hk' with h' | h'
  · exact hk.1 h'
  · exact hk.2 h'

theorem Frozen.fresh {k : Nat} {B : Nat → Option Blk} (h : Frozen k B) {j : Nat} (hj : B j = none) :
    j ≠ k := by
  rintro rfl; obtain ⟨bl, hb, _⟩ := h; rw [hb] at hj; cases hj

theorem blkRep_ne {k : Nat} {q : Val} {j : Nat} {bl : Blk} (hj : j ≠ k) :
    blkRep k q j bl = { bl with pay := bl.pay.map (rep k q) } := by simp [blkRep, hj]

theorem rep_node {k : Nat} {q : Val} {t : Ty} {c d : Nat} {es : List Val} :
    rep k q (.node t c d es) = .node t c d (es.map (rep k q)) := by simp [rep, repL_eq]

theorem rep_arc_ne {k : Nat} {q : Val} {j : Nat} {p : Val} (hj : j ≠ k) :
    rep k q (.arc j p) = .arc j (rep k q p) := by simp [rep, hj]

/-- A lock block of the changed store: the change of its payload. -/
theorem blkMap_lock {k : Nat} {q : Val} {B : Nat → Option Blk} (hf : Frozen k B) {j : Nat} {t : Ty}
    {o : Option Val} (hj : B j = some ⟨t, .lock, o⟩) : blkMap k q B j = some ⟨t, .lock, o.map (rep k q)⟩ := by
  rw [blkMap_some hj, blkRep_ne (hf.ne hj ⟨nofun, nofun⟩)]

/-- A lock block set, in the changed store. -/
theorem mrep_lock {k : Nat} {q : Val} {m : Mem} (hf : Frozen k m.blk) {j : Nat} {t : Ty} {o : Option Val}
    (hj : ∃ o0, m.blk j = some ⟨t, .lock, o0⟩) :
    mrep k q { m with blk := upd m.blk j (some ⟨t, .lock, o⟩) } =
      { mrep k q m with blk := upd (mrep k q m).blk j (some ⟨t, .lock, o.map (rep k q)⟩) } := by
  obtain ⟨o0, hj⟩ := hj
  rw [mrep_blk, blkRep_ne (hf.ne hj ⟨nofun, nofun⟩)]

theorem TakeVal.rep {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) {k : Nat} {q : Val} :
    TakeVal (mrep k q m) y (A3.rep k q v) (mrep k q m1) := by
  cases h with
  | own hy => rw [mrep_set]; exact .own (mrep_st hy)
  | bor hy hc => exact .bor (mrep_st hy) fun j hs => hc j (sub_cell_rep.mp hs)

theorem TakeVal.slot {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : ∃ o, m.st y = some ⟨o, some v⟩ := by
  cases h with
  | own hy => exact ⟨_, hy⟩
  | bor hy _ => exact ⟨_, hy⟩

/-! ### What a right-hand side reads of the frozen payloads -/

inductive RBTouch (m : Mem) : Rhs → Nat → Prop
  | expr {e : Expr} {k : Nat} : EBReads m e k → RBTouch m (.expr e) k
  /-- A `Vec` found through a borrow into a payload: its element or length. -/
  | atB {y : Var} {i : Expr} {c d k : Nat} {t : Ty} {es : List Val} {bl : Blk} :
      m.st y = some ⟨false, some (.href c)⟩ → m.blk k = some bl → Sub (.node t c d es) bl.rd →
      RBTouch m (.at y i) k
  | atI {y : Var} {i : Expr} {k : Nat} : EBReads m i k → RBTouch m (.at y i) k
  | viewB {y : Var} {c d k : Nat} {t : Ty} {es : List Val} {bl : Blk} :
      m.st y = some ⟨false, some (.href c)⟩ → m.blk k = some bl → Sub (.node t c d es) bl.rd →
      RBTouch m (.view y) k
  /-- A view's element, read in a payload (a literal's text, an `Arc`'s `Vec`). -/
  | satB {y : Var} {i : Expr} {c d o l k : Nat} {t : Ty} {es : List Val} {bl : Blk} :
      m.st y = some ⟨false, some (.view d o l)⟩ → m.blk k = some bl → Sub (.node t c d es) bl.rd →
      RBTouch m (.sat y i) k
  | satI {y : Var} {i : Expr} {k : Nat} : EBReads m i k → RBTouch m (.sat y i) k
  | removeI {y : Var} {i : Expr} {k : Nat} : EBReads m i k → RBTouch m (.remove y i) k
  | splitOffI {y : Var} {i : Expr} {k : Nat} : EBReads m i k → RBTouch m (.splitOff y i) k
  | atomicL {op : AOp} {a : Var} {e1 e2 : Expr} {k : Nat} : EBReads m e1 k → RBTouch m (.atomic op a e1 e2) k
  | atomicR {op : AOp} {a : Var} {e1 e2 : Expr} {k : Nat} : EBReads m e2 k → RBTouch m (.atomic op a e1 e2) k
  /-- `arc_get` lends its block's payload. -/
  | arcGet {a : Var} {o : Bool} {k : Nat} {p : Val} :
      m.st a = some ⟨o, some (.arc k p)⟩ → RBTouch m (.arcGet a) k
  /-- A global's read compares its share's payload with its block's. -/
  | glob {g : Nat} {t : Ty} {v : Val} {k : Nat} : m.gl g = some v → GhostIn k v → RBTouch m (.glob g t) k
  /-- The crossing check reads the payloads the crossing value reaches. -/
  | lockNew {t : Ty} {y : Var} {o : Bool} {v : Val} {k : Nat} :
      m.st y = some ⟨o, some v⟩ → Reached (· ∈ [v]) m.blk k → RBTouch m (.lockNew t y) k
  | cellNew {t : Ty} {y : Var} {o : Bool} {v : Val} {k : Nat} :
      m.st y = some ⟨o, some v⟩ → Reached (· ∈ [v]) m.blk k → RBTouch m (.cellNew t y) k
  | chanSend {a y : Var} {o : Bool} {v : Val} {k : Nat} :
      m.st y = some ⟨o, some v⟩ → Reached (· ∈ [v]) m.blk k → RBTouch m (.chanSend a y) k
  | lockRestore {a y : Var} {o : Bool} {v : Val} {k : Nat} :
      m.st y = some ⟨o, some v⟩ → Reached (· ∈ [v]) m.blk k → RBTouch m (.lockRestore a y) k

theorem map_eraseIdx {α β : Type} (f : α → β) : (l : List α) → (n : Nat) →
    (l.map f).eraseIdx n = (l.eraseIdx n).map f
  | [], _ => rfl
  | _ :: _, 0 => rfl
  | a :: l, n + 1 => by simp [map_eraseIdx f l n]

theorem DataAt.rep {m : Mem} {k : Nat} {q : Val} {d : Nat} {t : Ty} {c : Nat} {es : List Val}
    (h : DataAt m d (.node t c d es)) (hk : ∀ bl, m.blk k = some bl → ¬ Sub (.node t c d es) bl.rd) :
    DataAt (mrep k q m) d (.node t c d (es.map (A3.rep k q))) := by
  rcases h with ⟨x, T, hx, hs, _⟩ | ⟨j, bl, hj, hs, _⟩
  · refine .inl ⟨x, A3.rep k q T, mrep_st hx, ?_, t, c, _, rfl⟩
    have := sub_rep (k := k) (q := q) hs
    rwa [rep_node] at this
  · have hjk : j ≠ k := by rintro rfl; exact hk bl hj hs
    refine .inr ⟨j, blkRep k q j bl, blkMap_some hj, ?_, t, c, _, rfl⟩
    rw [blkRep_rd hjk]
    have := sub_rep (k := k) (q := q) hs
    rwa [rep_node] at this

/-- A share's block other than `k`, read in the changed store: as before. -/
theorem arcBlk_rep {k : Nat} {q : Val} {B : Nat → Option Blk} {j : Nat} (hj : j ≠ k) {u : Ty} {p : Val}
    (hp : ¬ GhostIn k p) : ArcBlk (blkMap k q B j) u p ↔ ArcBlk (B j) u p := by
  have hp' : rep k q p = p := rep_of_not_ghost p hp
  unfold ArcBlk
  constructor
  · rintro (⟨hu, hb⟩ | ⟨w, k0, p0, rfl, hpe, hb⟩)
    · obtain ⟨bl, hb0, he⟩ := blkMap_inv hb
      rw [blkRep_ne hj] at he
      obtain ⟨ty, kind, pay⟩ := bl
      simp only [Blk.mk.injEq] at he
      obtain ⟨rfl, rfl, hpay⟩ := he
      cases pay with
      | none => cases hpay
      | some p1 =>
        simp only [Option.map_some, Option.some.injEq] at hpay
        rw [eq_of_rep_eq hpay.symm hp] at hb0
        exact .inl ⟨hu, hb0⟩
    · obtain ⟨bl, hb0, he⟩ := blkMap_inv hb
      rw [blkRep_ne hj] at he
      obtain ⟨ty, kind, pay⟩ := bl
      simp only [Blk.mk.injEq] at he
      obtain ⟨rfl, rfl, hpay⟩ := he
      cases pay with
      | none => cases hpay
      | some p1 =>
        simp only [Option.map_some, Option.some.injEq] at hpay
        rw [eq_of_rep_eq hpay.symm hp] at hb0
        exact .inr ⟨w, k0, p0, rfl, hpe, hb0⟩
  · rintro (⟨hu, hb⟩ | ⟨w, k0, p0, rfl, hpe, hb⟩)
    · refine .inl ⟨hu, ?_⟩
      rw [blkMap_some hb, blkRep_ne hj]; simp [hp']
    · refine .inr ⟨w, k0, p0, rfl, hpe, ?_⟩
      rw [blkMap_some hb, blkRep_ne hj]; simp only [Option.map_some, hp']

/-- A global's share, read in the changed store. -/
theorem globFits_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hf : Frozen k B) {t : Ty} {v : Val}
    (h : GlobFits B t v) (hg : ¬ GhostIn k v) : GlobFits (blkMap k q B) t (rep k q v) := by
  rw [rep_of_not_ghost v hg]
  rcases h with ⟨u, j, o, rfl, rfl, hj⟩ | ⟨u, j, p, rfl, rfl, hj⟩
  · exact .inl ⟨u, j, _, rfl, rfl, blkMap_lock hf hj⟩
  · have hjk : j ≠ k := by rintro rfl; exact hg .here
    exact .inr ⟨u, j, p, rfl, rfl, (arcBlk_rep hjk fun h => hg (.inArc h)).mpr hj⟩

theorem globFits_rep_inv {k : Nat} {q : Val} {B : Nat → Option Blk} {t : Ty} {v : Val}
    (h : GlobFits (blkMap k q B) t v) (hg : ¬ GhostIn k v) : GlobFits B t v := by
  rcases h with ⟨u, j, o, rfl, rfl, hj⟩ | ⟨u, j, p, rfl, rfl, hj⟩
  · obtain ⟨bl, hb, he⟩ := blkMap_inv hj
    obtain ⟨ty, kind, pay⟩ := bl
    have hk := congrArg Blk.kind he
    have ht := congrArg Blk.ty he
    rw [blkRep_kind] at hk; rw [blkRep_ty] at ht
    simp only at hk ht
    subst hk ht
    exact .inl ⟨_, j, pay, rfl, rfl, hb⟩
  · have hjk : j ≠ k := by rintro rfl; exact hg .here
    exact .inr ⟨u, j, p, rfl, rfl, (arcBlk_rep hjk fun h => hg (.inArc h)).mp hj⟩

/-! ### A right-hand side on the changed store -/

/-- The field at a path of the changed value is the field, changed. -/
theorem fieldAt_rep {k : Nat} {q : Val} : ∀ {p : List Bool} {T x : Val}, fieldAt p T = some x →
    fieldAt p (rep k q T) = some (rep k q x)
  | [], _, _, h => by cases h; rfl
  | b :: p, T, x, h => by
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    cases b
    · exact fieldAt_rep (p := p) h'
    · exact fieldAt_rep (p := p) h'

/-- **Evaluating a right-hand side that reads nothing of block `k`'s
    payload**, on the store with that payload changed, gives the changed
    value and store. -/
theorem EvalR.rep_ok {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1)) {k : Nat}
    {q : Val} (hf : Frozen k m.blk) (hq : KeepsIds k q m.blk) (hr : ¬ RBTouch m r k) :
    EvalR (mrep k q m) r (.ok (rep k q v) o (mrep k q m1)) := by
  cases h with
  | expr he => exact .expr (eval_rep he fun h => hr (.expr h))
  | @new t es hes =>
    have hm : ∀ l : List Val, (∀ e ∈ l, ∃ n, e = .int n) → l.map (rep k q) = l := by
      intro l hl
      induction l with
      | nil => rfl
      | cons e l ih =>
        obtain ⟨n, rfl⟩ := hl e (List.mem_cons_self ..)
        simp [rep, ih (fun e he => hl e (List.mem_cons_of_mem _ he))]
    rw [rep_node, hm es (fun e he => (hes.elem he).2)]
    exact .new hes
  | moveOwn hy => rw [mrep_set]; exact .moveOwn (mrep_st hy)
  | fold hy => rw [mrep_set]; exact .fold (mrep_st hy)
  | copy hy => exact .copy (mrep_st hy)
  | dup hy => exact .dup (mrep_st hy)
  | borrowOwn hy =>
    rw [← lendOf_rep]
    exact .borrowOwn (mrep_st (k := k) (q := q) hy)
  | borrowBor hy => exact .borrowBor (mrep_st hy)
  | @lent c y z v w hy hz =>
    have := EvalR.lent (k := c) (mrep_st (k := k) (q := q) hy) (mrep_st (k := k) (q := q) hz)
    cases c <;> simpa [rep] using this
  | @«at» y i t c d n es hn hv hi =>
    have hv' := vecOf_rep (k := k) (q := q) hv fun bl hx hb hs => hr (.atB hx hb hs)
    have := EvalR.«at» (by simpa using hn) hv' (eval_rep hi fun h => hr (.atI h))
    simpa [lendOf_rep] using this
  | view hv =>
    have hv' := vecOf_rep (k := k) (q := q) hv fun bl hx hb hs => hr (.viewB hx hb hs)
    have := EvalR.view hv'
    simpa [rep] using this
  | @sat y i t d o0 l n c es hn hy hi hl hd hD =>
    have hD' := DataAt.rep (k := k) (q := q) hD fun bl hb hs => hr (.satB hy hb hs)
    have := EvalR.sat (by simpa using hn) (mrep_st hy) (eval_rep hi fun h => hr (.satI h)) hl hd hD'
    simpa [lendOf_rep] using this
  | @pop y t c d es e hy hc hd =>
    have hy' := mrep_st (k := k) (q := q) hy
    rw [rep_node, List.map_append] at hy'
    have := EvalR.pop hy' hc hd
    rw [mrep_set]
    simpa [owns_rep, slotRep, rep_node] using this
  | @remove y i t c d n es hn hy hc hd hi =>
    have hy' := mrep_st (k := k) (q := q) hy
    rw [rep_node] at hy'
    have := EvalR.remove (by simpa using hn) hy' hc hd (eval_rep hi fun h => hr (.removeI h))
    rw [mrep_set]
    simpa [owns_rep, slotRep, rep_node, map_eraseIdx] using this
  | @splitOff y i t c d n es hy haC haD hi =>
    have hy' := mrep_st (k := k) (q := q) hy
    rw [rep_node] at hy'
    have := EvalR.splitOff hy' haC haD (eval_rep hi fun h => hr (.splitOffI h))
    rw [mrep_set]
    simpa [mrep, owns_rep, slotRep, rep_node, List.map_take, List.map_drop] using this
  | pair h1 h2 => exact .pair (TakeVal.rep h1) (TakeVal.rep h2)
  | fst hy =>
    have := EvalR.fst (mrep_st (k := k) (q := q) hy)
    simpa [lendOf_rep, rep] using this
  | snd hy =>
    have := EvalR.snd (mrep_st (k := k) (q := q) hy)
    simpa [lendOf_rep, rep] using this
  | field hy hp hx =>
    have := EvalR.field (mrep_st (k := k) (q := q) hy) hp (fieldAt_rep hx)
    simpa [lendOf_rep] using this
  | inl h1 => exact .inl (TakeVal.rep h1)
  | inr h1 => exact .inr (TakeVal.rep h1)
  | getl hy =>
    have := EvalR.getl (mrep_st (k := k) (q := q) hy)
    simpa [lendOf_rep, rep] using this
  | getr hy =>
    have := EvalR.getr (mrep_st (k := k) (q := q) hy)
    simpa [lendOf_rep, rep] using this
  | takel hy =>
    have := EvalR.takel (mrep_st (k := k) (q := q) hy)
    rw [mrep_set]
    simpa [owns_rep, rep, slotRep] using this
  | taker hy =>
    have := EvalR.taker (mrep_st (k := k) (q := q) hy)
    rw [mrep_set]
    simpa [owns_rep, rep, slotRep] using this
  | takeS hy =>
    have := EvalR.takeS (mrep_st (k := k) (q := q) hy)
    rw [mrep_set]
    simpa [owns_rep, rep, slotRep] using this
  | take hy =>
    have hy' := mrep_st (k := k) (q := q) hy
    rw [rep_node] at hy'
    have := EvalR.take hy'
    rw [rep_node, mrep_set]
    exact this
  | pack h1 => exact .pack (TakeVal.rep h1)
  | @arcNew t y v1 m2 h1 hn =>
    have hb := TakeVal.blk h1
    have hne : m2.nid ≠ k := (hb ▸ hf).fresh hn
    have hn' : (mrep k q m2).blk (mrep k q m2).nid = none := by simp [mrep, hn]
    have := EvalR.arcNew (t := t) (TakeVal.rep h1) hn'
    rw [mrep_nid_blk, blkRep_ne hne, rep_arc_ne hne]
    exact this
  | @lockNew t y v1 m2 h1 hn hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hne : m2.nid ≠ k := (hb ▸ hf).fresh hn
    have hn' : (mrep k q m2).blk (mrep k q m2).nid = none := by simp [mrep, hn]
    have hk : ¬ Reached (· ∈ [v1]) m2.blk k := fun h => hr (.lockNew hy (hb ▸ h))
    have hs' := (sendCheck_rep (q := q) (hb ▸ hq) hk).mpr hs
    have := EvalR.lockNew (t := t) (TakeVal.rep h1) hn' hs'
    rw [mrep_nid_blk, blkRep_ne hne]
    exact this
  | @cellNew t y v1 m2 h1 hn hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hne : m2.nid ≠ k := (hb ▸ hf).fresh hn
    have hn' : (mrep k q m2).blk (mrep k q m2).nid = none := by simp [mrep, hn]
    have hk : ¬ Reached (· ∈ [v1]) m2.blk k := fun h => hr (.cellNew hy (hb ▸ h))
    have hs' := (sendCheck_rep (q := q) (hb ▸ hq) hk).mpr hs
    have := EvalR.cellNew (t := t) (TakeVal.rep h1) hn' hs'
    rw [mrep_nid_blk, blkRep_ne hne]
    exact this
  | @slit bs hn =>
    have hne : m.nid + 2 ≠ k := hf.fresh hn
    have hn' : (mrep k q m).blk ((mrep k q m).nid + 2) = none := by simp [mrep, hn]
    have := EvalR.slit (bs := bs) hn'
    rw [mrep_anb, blkRep_ne hne]
    simp only [Option.map_some, rep_node, List.map_map]
    exact this
  | arcClone ha =>
    have ha' := mrep_st (k := k) (q := q) ha
    obtain ⟨p', hp'⟩ := rep_arc_eq (k := k) (q := q) (j := _) (p := _)
    rw [hp'] at ha' ⊢
    exact .arcClone ha'
  | @arcGet a o1 j p bl ha hb =>
    have hjk : j ≠ k := by rintro rfl; exact hr (.arcGet ha)
    have ha' := mrep_st (k := k) (q := q) ha
    rw [rep_arc_ne hjk] at ha'
    have := EvalR.arcGet ha' (blkMap_some hb)
    rw [blkRep_rd hjk, lendOf_rep] at this
    exact this
  | lockClone ha => exact .lockClone (mrep_st ha)
  | cellClone ha hoc => exact .cellClone (mrep_st ha) (ownedCell_rep.mpr hoc)
  | @atomic op a e1 e2 o1 j n n1 n2 w ha hb h1 h2 hnv =>
    have hb' := blkMap_lock (q := q) hf hb
    have := EvalR.atomic (w := w) (op := op) (mrep_st (k := k) (q := q) ha) hb'
      (eval_rep h1 fun h => hr (.atomicL h)) (eval_rep h2 fun h => hr (.atomicR h))
      (fun h => hnv ((hasView_rep hf.notView).mp h))
    rw [mrep_lock hf ⟨_, hb⟩]
    exact this
  | @chanSend a y o1 j t u c d es v1 m2 ha h1 hb hc hd hnv hs =>
    have hb0 := TakeVal.blk h1
    obtain ⟨o2, hy⟩ := TakeVal.slot h1
    have hf2 : Frozen k m2.blk := hb0 ▸ hf
    have hk : ¬ Reached (· ∈ [v1]) m2.blk k := fun h => hr (.chanSend hy (hb0 ▸ h))
    have hs' := (sendCheck_rep (q := q) (hb0 ▸ hq) hk).mpr hs
    have hb' := blkMap_lock (q := q) hf2 hb
    simp only [Option.map_some, rep, repL_eq] at hb'
    have := EvalR.chanSend (mrep_st (k := k) (q := q) ha) (TakeVal.rep h1) hb' hc hd
      (fun h => hnv ((hasView_rep (q := q) hf2.notView).mp h)) hs'
    rw [mrep_lock hf2 ⟨_, hb⟩]
    simpa [rep, repL_eq, List.map_append] using this
  | @chanSendClosed a y o1 j t s0 q0 f v1 m2 ha h1 hb ht hn hs =>
    have hb0 := TakeVal.blk h1
    obtain ⟨o2, hy⟩ := TakeVal.slot h1
    have hf2 : Frozen k m2.blk := hb0 ▸ hf
    have hk : ¬ Reached (· ∈ [v1]) m2.blk k := fun h => hr (.chanSend hy (hb0 ▸ h))
    have hs' := (sendCheck_rep (q := q) (hb0 ▸ hq) hk).mpr hs
    have hb' := blkMap_lock (q := q) hf2 hb
    simp only [Option.map_some, rep] at hb'
    have hne : m2.nid ≠ k := hf2.fresh hn
    have hn' : (mrep k q m2).blk (mrep k q m2).nid = none := by simp [mrep, hn]
    have := EvalR.chanSendClosed (mrep_st (k := k) (q := q) ha) (TakeVal.rep h1) hb' ht hn' hs'
    rw [mrep_nid_blk, blkRep_ne hne]
    exact this
  | @chanRecv w a o1 j t u c d f v1 es ha hb hc hd hnv hrc =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some, rep, repL_eq, List.map_cons] at hb'
    have := EvalR.chanRecv (w := w) (mrep_st (k := k) (q := q) ha) hb' hc hd
      (fun h => hnv ((hasView_rep hf.notView).mp h)) (recvCheck_rep.mpr hrc)
    rw [mrep_lock hf ⟨_, hb⟩]
    simpa [rep, repL_eq] using this
  | chanRecvNone ha hb hc hw =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some, rep, repL_eq, List.map_nil] at hb'
    exact .chanRecvNone (mrep_st ha) hb' hc hw
  | chanClose ha hb hnv =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some, rep] at hb'
    have := EvalR.chanClose (mrep_st (k := k) (q := q) ha) hb' (fun h => hnv ((hasView_rep hf.notView).mp h))
    rw [mrep_lock hf ⟨_, hb⟩]
    simpa [rep] using this
  | @rwRead a o1 j t p ha hb hn =>
    have hne : m.nid ≠ k := hf.fresh hn
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some] at hb'
    have hn' : (mrep k q m).blk (mrep k q m).nid = none := by simp [mrep, hn]
    have := EvalR.rwRead (mrep_st (k := k) (q := q) ha) hb' hn'
    rw [mrep_nid_blk, blkRep_ne hne, rep_arc_ne hne]
    simp only [rep] at this ⊢
    exact this
  | @rwTryRead a o1 j t p ha hb hn =>
    have hne : m.nid ≠ k := hf.fresh hn
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some] at hb'
    have hn' : (mrep k q m).blk (mrep k q m).nid = none := by simp [mrep, hn]
    have := EvalR.rwTryRead (mrep_st (k := k) (q := q) ha) hb' hn'
    rw [mrep_nid_blk, blkRep_ne hne]
    simp only [rep, hne, ite_false] at this ⊢
    exact this
  | rwTryReadNone ha hb => exact .rwTryReadNone (mrep_st ha) (blkMap_lock hf hb)
  | rwTryWrite ha hb hnv =>
    exact .rwTryWrite (mrep_st ha) (blkMap_lock hf hb) (fun h => hnv ((hasView_rep hf.notView).mp h))
  | rwTryWriteNone ha hw =>
    refine .rwTryWriteNone (mrep_st ha) ?_
    rcases hw with ⟨t, hb⟩ | hv
    · exact .inl ⟨t, blkMap_lock hf hb⟩
    · exact .inr ((hasView_rep hf.notView).mpr hv)
  | glob hg hfit =>
    have hng := fun h => hr (RBTouch.glob hg h)
    exact .glob (by simp [mrep, hg]) (globFits_rep hf hfit hng)
  | @lockTake a o1 j t v1 ha hb hnv =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some] at hb'
    have := EvalR.lockTake (mrep_st (k := k) (q := q) ha) hb' (fun h => hnv ((hasView_rep hf.notView).mp h))
    have he : mrep k q { m with blk := upd m.blk j (some ⟨t, .lock, none⟩), taken := upd m.taken j true } =
        { mrep k q m with blk := upd (mrep k q m).blk j (some ⟨t, .lock, none⟩), taken := upd m.taken j true } := by
      have := mrep_lock (k := k) (q := q) (m := m) hf (j := j) (t := t) (o := none) ⟨_, hb⟩
      simp only [Option.map_none] at this
      simp only [mrep] at this ⊢
      injection this with h1 h2 h3 h4 h5 h6 h7
      congr
    rw [he]
    rw [owns_rep] at this
    exact this
  | @lockRestore a y o1 j t v1 m2 ha h1 hb ht hs =>
    have hb0 := TakeVal.blk h1
    obtain ⟨o2, hy⟩ := TakeVal.slot h1
    have hf2 : Frozen k m2.blk := hb0 ▸ hf
    have hk : ¬ Reached (· ∈ [v1]) m2.blk k := fun h => hr (.lockRestore hy (hb0 ▸ h))
    have hs' := (sendCheck_rep (q := q) (hb0 ▸ hq) hk).mpr hs
    have hb' := blkMap_lock (q := q) hf2 hb
    simp only [Option.map_none] at hb'
    have := EvalR.lockRestore (mrep_st (k := k) (q := q) ha) (TakeVal.rep h1) hb' ht hs'
    rw [mrep_lock hf2 ⟨_, hb⟩]
    exact this

/-- ... and **one that panics** panics on the changed store too. -/
theorem EvalR.rep_panic {m : Mem} {r : Rhs} (h : EvalR m r .panic) {k : Nat} {q : Val}
    (hf : Frozen k m.blk) (hq : KeepsIds k q m.blk) (hr : ¬ RBTouch m r k) :
    EvalR (mrep k q m) r .panic := by
  cases h with
  | atOOB hv hi hle =>
    exact .atOOB (vecOf_rep hv fun bl hx hb hs => hr (.atB hx hb hs)) (eval_rep hi fun h => hr (.atI h))
      (by simpa using hle)
  | satOOB hy hi hle => exact .satOOB (mrep_st hy) (eval_rep hi fun h => hr (.satI h)) hle
  | popEmpty hy =>
    have := mrep_st (k := k) (q := q) hy
    rw [rep_node] at this
    exact .popEmpty this
  | removeOOB hy hi hle =>
    have := mrep_st (k := k) (q := q) hy
    rw [rep_node] at this
    exact .removeOOB this (eval_rep hi fun h => hr (.removeI h)) (by simpa using hle)
  | getlP hy => exact .getlP (mrep_st hy)
  | getrP hy => exact .getrP (mrep_st hy)
  | takelP hy => exact .takelP (mrep_st hy)
  | takerP hy => exact .takerP (mrep_st hy)
  | takeSP hy => exact .takeSP (mrep_st hy)
  | lockNewFail h1 hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hk := fun h => hr (RBTouch.lockNew hy (hb ▸ h))
    exact .lockNewFail (TakeVal.rep h1) fun h => hs ((sendCheck_rep (hb ▸ hq) hk).mp h)
  | cellNewFail h1 hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hk := fun h => hr (RBTouch.cellNew hy (hb ▸ h))
    exact .cellNewFail (TakeVal.rep h1) fun h => hs ((sendCheck_rep (hb ▸ hq) hk).mp h)
  | chanSendFail h1 hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hk := fun h => hr (RBTouch.chanSend hy (hb ▸ h))
    exact .chanSendFail (TakeVal.rep h1) fun h => hs ((sendCheck_rep (hb ▸ hq) hk).mp h)
  | lockRestoreFail h1 hs =>
    have hb := TakeVal.blk h1
    obtain ⟨o1, hy⟩ := TakeVal.slot h1
    have hk := fun h => hr (RBTouch.lockRestore hy (hb ▸ h))
    exact .lockRestoreFail (TakeVal.rep h1) fun h => hs ((sendCheck_rep (hb ▸ hq) hk).mp h)
  | chanRecvFail ha hb hrc =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some, rep, repL_eq, List.map_cons] at hb'
    exact .chanRecvFail (mrep_st ha) hb' fun h => hrc (recvCheck_rep.mp h)
  | lockRestoreP ha hb =>
    exact .lockRestoreP (mrep_st ha) (blkMap_lock hf hb)
  | lockRestoreHeld ha hb ht =>
    exact .lockRestoreHeld (mrep_st ha) (blkMap_lock hf hb) ht
  | globP hn =>
    refine .globP ?_
    rintro ⟨v, hg, hfit⟩
    simp only [mrep, Option.map_eq_some_iff] at hg
    obtain ⟨v0, hg0, rfl⟩ := hg
    have hng : ¬ GhostIn k v0 := fun h => hr (.glob hg0 h)
    rw [rep_of_not_ghost v0 hng] at hfit
    exact hn ⟨v0, hg0, globFits_rep_inv hfit hng⟩

/-! ### The step's other parts on the changed store -/

mutual
theorem Frees.rep {a a' : Nat → Bool} {T : Val} (h : Frees a T a') {k : Nat} {q : Val} :
    Frees a (A3.rep k q T) a' := by
  match h with
  | .int => exact .int
  | .view => exact .view
  | .arc => obtain ⟨p', hp⟩ := rep_arc_eq (k := k) (q := q) (j := _) (p := _); rw [hp]; exact .arc
  | .lk => exact .lk
  | .cell => exact .cell
  | .node hc hd hl => rw [rep_node]; exact .node hc hd (FreesL.rep hl)
  | .pair h1 h2 => exact .pair (Frees.rep h1) (Frees.rep h2)
  | .inl h1 => exact .inl (Frees.rep h1)
  | .inr h1 => exact .inr (Frees.rep h1)
  | .pkg h1 => exact .pkg (Frees.rep h1)
theorem FreesL.rep {a a' : Nat → Bool} {es : List Val} (h : FreesL a es a') {k : Nat} {q : Val} :
    FreesL a (es.map (A3.rep k q)) a' := by
  match h with
  | .nil => exact .nil
  | .cons h1 h2 => exact .cons (Frees.rep h1) (FreesL.rep h2)
end

theorem DropSlot.rep {a a' : Nat → Bool} {sl : Slot} (h : DropSlot a sl a') {k : Nat} {q : Val} :
    DropSlot a (slotRep k q sl) a' := by
  cases h with
  | owned hf => exact .owned (Frees.rep hf)
  | moved => exact .moved
  | borrowed => exact .borrowed

theorem lendSlot_rep {k : Nat} {q : Val} {sl : Slot} {v : Val} (h : lendSlot sl = some v) :
    lendSlot (slotRep k q sl) = some (rep k q v) := by
  rcases sl with ⟨o, w⟩
  cases o <;> cases w <;> simp_all [lendSlot, slotRep, lendOf_rep]

theorem BindParams.rep {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') {k : Nat} {q : Val} :
    BindParams (mrep k q m) ps as base i (mrep k q m') := by
  induction h with
  | nil => exact .nil
  | inp ha hl _ ih =>
    rw [mrep_set] at ih
    exact .inp (by simp [mrep, ha]) (lendSlot_rep hl) ih
  | sink ha _ ih =>
    rw [mrep_set, mrep_set] at ih
    exact .sink (mrep_st ha) ih
  | inout _ ih => exact .inout ih

theorem envMem_rep {k : Nat} {q : Val} {m : Mem} {env : Val} :
    mrep k q (envMem m env) = envMem (mrep k q m) (rep k q env) := by
  simp only [envMem]
  rw [show mrep k q { m.set m.nv ⟨false, some (lendOf env)⟩ with nv := m.nv + 1 } =
      { mrep k q (m.set m.nv ⟨false, some (lendOf env)⟩) with nv := m.nv + 1 } from rfl, mrep_set]
  simp [slotRep, lendOf_rep, mrep]

theorem handMem_rep {k : Nat} {q : Val} {m : Mem} {c x : Var} {env : Val} {o : Bool} :
    mrep k q (handMem m c x env o) = handMem (mrep k q m) c x (rep k q env) o := by
  simp only [handMem]
  rw [show ∀ M : Mem, mrep k q { M with nv := m.nv + 2 } = { mrep k q M with nv := m.nv + 2 } from fun _ => rfl,
    mrep_set, mrep_set, mrep_set]
  rfl

theorem Repl.rep {n n' T T' : Val} (h : Repl n n' T T') {k : Nat} {q : Val} :
    Repl (A3.rep k q n) (A3.rep k q n') (A3.rep k q T) (A3.rep k q T') := by
  induction h with
  | here => exact .here
  | elem _ ih =>
    rw [rep_node, rep_node, List.map_append, List.map_append, List.map_cons, List.map_cons]
    exact .elem ih
  | fst _ ih => exact .fst ih
  | snd _ ih => exact .snd ih
  | inl _ ih => exact .inl ih
  | inr _ ih => exact .inr ih
  | pkg _ ih => exact .pkg ih

theorem NodeOf.rep {m : Mem} {x o : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeOf m x o T t c d es) {k : Nat} {q : Val} :
    NodeOf (mrep k q m) x o (A3.rep k q T) t c d (es.map (A3.rep k q)) := by
  obtain ⟨hc, hd, ho, hx⟩ := h
  refine ⟨hc, hd, mrep_st ho, ?_⟩
  rcases hx with ⟨rfl, rfl⟩ | ⟨hx, hs⟩
  · exact .inl ⟨rfl, rep_node⟩
  · refine .inr ⟨mrep_st hx, ?_⟩
    have := sub_rep (k := k) (q := q) hs
    rwa [rep_node] at this

theorem checkedOut_rep {k : Nat} {q : Val} {m : Mem} (hf : Frozen k m.blk) {j : Nat} {t : Ty} :
    CheckedOut (mrep k q m) j t ↔ CheckedOut m j t := by
  unfold CheckedOut
  constructor
  · rintro ⟨hb, ht⟩
    refine ⟨?_, ht⟩
    obtain ⟨bl, hb0, he⟩ := blkMap_inv hb
    obtain ⟨ty, kind, pay⟩ := bl
    have hk := congrArg Blk.kind he; have hty := congrArg Blk.ty he; have hp := congrArg Blk.pay he
    rw [blkRep_kind] at hk; rw [blkRep_ty] at hty
    simp only at hk hty
    subst hk hty
    have hne := hf.ne hb0 ⟨nofun, nofun⟩
    rw [blkRep_ne hne] at hp
    simp only at hp
    cases pay with
    | none => exact hb0
    | some _ => cases hp
  · rintro ⟨hb, ht⟩
    exact ⟨blkMap_lock hf hb, ht⟩

/-! ### The give-back's checks -/

theorem ArcIn.ghost {τ : Ty} {T : Val} {u : Ty} {j : Nat} {p : Option Val} (h : ArcIn τ T u j p) {k : Nat}
    (hg : ¬ GhostIn k T) : (∀ p0, p = some p0 → j ≠ k ∧ ¬ GhostIn k p0) := by
  induction h with
  | here =>
    intro p0 he; cases he
    exact ⟨by rintro rfl; exact hg .here, fun h => hg (.inArc h)⟩
  | lk | cell => intro p0 he; cases he
  | child he _ ih => exact ih fun h => hg (.node he h)
  | fst _ ih => exact ih fun h => hg (.fst h)
  | snd _ ih => exact ih fun h => hg (.snd h)
  | inl _ ih => exact ih fun h => hg (.inl h)
  | inr _ ih => exact ih fun h => hg (.inr h)
  | pkg _ _ ih => exact ih fun h => hg (.pkg h)
  | dtor _ ih => exact ih hg
  | mus _ ih => mu_ih; exact ih hg
  | mup _ ih => mu_ih; exact ih hg
  | rguard =>
    intro p0 he; cases he
    exact ⟨by rintro rfl; exact hg .here, fun h => hg (.inArc h)⟩

theorem shareFits_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hf : Frozen k B) {j : Nat} {u : Ty}
    {p : Option Val} (hp : ∀ p0, p = some p0 → j ≠ k ∧ ¬ GhostIn k p0) :
    ShareFits (blkMap k q B j) u p ↔ ShareFits (B j) u p := by
  cases p with
  | some p0 =>
    obtain ⟨hj, hg⟩ := hp p0 rfl
    exact arcBlk_rep hj hg
  | none =>
    unfold ShareFits
    constructor
    · rintro ⟨o, hb⟩
      obtain ⟨bl, hb0, he⟩ := blkMap_inv hb
      obtain ⟨ty, kind, pay⟩ := bl
      have hk := congrArg Blk.kind he; have hty := congrArg Blk.ty he
      rw [blkRep_kind] at hk; rw [blkRep_ty] at hty
      simp only at hk hty
      subst hk hty
      exact ⟨pay, hb0⟩
    · rintro ⟨o, hb⟩
      exact ⟨_, blkMap_lock hf hb⟩

theorem sharesIn_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hf : Frozen k B) {τ : Ty} {T : Val}
    (hg : ¬ GhostIn k T) : SharesIn (blkMap k q B) τ T ↔ SharesIn B τ T := by
  unfold SharesIn
  constructor
  · intro h u j p hin
    exact (shareFits_rep hf (ArcIn.ghost hin hg)).mp (h u j p hin)
  · intro h u j p hin
    exact (shareFits_rep hf (ArcIn.ghost hin hg)).mpr (h u j p hin)

/-- What a lock scope's binding can give back, in the changed store: the
    same, when it holds no share of the changed block. -/
theorem giveable_rep {k : Nat} {q : Val} {B : Nat → Option Blk} (hf : Frozen k B) {t : Ty} {sl : Slot}
    (hg : ∀ v, sl.val = some v → ¬ GhostIn k v) :
    Giveable (blkMap k q B) t (slotRep k q sl) ↔ Giveable B t sl := by
  rcases sl with ⟨o, w⟩
  cases o <;> cases w with
  | none => simp [slotRep, Giveable]
  | some v =>
    have hv := hg v rfl
    have hr : rep k q v = v := rep_of_not_ghost v hv
    simp only [slotRep, Option.map_some, hr]
    first
    | (unfold Giveable; exact and_congr_right' (sharesIn_rep hf hv))
    | (cases v <;> simp [Giveable])

theorem giveCheck_rep {k : Nat} {q : Val} {m : Mem} (hq : KeepsIds k q m.blk) {x : Var} {sl : Slot}
    (hr : ∀ v, sl.val = some v → ¬ Reached (· ∈ [v]) m.blk k) :
    GiveCheck (mrep k q m) x (slotRep k q sl) ↔ GiveCheck m x sl := by
  rcases sl with ⟨o, w⟩
  unfold GiveCheck
  cases w with
  | none => simp [slotRep]
  | some v =>
    simp only [slotRep, Option.map_some, Option.some.injEq, forall_eq']
    rw [← mrep_remove]
    exact sendCheck_rep (vs := [v]) hq (hr v rfl)

theorem Frozen.keep {k : Nat} {B B' : Nat → Option Blk} (hf : Frozen k B) (h : BlkLe B B') : B' k = B k := by
  obtain ⟨bl, hb, hk⟩ := hf
  obtain ⟨bl', hb', hkeep⟩ := h k bl hb
  have : bl' = bl := hkeep.2.2 (by rcases hk with hk | hk <;> rw [hk] <;> nofun)
    (by rcases hk with hk | hk <;> rw [hk] <;> nofun)
  rw [hb', hb, this]

theorem Frozen.le {k : Nat} {B B' : Nat → Option Blk} (hf : Frozen k B) (h : BlkLe B B') : Frozen k B' := by
  unfold Frozen; rw [hf.keep h]; exact hf

theorem KeepsIds.le {k : Nat} {q : Val} {B B' : Nat → Option Blk} (hq : KeepsIds k q B) (hf : Frozen k B)
    (h : BlkLe B B') : KeepsIds k q B' := by
  unfold KeepsIds; rw [hf.keep h]; exact hq

/-! ### What a step reads of the frozen payloads -/

/-- The blocks whose frozen payload the next step of `s` may read: a
    conservative footprint (`Step.rep`: a block outside it may change, the
    step is still one; a block in it need not be read on every path). -/
inductive BTouch (P : Prog) (m : Mem) : Stmt → Nat → Prop
  | seq {a b : Stmt} {k : Nat} : BTouch P m a k → BTouch P m (.seq a b) k
  | letv {x : Var} {r : Rhs} {s : Stmt} {k : Nat} : RBTouch m r k → BTouch P m (.letv x r s) k
  | letd {x : Var} {f : Nat} {r : Rhs} {s : Stmt} {k : Nat} : RBTouch m r k → BTouch P m (.letd x f r s) k
  | assign {x : Var} {r : Rhs} {k : Nat} : RBTouch m r k → BTouch P m (.assign x r) k
  | ite {c : Expr} {a b : Stmt} {k : Nat} : EBReads m c k → BTouch P m (.ite c a b) k
  | insertI {x y : Var} {i : Expr} {k : Nat} : EBReads m i k → BTouch P m (.insert x i y) k
  | withElemI {v x : Var} {i : Expr} {s : Stmt} {k : Nat} : EBReads m i k → BTouch P m (.withElem v i x s) k
  | takeBI {x y : Var} {i : Expr} {s : Stmt} {k : Nat} : EBReads m i k → BTouch P m (.takeB x i y s) k
  | editI {b : Bool} {x : Var} {i : Expr} {k : Nat} : EBReads m i k → BTouch P m (.edit b x (.trunc i)) k
  | editSetI {b : Bool} {x y : Var} {i : Expr} {k : Nat} : EBReads m i k → BTouch P m (.edit b x (.set i y)) k
  | scope {x : Var} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.scope x s) k
  | scopeD {x : Var} {f : Nat} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.scopeD x f s) k
  | rbind {p : Var} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.rbind p s) k
  | frozen {z io : List Var} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.frozen z io s) k
  | catchR {x : Var} {m0 : Mem} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.catchR x m0 s) k
  | block {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.block s) k
  | give {v x : Var} {n : Nat} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.give v n x s) k
  | scopeL {j : Nat} {t : Ty} {x : Var} {s : Stmt} {k : Nat} : BTouch P m s k → BTouch P m (.scopeL j t x s) k
  /-- A lock scope's end checks what its binding gives back: its shares'
      payloads (`Giveable`) and what it reaches (the crossing check). -/
  | giveBack {j : Nat} {t : Ty} {x : Var} {o : Bool} {v : Val} {k : Nat} :
      m.st x = some ⟨o, some v⟩ → (GhostIn k v ∨ Reached (· ∈ [v]) m.blk k) →
      BTouch P m (.scopeL j t x .skip) k
  | giveBackUnwind {j : Nat} {t : Ty} {x : Var} {s : Stmt} {m1 : Mem} {o : Bool} {v : Val} {k : Nat} :
      Step P m s (.panic m1) → m1.st x = some ⟨o, some v⟩ → (GhostIn k v ∨ Reached (· ∈ [v]) m1.blk k) →
      BTouch P m (.scopeL j t x s) k

/-- Two statements equal but for the stores their `recover` frames
    remember: one the change of the other's. -/
inductive RepStmt (k : Nat) (q : Val) : Stmt → Stmt → Prop
  | refl (s : Stmt) : RepStmt k q s s
  | seq {a a' : Stmt} (b : Stmt) : RepStmt k q a a' → RepStmt k q (.seq a b) (.seq a' b)
  | scope (x : Var) {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.scope x s) (.scope x s')
  | scopeD (x : Var) (f : Nat) {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.scopeD x f s) (.scopeD x f s')
  | rbind (p : Var) {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.rbind p s) (.rbind p s')
  | frozen (z io : List Var) {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.frozen z io s) (.frozen z io s')
  | scopeL (j : Nat) (t : Ty) (x : Var) {s s' : Stmt} :
      RepStmt k q s s' → RepStmt k q (.scopeL j t x s) (.scopeL j t x s')
  | catchR (x : Var) (m0 : Mem) {s s' : Stmt} :
      RepStmt k q s s' → RepStmt k q (.catchR x m0 s) (.catchR x (mrep k q m0) s')
  | catchIn (x : Var) (m0 : Mem) {s s' : Stmt} :
      RepStmt k q s s' → RepStmt k q (.catchR x m0 s) (.catchR x m0 s')
  | block {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.block s) (.block s')
  | give {v x : Var} {n : Nat} {s s' : Stmt} : RepStmt k q s s' → RepStmt k q (.give v n x s) (.give v n x s')

/-- `r1` is the step `r` on the changed store: the same outcome, the store
    changed, the statement the same but for what its frames remember. -/
def RepRes (k : Nat) (q : Val) : Res → Res → Prop
  | .ok m s, .ok m1 s1 => m1 = mrep k q m ∧ RepStmt k q s s1
  | .panic m, .panic m1 => m1 = mrep k q m
  | _, _ => False

theorem RepRes.ok_inv {k : Nat} {q : Val} {m : Mem} {s : Stmt} {r1 : Res} (h : RepRes k q (.ok m s) r1) :
    ∃ s1, r1 = .ok (mrep k q m) s1 ∧ RepStmt k q s s1 := by
  cases r1 with
  | ok m1 s1 => obtain ⟨rfl, hg⟩ := h; exact ⟨s1, rfl, hg⟩
  | panic _ => exact (h : False).elim

theorem RepRes.panic_inv {k : Nat} {q : Val} {m : Mem} {r1 : Res} (h : RepRes k q (.panic m) r1) :
    r1 = .panic (mrep k q m) := by
  cases r1 with
  | ok _ _ => exact (h : False).elim
  | panic m1 => exact congrArg Res.panic h

/-- What the binding `x` gives back holds no share of `k`, and reaches
    nothing of `k`. -/
def GiveFree (k : Nat) (m : Mem) (x : Var) : Prop :=
  ∀ o v, m.st x = some ⟨o, some v⟩ → ¬ GhostIn k v ∧ ¬ Reached (· ∈ [v]) m.blk k

theorem release_rep {m m' : Mem} {j : Nat} {t : Ty} {x : Var} (h : Release m j t x m') {k : Nat} {q : Val}
    (hf : Frozen k m.blk) (hq : KeepsIds k q m.blk) (hg : GiveFree k m x) :
    Release (mrep k q m) j t x (mrep k q m') := by
  have hg1 : ∀ sl, m.st x = some sl → ∀ v, sl.val = some v → ¬ GhostIn k v := by
    rintro ⟨o, w⟩ hx v hv; cases hv; exact (hg o v hx).1
  have hg2 : ∀ sl, m.st x = some sl → ∀ v, sl.val = some v → ¬ Reached (· ∈ [v]) m.blk k := by
    rintro ⟨o, w⟩ hx v hv; cases hv; exact (hg o v hx).2
  cases h with
  | @put o v hx hgv hco hgc =>
    have hv : rep k q v = v := rep_of_not_ghost v (hg o v hx).1
    have hx' := mrep_st (k := k) (q := q) hx
    rw [hv] at hx'
    have hgv' := (giveable_rep (q := q) hf (hg1 _ hx)).mpr hgv
    have hgc' := (giveCheck_rep (q := q) hq (hg2 _ hx)).mpr hgc
    simp only [slotRep, Option.map_some, hv] at hgv' hgc'
    have := Release.put hx' hgv' ((checkedOut_rep hf).mpr hco) hgc'
    rw [mrep_remove, mrep_lock hf ⟨_, hco.1⟩]
    simpa [hv] using this
  | @drop sl a' hn himp hx hd =>
    rw [mrep_remove]
    refine .drop (sl := slotRep k q sl) ?_ ?_ (by simp [mrep, hx]) (DropSlot.rep hd)
    · rcases hn with h | h | h
      · exact .inl fun h' => h ((checkedOut_rep hf).mp h')
      · exact .inr (.inl fun h' => h ((giveable_rep hf (hg1 _ hx)).mp h'))
      · exact .inr (.inr fun h' => h ((giveCheck_rep hq (hg2 _ hx)).mp h'))
    · intro hco n f u ht
      exact (giveCheck_rep hq (hg2 _ hx)).mpr (himp ((checkedOut_rep hf).mp hco) n f u ht)

theorem waits_rep {k : Nat} {q : Val} {m : Mem} (hf : Frozen k m.blk) {s : Stmt} (h : Waits m s) :
    Waits (mrep k q m) s := by
  have hv := fun j => hasView_rep (q := q) (j := j) hf.notView
  cases s with
  | withLock a x b =>
    obtain ⟨j, t, hl, hb⟩ := h
    refine ⟨j, t, lockAt_rep.mpr hl, ?_⟩
    rcases hb with hb | hb
    · exact .inl (blkMap_lock hf hb)
    · exact .inr ((hv _).mpr hb)
  | letv x r b | assign x r | letd x f r b =>
    cases r <;> simp only [Waits, RBlocked] at h ⊢
    all_goals first
      | (obtain ⟨o, j, ha, hb⟩ := h
         refine ⟨o, j, mrep_st ha, ?_⟩
         rcases hb with hb | hb
         · exact .inl (blkMap_lock hf hb)
         · exact .inr ((hv _).mpr hb))
      | (obtain ⟨o, j, t, ha, hb⟩ := h
         refine ⟨o, j, t, mrep_st ha, ?_⟩
         first
         | exact blkMap_lock hf hb
         | (rcases hb with hb | hb
            · exact .inl (blkMap_lock hf hb)
            · exact .inr ((hv _).mpr hb))
         | (rcases hb with hb | ⟨hw, u, c, d, hb⟩ | hb
            · exact .inl (blkMap_lock hf hb)
            · refine .inr (.inl ⟨hw, u, c, d, ?_⟩)
              have := blkMap_lock (q := q) hf hb
              simp only [Option.map_some, rep, repL_eq, List.map_nil] at this
              exact this
            · exact .inr (.inr ((hv _).mpr hb))))
  | _ => exact h

theorem mrep_lock_taken {k : Nat} {q : Val} {m : Mem} (hf : Frozen k m.blk) {j : Nat} {t : Ty} {o : Option Val}
    {tk : Nat → Bool} (hj : ∃ o0, m.blk j = some ⟨t, .lock, o0⟩) :
    mrep k q { m with blk := upd m.blk j (some ⟨t, .lock, o⟩), taken := tk } =
      { mrep k q m with blk := upd (mrep k q m).blk j (some ⟨t, .lock, o.map (rep k q)⟩), taken := tk } := by
  have := mrep_lock (k := k) (q := q) (m := m) hf (j := j) (t := t) (o := o) hj
  simp only [mrep] at this ⊢
  injection this with h1 h2 h3 h4 h5 h6 h7
  congr

theorem mrep_reap {k : Nat} {q : Val} {m : Mem} {x : Var} {sl : Slot} {n j : Nat} {bl : Blk} :
    mrep k q { m.set x sl with nv := n, blk := upd m.blk j (some bl) } =
      { (mrep k q m).set x (slotRep k q sl) with nv := n, blk := upd (mrep k q m).blk j (some (blkRep k q j bl)) } := by
  simp only [mrep, Mem.set]
  congr 1
  · funext i; by_cases hi : i = x
    · subst hi; simp [upd]
    · simp [upd, hi]
  · funext i; by_cases hi : i = j
    · subst hi; simp [upd]
    · simp [upd, hi]

/-! ### A step -/

/-- **A step reads a frozen payload only where `BTouch` says** (AGORA-1077,
    item 2b).  Change block `k`'s payload, an `arc` block's or a literal's
    text, to any `q` that owns the addresses it owned, and every share of
    `k` to carry `q`: if the step's block footprint does not hold `k`, it is
    still a step on the changed store, to the same outcome, with the store
    changed the same way. -/
theorem Step.rep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) {k : Nat} {q : Val}
    (hf : Frozen k m.blk) (hq : KeepsIds k q m.blk) (hB : ¬ BTouch P m s k) :
    ∃ r1, Step P (mrep k q m) s r1 ∧ RepRes k q r r1 := by
  induction h with
  | seqSkip => exact ⟨_, .seqSkip, rfl, .refl _⟩
  | seqL _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.seq h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .seqL h1, rfl, .seq _ hg⟩
  | seqP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.seq h)
    obtain rfl := RepRes.panic_inv hd
    exact ⟨_, .seqP h1, rfl⟩
  | letv hx he =>
    refine ⟨_, .letv (by simp [mrep, hx]) (EvalR.rep_ok he hf hq fun h => hB (.letv h)), ?_, .refl _⟩
    rw [mrep_set]; rfl
  | letvP he => exact ⟨_, .letvP (EvalR.rep_panic he hf hq fun h => hB (.letv h)), rfl⟩
  | letvU hx =>
    refine ⟨_, .letvU (by simp [mrep, hx]), ?_, .refl _⟩
    rw [mrep_set]; rfl
  | @letcall m' x f args s fn hP hx hbp =>
    refine ⟨_, .letcall hP (by simp [mrep, hx]) (BindParams.rep hbp), ?_, .refl _⟩
    change _ = { mrep k q ((m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩) with
      nv := m.nv + fn.nvars }
    rw [mrep_set, mrep_set]
    rfl
  | scopeSkip hx hd =>
    refine ⟨_, .scopeSkip (show (mrep k q m).st _ = some (slotRep k q _) by simp [mrep, hx])
      (DropSlot.rep hd), ?_, .refl _⟩
    rw [mrep_remove]; rfl
  | scopeIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scope h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .scopeIn h1, rfl, .scope _ hg⟩
  | scopeP hs hx hd ih =>
    obtain ⟨r1, h1, hd1⟩ := ih fun h => hB (.scope h)
    obtain rfl := RepRes.panic_inv hd1
    refine ⟨_, .scopeP h1 (show (mrep k q _).st _ = some (slotRep k q _) by simp [mrep, hx])
      (DropSlot.rep hd), ?_⟩
    show _ = mrep k q _
    rw [mrep_remove]; rfl
  | @rbindSkip p w hp =>
    refine ⟨_, .rbindSkip (w := w.map (A3.rep k q)) (by simp [mrep, hp, slotRep]), ?_, .refl _⟩
    rw [mrep_remove]
  | rbindIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.rbind h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .rbindIn h1, rfl, .rbind _ hg⟩
  | @rbindP m1 p s w hs hp ih =>
    obtain ⟨r1, h1, hd1⟩ := ih fun h => hB (.rbind h)
    obtain rfl := RepRes.panic_inv hd1
    refine ⟨_, .rbindP (w := w.map (A3.rep k q)) h1 (by simp [mrep, hp, slotRep]), ?_⟩
    show _ = mrep k q _
    rw [mrep_remove]
  | frozenSkip => exact ⟨_, .frozenSkip, rfl, .refl _⟩
  | frozenIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.frozen h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .frozenIn h1, rfl, .frozen _ _ hg⟩
  | frozenP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.frozen h)
    obtain rfl := RepRes.panic_inv hd
    exact ⟨_, .frozenP h1, rfl⟩
  | assign hx he hx1 hd =>
    refine ⟨_, .assign (by simpa [mrep] using hx) (EvalR.rep_ok he hf hq fun h => hB (.assign h))
      (show (mrep k q _).st _ = some (slotRep k q _) by simp [mrep, hx1]) (DropSlot.rep hd), ?_, .refl _⟩
    rw [mrep_set]; rfl
  | assignP he => exact ⟨_, .assignP (EvalR.rep_panic he hf hq fun h => hB (.assign h)), rfl⟩
  | iteT hc hn => exact ⟨_, .iteT (eval_rep hc fun h => hB (.ite h)) hn, rfl, .refl _⟩
  | iteF hc => exact ⟨_, .iteF (eval_rep hc fun h => hB (.ite h)), rfl, .refl _⟩
  | «while» => exact ⟨_, .while, rfl, .refl _⟩
  | blockSkip => exact ⟨_, .blockSkip, rfl, .refl _⟩
  | blockExit he => exact ⟨_, .blockExit he, rfl, .refl _⟩
  | loop => exact ⟨_, .loop, rfl, .refl _⟩
  | giveSkip => exact ⟨_, .giveSkip, rfl, .refl _⟩
  | blockIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.block h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .blockIn h1, rfl, .block hg⟩
  | blockP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.block h)
    obtain rfl := RepRes.panic_inv hd
    exact ⟨_, .blockP h1, rfl⟩
  | giveIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.give h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .giveIn h1, rfl, .give hg⟩
  | giveP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.give h)
    obtain rfl := RepRes.panic_inv hd
    exact ⟨_, .giveP h1, rfl⟩
  | catchIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.catchR h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .catchIn h1, rfl, .catchIn _ _ hg⟩
  | catchSkip => exact ⟨_, .catchSkip, rfl, .refl _⟩
  | catchP _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.catchR h)
    obtain rfl := RepRes.panic_inv hd
    refine ⟨_, .catchP h1 (by simpa [mrep] using hx), ?_, .refl _⟩
    show _ = mrep k q _
    rw [mrep_set]; rfl
  | scopeDIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeD h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .scopeDIn h1, rfl, .scopeD _ _ hg⟩
  | scopeLIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeL h)
    obtain ⟨s1, rfl, hg⟩ := RepRes.ok_inv hd
    exact ⟨_, .scopeLIn h1, rfl, .scopeL _ _ _ hg⟩
  | panic => exact ⟨_, .panic, rfl⟩
  | waitPanic hw => exact ⟨_, .waitPanic (waits_rep hf hw), rfl⟩
  | letd hx he =>
    refine ⟨_, .letd (by simp [mrep, hx]) (EvalR.rep_ok he hf hq fun h => hB (.letd h)), ?_, .refl _⟩
    rw [mrep_set]; rfl
  | letdP he => exact ⟨_, .letdP (EvalR.rep_panic he hf hq fun h => hB (.letd h)), rfl⟩
  | scopeDEnd hx hn =>
    have hx' := mrep_st (k := k) (q := q) hx
    exact ⟨_, .scopeDEnd hx' (by rw [isNode_rep]; exact hn), rfl, .refl _⟩
  | scopeDMoved hx =>
    refine ⟨_, .scopeDMoved (mrep_st_none hx), ?_, .refl _⟩
    rw [mrep_remove]
  | scopeDDrain hx =>
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node, List.map_cons] at hx'
    exact ⟨_, .scopeDDrain hx', rfl, .refl _⟩
  | scopeDEmpty hx =>
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node, List.map_nil] at hx'
    exact ⟨_, .scopeDEmpty hx', rfl, .refl _⟩
  | scopeDP _ hx hn ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeD h)
    obtain rfl := RepRes.panic_inv hd
    exact ⟨_, .scopeDP h1 (mrep_st hx) (by rw [isNode_rep]; exact hn), rfl, .refl _⟩
  | scopeDPDrain _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeD h)
    obtain rfl := RepRes.panic_inv hd
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node] at hx'
    exact ⟨_, .scopeDPDrain h1 hx', rfl, .refl _⟩
  | scopeDPMoved _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeD h)
    obtain rfl := RepRes.panic_inv hd
    refine ⟨_, .scopeDPMoved h1 (mrep_st_none hx), ?_⟩
    show _ = mrep k q _
    rw [mrep_remove]
  | free hx hfr =>
    have hx' := mrep_st (k := k) (q := q) hx
    refine ⟨_, .free hx' (Frees.rep hfr), ?_, .refl _⟩
    rw [mrep_set]; rfl
  | unpair hy hx hz hxz =>
    have hy' : (mrep k q m).st _ = some ⟨true, some (.pair (A3.rep k q _) (A3.rep k q _))⟩ := mrep_st hy
    refine ⟨_, .unpair hy' (by simp [mrep, hx]) (by simp [mrep, hz]) hxz, ?_, .refl _⟩
    rw [mrep_set, mrep_set, mrep_set]
    simp only [slotRep, Option.map_some, owns_rep, Option.map_none]
  | @push m1 x y v t c d es ht hx hc hd =>
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node] at hx'
    refine ⟨_, .push (TakeVal.rep ht) hx' hc hd, ?_, .refl _⟩
    rw [mrep_set]
    simp [slotRep, rep_node, List.map_append]
  | @pushRealloc m1 x y v t c d es ht hx hc hd =>
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node] at hx'
    refine ⟨_, .pushRealloc (TakeVal.rep ht) hx' hc hd, ?_, .refl _⟩
    rw [mrep_set]
    simp [slotRep, rep_node, List.map_append]
    rfl
  | @editPush m1 b x y o v T T' t c d es ht hn hr =>
    have hr' := Repl.rep (k := k) (q := q) hr
    rw [rep_node, rep_node, List.map_append] at hr'
    refine ⟨_, .editPush (TakeVal.rep ht) (NodeOf.rep hn) hr', ?_, .refl _⟩
    rw [mrep_set]; rfl
  | @editPushRealloc m1 b x y o v T T' t c d es ht hn hr =>
    have hr' := Repl.rep (k := k) (q := q) hr
    rw [rep_node, rep_node, List.map_append] at hr'
    refine ⟨_, .editPushRealloc (TakeVal.rep ht) (NodeOf.rep hn) hr', ?_, .refl _⟩
    rw [mrep_set]; rfl
  | @editTrunc b x o i n T T' t c d es a' he hn hfr hr =>
    have hr' := Repl.rep (k := k) (q := q) hr
    rw [rep_node, rep_node, List.map_take] at hr'
    have hfr' := FreesL.rep (k := k) (q := q) hfr
    rw [List.map_drop] at hfr'
    refine ⟨_, .editTrunc (eval_rep he fun h => hB (.editI h)) (NodeOf.rep hn) hfr' hr', ?_, .refl _⟩
    rw [mrep_set]; rfl
  | @editSet m1 b x y o i n v T T' t c d es a' hlt he ht hn hfr hr =>
    have hr' := Repl.rep (k := k) (q := q) hr
    rw [rep_node, rep_node, List.map_set] at hr'
    have hfr' := Frees.rep (k := k) (q := q) hfr
    have hlt' : n < (es.map (A3.rep k q)).length := by simpa using hlt
    rw [show A3.rep k q es[n] = (es.map (A3.rep k q))[n] by simp] at hfr'
    refine ⟨_, .editSet hlt' (eval_rep he fun h => hB (.editSetI h)) (TakeVal.rep ht) (NodeOf.rep hn) hfr' hr', ?_,
      .refl _⟩
    rw [mrep_set]; rfl
  | editSetOOB he ht hn hle hfr =>
    exact ⟨_, .editSetOOB (eval_rep he fun h => hB (.editSetI h)) (TakeVal.rep ht) (NodeOf.rep hn)
      (by simpa using hle) (Frees.rep hfr), rfl, .refl _⟩
  | @insert m1 x y i n v t c d es he ht hx hc hd =>
    have hx' := mrep_st (k := k) (q := q) hx
    rw [rep_node] at hx'
    refine ⟨_, .insert (eval_rep he fun h => hB (.insertI h)) (TakeVal.rep ht) hx' hc hd, ?_, .refl _⟩
    rw [mrep_set]
    simp [slotRep, rep_node, List.map_append, List.map_take, List.map_drop]
  | @withElem v x i s t c d n es hn hv hc hd hi hx =>
    have hv' := mrep_st (k := k) (q := q) hv
    rw [rep_node] at hv'
    refine ⟨_, .withElem (by simpa using hn) hv' hc hd (eval_rep hi fun h => hB (.withElemI h))
      (by simp [mrep, hx]), ?_, .refl _⟩
    rw [mrep_set, mrep_set]
    simp [slotRep, rep_node, List.map_append, List.map_take, List.map_drop, owns_rep]
  | withElemOOB hv hc hi hle =>
    have hv' := mrep_st (k := k) (q := q) hv
    rw [rep_node] at hv'
    exact ⟨_, .withElemOOB hv' hc (eval_rep hi fun h => hB (.withElemI h)) (by simpa using hle), rfl⟩
  | @takeB x y o i s n T T' t c d es hlt he hn hy hr =>
    have hr' := Repl.rep (k := k) (q := q) hr
    rw [rep_node, rep_node, ← map_eraseIdx] at hr'
    refine ⟨_, .takeB (by simpa using hlt) (eval_rep he fun h => hB (.takeBI h)) (NodeOf.rep hn)
      (by simp [mrep, hy]) hr', ?_, .refl _⟩
    rw [mrep_set, mrep_set]
    simp [slotRep, owns_rep]
  | takeBOOB he hn hle =>
    exact ⟨_, .takeBOOB (eval_rep he fun h => hB (.takeBI h)) (NodeOf.rep hn) (by simpa using hle), rfl⟩
  | @letrec x f s fn hP hps hx =>
    refine ⟨_, .letrec hP hps (by simp [mrep, hx]), ?_, ?_⟩
    · change _ = { mrep k q ((m.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩) with
        nv := m.nv + fn.nvars }
      rw [mrep_set, mrep_set]; rfl
    · show RepStmt k q (recStmt fn m.nv x (m.set x ⟨fn.resOwn, none⟩) s)
        (recStmt fn m.nv x ((mrep k q m).set x ⟨fn.resOwn, none⟩) s)
      have : (mrep k q m).set x ⟨fn.resOwn, none⟩ = mrep k q (m.set x ⟨fn.resOwn, none⟩) := by rw [mrep_set]; rfl
      rw [this]
      exact .scope _ (.seq _ (.catchR _ _ (.refl _)))
  | @callc m1 x c j σ zs kk o fs te ms env cs f fn hc hj hP hx hbp =>
    have hc' : (mrep k q m).st c = some ⟨o, some (.pkg fs te ms (A3.rep k q env) cs)⟩ := mrep_st hc
    have hbp' := BindParams.rep (k := k) (q := q) hbp
    rw [envMem_rep] at hbp'
    refine ⟨_, .callc hc' hj hP (by simp [mrep, hx]) hbp', ?_, .refl _⟩
    change _ = { mrep k q ((m1.set x ⟨fn.resOwn, none⟩).set (m.nv + 1 + fn.params.length) ⟨fn.resOwn, none⟩) with
      nv := m.nv + 1 + fn.nvars }
    rw [mrep_set, mrep_set]; rfl
  | callcE hc hj hP hx hps =>
    have hc' : (mrep k q m).st _ = some ⟨true, some (.pkg _ _ _ (A3.rep k q _) [])⟩ := mrep_st hc
    refine ⟨_, .callcE hc' hj hP (by simp [mrep, hx]) hps, ?_, .refl _⟩
    rw [handMem_rep]
  | callcD hc hj hP hx hps =>
    have hc' : (mrep k q m).st _ = some ⟨true, some (.pkg _ _ _ (A3.rep k q _) [])⟩ := mrep_st hc
    refine ⟨_, .callcD hc' hj hP (by simp [mrep, hx]) hps, ?_, .refl _⟩
    rw [handMem_rep]
  | @withLock a x s j t v hl hb hx hnv =>
    have hb' := blkMap_lock (q := q) hf hb
    simp only [Option.map_some] at hb'
    refine ⟨_, .withLock (lockAt_rep.mpr hl) hb' (by simp [mrep, hx])
      (fun h => hnv ((hasView_rep hf.notView).mp h)), ?_, .refl _⟩
    rw [mrep_set, mrep_lock_taken hf ⟨_, hb⟩]
    simp only [slotRep, Option.map_some, Option.map_none, owns_rep]
    rfl
  | @reap s j n f u p hs hk hc =>
    have hne : j ≠ k := hf.ne hk ⟨nofun, nofun⟩
    have hk' : (mrep k q m).blk j = some ⟨Ty.nest n (.dtor f u), .dead, some (A3.rep k q p)⟩ := by
      rw [mrep_blk_eq, blkMap_some hk, blkRep_ne hne]; rfl
    refine ⟨_, .reap hs hk' fun c h => hc c (sub_cell_rep.mp h), ?_, .refl _⟩
    rw [mrep_reap, blkRep_ne hne]
    rfl
  | @scopeLSkip m' j t x hrl hgc =>
    have hg : GiveFree k m x := fun o v hx =>
      ⟨fun h => hB (.giveBack hx (.inl h)), fun h => hB (.giveBack hx (.inr h))⟩
    refine ⟨_, .scopeLSkip (release_rep hrl hf hq hg) ?_, rfl, .refl _⟩
    intro sl hx
    obtain ⟨sl0, hx0, rfl⟩ : ∃ sl0, m.st x = some sl0 ∧ sl = slotRep k q sl0 := by
      simp only [mrep, Option.map_eq_some_iff] at hx
      obtain ⟨sl0, h0, rfl⟩ := hx
      exact ⟨sl0, h0, rfl⟩
    refine (giveCheck_rep hq ?_).mpr (hgc sl0 hx0)
    intro v hv
    rcases sl0 with ⟨o, w⟩; cases hv
    exact fun h => hB (.giveBack hx0 (.inr h))
  | @scopeLFail j t x sl hx hng =>
    refine ⟨_, .scopeLFail (sl := slotRep k q sl) (by simp [mrep, hx]) ?_, rfl, .refl _⟩
    intro h
    refine hng ((giveCheck_rep hq ?_).mp h)
    intro v hv
    rcases sl with ⟨o, w⟩; cases hv
    exact fun h => hB (.giveBack hx (.inr h))
  | @scopeLP m1 m2 j t x s hs hrl ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeL h)
    obtain rfl := RepRes.panic_inv hd
    have hle := Step.blk hs
    have hg : GiveFree k m1 x := fun o v hx =>
      ⟨fun h => hB (.giveBackUnwind hs hx (.inl h)), fun h => hB (.giveBackUnwind hs hx (.inr h))⟩
    exact ⟨_, .scopeLP h1 (release_rep hrl (hf.le hle) (hq.le hf hle) hg), rfl⟩
  | @scopeLPD m1 j t x s sl n f u hs hco ht hx hng ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun h => hB (.scopeL h)
    obtain rfl := RepRes.panic_inv hd
    have hle := Step.blk hs
    refine ⟨_, .scopeLPD (sl := slotRep k q sl) h1 ((checkedOut_rep (hf.le hle)).mpr hco) ht
      (by simp [mrep, hx]) ?_, rfl, .refl _⟩
    intro h
    refine hng ((giveCheck_rep (hq.le hf hle) ?_).mp h)
    intro v hv
    rcases sl with ⟨o, w⟩; cases hv
    exact fun h => hB (.giveBackUnwind hs hx (.inr h))

end A3
