module

public import A3.Thread
public import A3.Owned

@[expose] public section

/-! A3.0 — what a thread's next step touches is its own.

Every address `Touch` names is in a tree one of the thread's owned slots
holds, or (A3.1) in a live block's payload that one of its values reaches:
the rules read it off `VecOf`, `NodeAt`, `DataAt`, owned slots and shares,
which search the thread's own trees and the payloads its handles and shares
point into.  A `sat` through a view finds its buffer only through the view's
address; there the typing says the view is live, and a live view is into
one of the thread's own buffers or a payload (`ViewAt`).  Every write is to
an owned tree.  So two threads touch one address only if it is in both
their trees, which the configuration invariant rules out, or if it is a
payload address, which both only read. -/

namespace A3
open A2

theorem OwnedId.st_eq {m m' : Mem} {i : Nat} (h : OwnedId m i) (hst : m'.st = m.st) : OwnedId m' i := by
  obtain ⟨x, t, hx, hi⟩ := h
  exact ⟨x, t, by unfold OwnedAt at *; rw [hst]; exact hx, hi⟩

/-- A3.1: a payload address the store's slots reach: it lies in the payload
    of a block one of the thread's values refers to, through the blocks. -/
def PaySeen (m : Mem) (i : Nat) : Prop :=
  ∃ k bl, m.blk k = some bl ∧ i ∈ bl.rd.ids ∧ Reached m.vals m.blk k

/-- What a thread may read: an address of its own trees, or one of a payload
    its values reach. -/
def Seen (m : Mem) (i : Nat) : Prop := OwnedId m i ∨ PaySeen m i

theorem Seen.of_st {m m1 : Mem} {i : Nat} (h : Seen m1 i) (hst : m1.st = m.st) (hb : m1.blk = m.blk) :
    Seen m i := by
  have hv : m1.vals = m.vals := by funext v; simp only [Mem.vals, hst]
  rcases h with h | ⟨k, bl, hk, hi, hr⟩
  · exact .inl (h.st_eq hst.symm)
  · rw [hv, hb] at hr; rw [hb] at hk; exact .inr ⟨k, bl, hk, hi, hr⟩

theorem nodeAt_of_st {m m1 : Mem} {c : Nat} {n : Val} (h : NodeAt m c n) (hst : m1.st = m.st)
    (hb : m1.blk = m.blk) : NodeAt m1 c n := by
  unfold NodeAt; rw [hst, hb]; exact h

/-- AGORA-1158: what lies where counted shares keep it, the thread may read:
    the sweep keeps it from its values. -/
theorem seen_of_sloc {m : Mem} {n : Val} (h : SLoc m n) : ∀ i ∈ n.ids, Seen m i := by
  rcases SLoc.keptAt (R := m.vals) (fun _ h => h) h with ⟨x, T, hx, hs⟩ | ⟨k, bl, hk, hs, hr⟩
  · exact fun i hi => .inl ⟨x, T, hx, hs.ids i hi⟩
  · exact fun i hi => .inr ⟨k, bl, hk, hs.ids i hi, hr⟩

/-- AGORA-1158: a live borrowed binding's value is valid through roots
    counted shares keep. -/
theorem bor_live {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {w : Val} (hv : m.st y = some ⟨false, some w⟩) :
    ValOK m E.ty w E.path E.held ∧ (E.ty ≠ .int → ∀ dep ∈ E.path ++ E.held, RootSK m dep.root) := by
  -- (A slot that does not own is a lend's, `.dyn` or not.)
  obtain ⟨sl, hsl, _, hso, _, hb⟩ := hi.slot y E hy
  rw [hv] at hsl; cases hsl
  have hos : E.mode.ownSlot = false := SlotOK.ownSlot_false hso rfl
  obtain ⟨w', hw', hok⟩ := hb rfl hl
  cases hw'
  refine ⟨hok, fun hnint dep hd => ?_⟩
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  obtain ⟨Ed, hEd, hrd⟩ := hi.wf.live y E hy hl (Or.inl hnint) dep.root hdv
  exact hi.rootSK dep.root hEd hrd

/-- A node found through a live borrowed handle lies where counted shares
    keep it: where its dependency lands. -/
theorem href_seen {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {c : Nat} (hv : m.st y = some ⟨false, some (.href c)⟩) {n : Val}
    (hn : NodeAt m c n) : ∀ i ∈ n.ids, Seen m i := by
  obtain ⟨hok, hdeps⟩ := bor_live hi hy hl hv
  have hnint : E.ty ≠ .int := fun h => by
    rw [h] at hok; obtain ⟨_, h⟩ := valOK_int.mp hok; cases h
  obtain ⟨dep, hd, t, H, d', es', hla, _⟩ := (hok.leaf (Sub.refl _)).1 c rfl
  have heq := nodeAt_unique hi.heap hn (hla.inMem.nodeAt rfl)
  subst heq
  exact seen_of_sloc (hla.sloc (hdeps hnint dep hd))

/-- A live borrowed view's buffer is one the thread may read: where its
    dependency lands, or (AGORA-980) a static literal's text, which the
    view itself reaches. -/
theorem view_seen {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {d o l : Nat} (hv : m.st y = some ⟨false, some (.view d o l)⟩) : Seen m d := by
  obtain ⟨hok, hdeps⟩ := bor_live hi hy hl hv
  have hnint : E.ty ≠ .int := fun h => by
    rw [h] at hok; obtain ⟨_, h⟩ := valOK_int.mp hok; cases h
  rcases (hok.leaf (Sub.refl _)).2.1 d o l rfl with ⟨dep, hd, t, c, es, _, hla, _⟩ |
      ⟨t, _, k, bl, c, es, hk, hst, hs, _⟩
  · exact seen_of_sloc (hla.sloc (hdeps hnint dep hd)) d (by simp [Val.ids])
  · exact .inr ⟨k, bl, hk, hs.ids d (by simp [Val.ids]),
      .root ⟨y, _, hv, Slot.Root.view _ _ _ _⟩ (Or.inr ⟨bl, hk, hst, d, o, l, Sub.refl _, hs.ids d (by simp [Val.ids])⟩)⟩

/-- A live share's block is reached. -/
theorem arc_reached {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {o : Bool} {k : Nat} {p : Val} (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    Reached m.vals m.blk k := by
  have hs : ShareIn k (.arc k p) := Or.inl ⟨some p, Sub.refl _⟩
  cases o
  · exact (hi.borrow_sreached ha hl hv hs).reached (fun _ h => h)
  · exact (SReached.root hv hs).reached (fun _ h => h)

/-- What a step reads through a binding its typing holds live, it may read
    (`m1`, where the typing holds, has `m`'s bindings and blocks). -/
theorem vecOf_seen {m m1 : Mem} {Γ : Ctx} (hst : m1.st = m.st) (hb : m1.blk = m.blk) (hi : MInv m1 Γ)
    {x : Var} {E : Entry} (hx : Γ x = some E) (hl : E.live = true) {t : Ty} {c d : Nat} {es : List Val}
    (h : VecOf m x t c d es) : Seen m c ∧ Seen m d := by
  obtain ⟨_, _, h | ⟨hx', hn⟩⟩ := h
  · exact ⟨.inl ⟨x, _, h, by simp [Val.ids]⟩, .inl ⟨x, _, h, by simp [Val.ids]⟩⟩
  · have hs := href_seen hi hx hl (by rw [hst]; exact hx') (nodeAt_of_st hn hst hb)
    exact ⟨(hs c (by simp [Val.ids])).of_st hst hb, (hs d (by simp [Val.ids])).of_st hst hb⟩

theorem eReads_seen {m m1 : Mem} {Γ : Ctx} (hst : m1.st = m.st) (hb : m1.blk = m.blk) (hi : MInv m1 Γ)
    {e : Expr} (he : ExprT Γ e) {i : Nat} (h : EReads m e i) : Seen m i := by
  induction h with
  | len hv => cases he with | len hx hl _ => exact (vecOf_seen hst hb hi hx hl hv).1
  | lenD hv => cases he with | len hx hl _ => exact (vecOf_seen hst hb hi hx hl hv).2
  | addL _ ih => cases he with | add ha _ => exact ih ha
  | addR _ ih => cases he with | add _ hb' => exact ih hb'
  | ltL _ ih => cases he with | lt ha _ => exact ih ha
  | ltR _ ih => cases he with | lt _ hb' => exact ih hb'
  | dec _ ih => cases he with | dec ha => exact ih ha

/-- A panicking step only unbinds: every slot it leaves was there before. -/
theorem Step.panic_st {P : Prog} {m m1 : Mem} {s : Stmt} (h : Step P m s (.panic m1)) :
    ∀ v sl, m1.st v = some sl → m.st v = some sl := by
  generalize hr : Res.panic m1 = r at h
  induction h generalizing m1 with
  | seqP _ ih => cases hr; exact ih rfl
  | letvP _ => cases hr; exact fun _ _ h => h
  | scopeP _ _ _ ih =>
    cases hr
    intro v sl hv
    simp only [Mem.remove, upd] at hv
    split at hv
    · cases hv
    · exact ih rfl v sl hv
  | rbindP _ _ ih =>
    cases hr
    intro v sl hv
    simp only [Mem.remove, upd] at hv
    split at hv
    · cases hv
    · exact ih rfl v sl hv
  | frozenP _ ih | blockP _ ih | giveP _ ih => cases hr; exact ih rfl
  | assignP _ => cases hr; exact fun _ _ h => h
  | panic => cases hr; exact fun _ _ h => h
  | waitPanic _ => cases hr; exact fun _ _ h => h
  | letdP _ => cases hr; exact fun _ _ h => h
  | withElemOOB _ _ _ _ | takeBOOB _ _ _ => cases hr; exact fun _ _ h => h
  | scopeDPMoved _ _ ih =>
    cases hr
    intro v sl hv
    simp only [Mem.remove, upd] at hv
    split at hv
    · cases hv
    · exact ih rfl v sl hv
  | scopeLP _ hrl ih =>
    cases hr
    intro v sl hv
    rw [hrl.st] at hv
    simp only [upd] at hv
    split at hv
    · cases hv
    · exact ih rfl v sl hv
  | _ => cases hr

/-! ### Typing at the touched statement -/

/-- The statement is typed in a context the store agrees with. -/
def TypedAt (P : Prog) (m : Mem) (s : Stmt) : Prop := ∃ ξ Γ F Δ, StmtT P ξ Γ F s Δ ∧ MInv m Γ

theorem TypedAt.of_threadOK {P : Prog} {m : Mem} {s : Stmt} (h : ThreadOK P m s) : TypedAt P m s := by
  obtain ⟨Γ, F, Δ, ht, hi, _⟩ := h
  exact ⟨.none, Γ, F, Δ, ht, hi.toMInv⟩

theorem TypedAt.seq {P : Prog} {m : Mem} {a b : Stmt} (h : TypedAt P m (.seq a b)) : TypedAt P m a := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.seq a b = s at ht
  induction ht with
  | seq _ ha _ _ _ => cases hs; exact ⟨_, _, _, _, ha, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.scope {P : Prog} {m : Mem} {x : Var} {s : Stmt} (h : TypedAt P m (.scope x s)) :
    TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.scope x s = s0 at ht
  induction ht with
  | scope _ _ hb _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.rbind {P : Prog} {m : Mem} {p : Var} {s : Stmt} (h : TypedAt P m (.rbind p s)) :
    TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.rbind p s = s0 at ht
  induction ht with
  | rbind _ _ _ _ _ hb _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.frozen {P : Prog} {m : Mem} {z io : List Var} {s : Stmt} (h : TypedAt P m (.frozen z io s)) :
    TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.frozen z io s = s0 at ht
  induction ht with
  | frozen hb _ _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.catchR {P : Prog} {m : Mem} {x : Var} {m0 : Mem} {s : Stmt}
    (h : TypedAt P m (.catchR x m0 s)) : TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.catchR x m0 s = s0 at ht
  induction ht with
  | catchR _ hb _ _ _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.scopeD {P : Prog} {m : Mem} {x : Var} {f : Nat} {s : Stmt}
    (h : TypedAt P m (.scopeD x f s)) : TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.scopeD x f s = s0 at ht
  induction ht with
  | scopeD _ _ hb _ _ _ _ _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.scopeL {P : Prog} {m : Mem} {k : Nat} {t : Ty} {x : Var} {s : Stmt}
    (h : TypedAt P m (.scopeL k t x s)) : TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.scopeL k t x s = s0 at ht
  induction ht with
  | scopeL _ _ hb _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.block {P : Prog} {m : Mem} {s : Stmt} (h : TypedAt P m (.block s)) : TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.block s = s0 at ht
  induction ht with
  | block hb _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- AGORA-1246: a statement typed at a context the whole invariant holds
    in, `A2.Inv` beside `StmtT`, where `TypedAt` keeps only the memory part.
    A closure call needs it: opening the package (`A2.open_pkg`) reads the
    invariant of the call statement. `D.RunInv` carries it. -/
def InvAt (P : Prog) (m : Mem) (s : Stmt) : Prop :=
  ∃ ξ Γ F Δ, StmtT P ξ Γ F s Δ ∧ Inv m Γ F s ∧ HZ m Γ s

theorem InvAt.typedAt {P : Prog} {m : Mem} {s : Stmt} (h : InvAt P m s) : TypedAt P m s := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, -⟩ := h
  exact ⟨ξ, Γ, F, Δ, ht, hi.toMInv⟩

theorem InvAt.catchOK {P : Prog} {m : Mem} {s : Stmt} (h : InvAt P m s) : CatchOK m s := by
  obtain ⟨_, _, _, _, _, hi, -⟩ := h
  exact hi.catchOK

-- (AGORA-1274: each of these carries `HZ` too, `preserve`'s inversions)
theorem InvAt.seq {P : Prog} {m : Mem} {a b : Stmt} (h : InvAt P m (.seq a b)) : InvAt P m a := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hz⟩ := h
  generalize hs : Stmt.seq a b = s at ht hi hz
  induction ht with
  | seq _ ha _ _ _ => cases hs; exact ⟨_, _, _, _, ha, hi.seqIn, Z, hz.seqIn⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem InvAt.scope {P : Prog} {m : Mem} {x : Var} {s : Stmt} (h : InvAt P m (.scope x s)) :
    InvAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hz⟩ := h
  generalize hs : Stmt.scope x s = s0 at ht hi hz
  induction ht with
  | scope hE _ hb _ _ =>
    cases hs
    obtain ⟨E, hx, hnrb⟩ := hE
    exact ⟨_, _, _, _, hb, hi.scopeIn hx hnrb, Z, hz.scopeIn⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem InvAt.scopeD {P : Prog} {m : Mem} {x : Var} {f : Nat} {s : Stmt}
    (h : InvAt P m (.scopeD x f s)) : InvAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hz⟩ := h
  generalize hs : Stmt.scopeD x f s = s0 at ht hi hz
  induction ht with
  | scopeD hE _ hb _ _ _ _ _ _ =>
    cases hs
    obtain ⟨E, _, hx, hown, -⟩ := hE
    exact ⟨_, _, _, _, hb, (Inv.scopeD_iff.mp hi).scopeIn hx (by rw [hown]; decide), Z, hz.scopeDIn⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem InvAt.rbind {P : Prog} {m : Mem} {p : Var} {s : Stmt} (h : InvAt P m (.rbind p s)) :
    InvAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hz⟩ := h
  generalize hs : Stmt.rbind p s = s0 at ht hi hz
  induction ht with
  | rbind hp _ _ han _ hb _ _ =>
    cases hs
    have hps : p ∉ s.spine := by
      have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
    exact ⟨_, _, _, _, hb, hi.rbindIn hp han, Z, hz.rbindIn hps⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem InvAt.frozen {P : Prog} {m : Mem} {z io : List Var} {s : Stmt}
    (h : InvAt P m (.frozen z io s)) : InvAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hzz⟩ := h
  generalize hs : Stmt.frozen z io s = s0 at ht hi hzz
  induction ht with
  | frozen hb hz _ _ => cases hs; exact ⟨_, _, _, _, hb, hi.frozenIn hz, Z, hzz.frozenIn⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hzz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem InvAt.block {P : Prog} {m : Mem} {s : Stmt} (h : InvAt P m (.block s)) : InvAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi, Z, hz⟩ := h
  generalize hs : Stmt.block s = s0 at ht hi hz
  induction ht with
  | block hb _ => cases hs; exact ⟨_, _, _, _, hb, hi.blockIn, Z, hz.blockIn⟩
  | sub hw _ _ ih => exact ih hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

theorem TypedAt.give {P : Prog} {m : Mem} {v x : Var} {n : Nat} {s : Stmt}
    (h : TypedAt P m (.give v n x s)) : TypedAt P m s := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.give v n x s = s0 at ht
  induction ht with
  | give _ hb _ _ _ _ => cases hs; exact ⟨_, _, _, _, hb, hi⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- What a typed right-hand side reads through is live: the binding it
    reads (a `Vec`, a view, a share) and its index expressions. -/
def RLive (Γ : Ctx) : Rhs → Prop
  | .expr e => ExprT Γ e
  | .at y i => (∃ E, Γ y = some E ∧ E.live = true) ∧ ExprT Γ i
  | .view y => ∃ E, Γ y = some E ∧ E.live = true
  | .sat y i => (∃ E, Γ y = some E ∧ E.live = true) ∧ ExprT Γ i
  | .remove _ i => ExprT Γ i
  | .splitOff _ i => ExprT Γ i
  | .atomic _ _ e1 e2 => ExprT Γ e1 ∧ ExprT Γ e2
  | .arcGet a => ∃ E, Γ a = some E ∧ E.live = true
  | _ => True

theorem rhsT_rLive {Γ : Ctx} {F : List Var} {r : Rhs} {E : Entry} {Γ1 : Ctx} (h : RhsT Γ F r E Γ1) :
    RLive Γ r := by
  cases h with
  | expr he => exact he
  | «at» hy hl _ hi _ => exact ⟨⟨_, hy, hl⟩, hi⟩
  | atIdx hy hl _ _ => exact ⟨⟨_, hy, hl⟩, .lit⟩
  | view hy hl _ _ _ _ => exact ⟨_, hy, hl⟩
  | sat hy hl _ hi _ => exact ⟨⟨_, hy, hl⟩, hi⟩
  | remove _ _ _ _ _ _ hi => exact hi
  | splitOff _ _ _ _ _ _ hi _ => exact hi
  | atomic _ _ _ h1 h2 => exact ⟨h1, h2⟩
  | arcGet hy hl _ _ _ => exact ⟨_, hy, hl⟩
  | _ => exact True.intro

/-- A right-hand side typed in a context the store agrees with. -/
def RTyped (m : Mem) (r : Rhs) : Prop := ∃ Γ, MInv m Γ ∧ RLive Γ r

/-- An expression typed in a context the store agrees with. -/
def ETyped (m : Mem) (e : Expr) : Prop := ∃ Γ, MInv m Γ ∧ ExprT Γ e

theorem TypedAt.letv_rhs {P : Prog} {m : Mem} {x : Var} {r : Rhs} {s : Stmt}
    (h : TypedAt P m (.letv x r s)) : RTyped m r := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.letv x r s = s0 at ht
  induction ht with
  | letv _ _ _ hr _ _ _ => cases hs; exact ⟨_, hi, rhsT_rLive hr⟩
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw _ _ _ hy hys hz hzl hzk hH hsw _ _ =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepPair (F := F) hy hys.d hz hzl hzk hH hsw
    exact ⟨_, hi, rhsT_rLive hr⟩
  | letak _ _ _ hy hys hty hpl hnc hng _ _ =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepArc hy hys hty hpl hnc hng
    exact ⟨_, hi, rhsT_rLive hr⟩
  | @letki _ Γ Δ F x y k Ey a b _ _ _ hy hys ha had haf _ _ _ =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepInj (F := F) (b := b) hy hys ha had haf
    exact ⟨_, hi, rhsT_rLive hr⟩
  | letks => cases hs; exact ⟨_, hi, by cases ‹Bool› <;> exact True.intro⟩
  | letu => cases hs; exact ⟨_, hi, True.intro⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.letd_rhs {P : Prog} {m : Mem} {x : Var} {f : Nat} {r : Rhs} {s : Stmt}
    (h : TypedAt P m (.letd x f r s)) : RTyped m r := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.letd x f r s = s0 at ht
  induction ht with
  | letd _ _ _ hr _ _ _ _ _ _ _ => cases hs; exact ⟨_, hi, rhsT_rLive hr⟩
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw _ _ _ hy hys hz hzl hzk hH hsw _ hup _ _ _ _ =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepPair (F := F) hy hys hz hzl hzk (hH.ofUp hup) hsw
    exact ⟨_, hi, rhsT_rLive hr⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.assign_rhs {P : Prog} {m : Mem} {x : Var} {r : Rhs} (h : TypedAt P m (.assign x r)) :
    RTyped m r := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.assign x r = s0 at ht
  induction ht with
  | assign _ _ _ hr _ _ _ _ => cases hs; exact ⟨_, hi, rhsT_rLive hr⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw _ _ _ _ _ _ _ _ _ hy hys hz hzl hzk hH hsw =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepPair (F := F) hy hys.d hz hzl hzk hH hsw
    exact ⟨_, hi, rhsT_rLive hr⟩
  | @assignm _ Γ F x y Ex Ey _ _ _ _ _ _ _ _ _ hy hys hH =>
    cases hs
    obtain ⟨_, hr, _⟩ := RhsT.keepVar (F := F) hy hys
    exact ⟨_, hi, rhsT_rLive hr⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.ite_c {P : Prog} {m : Mem} {c : Expr} {a b : Stmt} (h : TypedAt P m (.ite c a b)) :
    ETyped m c := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.ite c a b = s0 at ht
  induction ht with
  | ite _ _ hc _ _ => cases hs; exact ⟨_, hi, hc⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.insert_i {P : Prog} {m : Mem} {x y : Var} {i : Expr} (h : TypedAt P m (.insert x i y)) :
    ETyped m i := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.insert x i y = s0 at ht
  induction ht with
  | insert he _ _ _ => cases hs; exact ⟨_, hi, he⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.withElem_i {P : Prog} {m : Mem} {v x : Var} {i : Expr} {s : Stmt}
    (h : TypedAt P m (.withElem v i x s)) : ETyped m i := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.withElem v i x s = s0 at ht
  induction ht with
  | withElem _ _ _ _ _ he => cases hs; exact ⟨_, hi, he⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem TypedAt.takeB_i {P : Prog} {m : Mem} {x y : Var} {i : Expr} {s : Stmt}
    (h : TypedAt P m (.takeB x i y s)) : ETyped m i := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.takeB x i y s = s0 at ht
  induction ht with
  | takeB _ _ _ _ _ _ _ _ _ he => cases hs; exact ⟨_, hi, he⟩
  | takeBV _ _ _ _ _ _ _ _ _ he => cases hs; exact ⟨_, hi, he⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- The index an edit reads is typed. -/
def editIdx : Edit → Option Expr
  | .trunc i => some i
  | .set i _ => some i
  | _ => none

theorem editArg_idx {Γ : Ctx} {F : List Var} {op : Edit} {t : Ty} {D : List Dep} {Γ1 : Ctx}
    (h : EditArg Γ F op t D Γ1) {i : Expr} (hi : editIdx op = some i) : ExprT Γ i := by
  cases h with
  | push => cases hi
  | trunc he => cases hi; exact he
  | set he => cases hi; exact he

theorem TypedAt.edit_i {P : Prog} {m : Mem} {b : Bool} {x : Var} {op : Edit} {i : Expr}
    (h : TypedAt P m (.edit b x op)) (hop : editIdx op = some i) : ETyped m i := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
  generalize hs : Stmt.edit b x op = s0 at ht
  induction ht with
  | editB _ _ _ _ _ _ ha => cases hs; exact ⟨_, hi, editArg_idx ha hop⟩
  | editBV _ _ _ _ _ _ _ ha => cases hs; exact ⟨_, hi, editArg_idx ha hop⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem ETyped.seen {m m1 : Mem} {e : Expr} (h : ETyped m1 e) (hst : m1.st = m.st) (hb : m1.blk = m.blk)
    {i : Nat} (hr : EReads m e i) : Seen m i := by
  obtain ⟨Γ, hi, he⟩ := h
  exact eReads_seen hst hb hi he hr

theorem rTouch_seen {m m1 : Mem} {r : Rhs} {i : Nat} {w : Bool} (h : RTouch m r i w)
    (hst : m1.st = m.st) (hb : m1.blk = m.blk) (hr : RTyped m1 r) : OwnedId m i ∨ (w = false ∧ Seen m i) := by
  obtain ⟨Γ, hi, hl⟩ := hr
  cases h with
  | expr he => exact .inr ⟨rfl, eReads_seen hst hb hi hl he⟩
  | atC hv => obtain ⟨⟨_, hy, hy'⟩, _⟩ := hl; exact .inr ⟨rfl, (vecOf_seen hst hb hi hy hy' hv).1⟩
  | atD hv => obtain ⟨⟨_, hy, hy'⟩, _⟩ := hl; exact .inr ⟨rfl, (vecOf_seen hst hb hi hy hy' hv).2⟩
  | atI he => exact .inr ⟨rfl, eReads_seen hst hb hi hl.2 he⟩
  | view hv => obtain ⟨_, hy, hy'⟩ := hl; exact .inr ⟨rfl, (vecOf_seen hst hb hi hy hy' hv).1⟩
  | viewD hv => obtain ⟨_, hy, hy'⟩ := hl; exact .inr ⟨rfl, (vecOf_seen hst hb hi hy hy' hv).2⟩
  | atomicL he => exact .inr ⟨rfl, eReads_seen hst hb hi hl.1 he⟩
  | atomicR he => exact .inr ⟨rfl, eReads_seen hst hb hi hl.2 he⟩
  | sat hv =>
    obtain ⟨⟨_, hy, hy'⟩, _⟩ := hl
    exact .inr ⟨rfl, (view_seen hi hy hy' (by rw [hst]; exact hv)).of_st hst hb⟩
  | satI he => exact .inr ⟨rfl, eReads_seen hst hb hi hl.2 he⟩
  | popC hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | popD hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | removeC hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | removeD hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | removeI he => exact .inr ⟨rfl, eReads_seen hst hb hi hl he⟩
  | splitOffC hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | splitOffD hy => exact .inl ⟨_, _, hy, by simp [Val.ids]⟩
  | splitOffI he => exact .inr ⟨rfl, eReads_seen hst hb hi hl he⟩
  | arcGet ha hk hi' =>
    obtain ⟨_, hy, hy'⟩ := hl
    have hr := arc_reached hi hy hy' (by rw [hst]; exact ha)
    have hv : m1.vals = m.vals := by funext v; simp only [Mem.vals, hst]
    rw [hv, hb] at hr
    exact .inr ⟨rfl, .inr ⟨_, _, hk, hi', hr⟩⟩
  | chanSend hy hi => exact .inl ⟨_, _, hy, hi⟩

/-- **What a thread's next step touches is its own**: an address in one of
    its own trees, or (A3.1) a payload address its values reach, which it
    only reads.  `m` is the store the step runs on; `m1` has its bindings
    and blocks and is where the thread's typing holds (its own part of the
    address space). -/
theorem touch_seen {P : Prog} {m m1 : Mem} {s : Stmt} {i : Nat} {w : Bool}
    (h : Touch P m s i w) (hst : m1.st = m.st) (hb : m1.blk = m.blk) (hty : TypedAt P m1 s)
    (hbf : BorFree m) : OwnedId m i ∨ (w = false ∧ Seen m i) := by
  induction h with
  | seq _ ih => exact ih hty.seq
  | letv hr => exact rTouch_seen hr hst hb hty.letv_rhs
  | letd hr => exact rTouch_seen hr hst hb hty.letd_rhs
  | scopeD _ ih => exact ih hty.scopeD
  | assign hr => exact rTouch_seen hr hst hb hty.assign_rhs
  | assignDrop hx hi => exact .inl ⟨_, _, hx, hi⟩
  | assignDropped he hx hi hlt =>
    -- what the evaluated right-hand side left the binding was owned before, or is fresh
    rcases (EvalR.ownedId he hbf).2 _ (OwnedId.of_slot hx hi) with h | h
    · exact .inl h
    · omega
  | ite he => exact .inr ⟨rfl, hty.ite_c.seen hst hb he⟩
  | pushC hx => exact .inl ⟨_, _, hx, by simp [Val.ids]⟩
  | pushD hx => exact .inl ⟨_, _, hx, by simp [Val.ids]⟩
  | insertC hx => exact .inl ⟨_, _, hx, by simp [Val.ids]⟩
  | insertD hx => exact .inl ⟨_, _, hx, by simp [Val.ids]⟩
  | insertI he => exact .inr ⟨rfl, hty.insert_i.seen hst hb he⟩
  | withElemC hv => exact .inl ⟨_, _, hv, by simp [Val.ids]⟩
  | withElemD hv => exact .inl ⟨_, _, hv, by simp [Val.ids]⟩
  | withElemI he => exact .inr ⟨rfl, hty.withElem_i.seen hst hb he⟩
  | takeBC hn => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (by simp [Val.ids])⟩
  | takeBD hn => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (by simp [Val.ids])⟩
  | takeBI he => exact .inr ⟨rfl, hty.takeB_i.seen hst hb he⟩
  | free hx hi => exact .inl ⟨_, _, hx, hi⟩
  | editC hn => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (by simp [Val.ids])⟩
  | editD hn => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (by simp [Val.ids])⟩
  | editFree hn _ ha => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (ids_drop_sub ha)⟩
  | editI he => exact .inr ⟨rfl, (hty.edit_i rfl).seen hst hb he⟩
  | editSetFree hlt hn _ ha => exact .inl ⟨_, _, hn.2.2.1, hn.sub.ids _ (ids_get_sub hlt ha)⟩
  | editSetDrop _ _ _ hy ha => exact .inl ⟨_, _, hy, ha⟩
  | editSetI he => exact .inr ⟨rfl, (hty.edit_i rfl).seen hst hb he⟩
  | scope _ ih => exact ih hty.scope
  | block _ ih => exact ih hty.block
  | give _ ih => exact ih hty.give
  | scopeEnd hx hi => exact .inl ⟨_, _, hx, hi⟩
  | scopeUnwind hs hx hi => exact .inl ⟨_, _, Step.panic_st hs _ _ hx, hi⟩
  | rbind _ ih => exact ih hty.rbind
  | frozen _ ih => exact ih hty.frozen
  | catchR _ ih => exact ih hty.catchR
  | scopeL _ ih => exact ih hty.scopeL
  | scopeLEnd hx hi => exact .inl ⟨_, _, hx, hi⟩
  | scopeLUnwind hs hx hi => exact .inl ⟨_, _, Step.panic_st hs _ _ hx, hi⟩

end A3
