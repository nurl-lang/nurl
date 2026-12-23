module

public import D.RunCov

@[expose] public section

/-!
# A borrowed slot stays one (AGORA-1528)

A direct call writes the arguments at its part parameters back
(`A2.backS`): the callee's inside names such a slot of its caller outside
every frozen node's record, so the slot is not covered as one it names
nowhere is (`Step.koKeep`). It is a borrow, and stays one: no step makes a
slot that owns nothing own something, but one that leaves its scope
(`Step.borKeep`). A step writes such a slot only by an assignment, and a
typed assignment to a borrow stores one (`StmtT.assign`).
-/

namespace D.Tie

open A2 A3

/-- The slot is a borrow's: bound, and owning nothing. -/
def BorSl (a : Option A2.Slot) : Prop := ∃ v, a = some ⟨false, v⟩

theorem BorSl.not_owned {a : Option A2.Slot} {v : Option Val} (h : BorSl a) (h' : a = some ⟨true, v⟩) : False := by
  obtain ⟨w, h⟩ := h; rw [h] at h'; cases h'

/-- A borrow's slot stays one where another slot is written, or a borrow. -/
theorem borSl_set {m : Mem} {y z : Var} {sl : A2.Slot} (h : BorSl (m.st y)) (hz : y = z → sl.own = false) :
    BorSl ((m.set z sl).st y) := by
  by_cases hyz : y = z
  · obtain ⟨o, v⟩ := sl
    have := hz hyz; simp only at this; subst this
    exact ⟨v, by simp [Mem.set, hyz]⟩
  · simpa [Mem.set, upd_ne _ _ hyz] using h

theorem borSl_set_own {m : Mem} {y z : Var} {w : Option Val} {sl : A2.Slot} (h : BorSl (m.st y))
    (hz : m.st z = some ⟨true, w⟩) : BorSl ((m.set z sl).st y) :=
  borSl_set h fun e => (h.not_owned (e ▸ hz)).elim

theorem borSl_set_none {m : Mem} {y z : Var} {sl : A2.Slot} (h : BorSl (m.st y))
    (hz : m.st z = none) : BorSl ((m.set z sl).st y) :=
  borSl_set h fun e => by obtain ⟨v, hv⟩ := h; rw [e, hz] at hv; cases hv

/-- ... on the store alone, whatever else of the memory changes. -/
theorem borU {st : Var → Option A2.Slot} {y z : Var} {sl : A2.Slot} (h : BorSl (st y)) (hz : y = z → sl.own = false) :
    BorSl (A2.upd st z (some sl) y) := by
  by_cases hyz : y = z
  · obtain ⟨o, v⟩ := sl
    have := hz hyz; simp only at this; subst this
    exact ⟨v, by simp [hyz]⟩
  · rwa [upd_ne _ _ hyz]

theorem borU_own {st : Var → Option A2.Slot} {y z : Var} {w : Option Val} {sl : A2.Slot} (h : BorSl (st y))
    (hz : st z = some ⟨true, w⟩) : BorSl (A2.upd st z (some sl) y) :=
  borU h fun e => (h.not_owned (e ▸ hz)).elim

theorem borU_none {st : Var → Option A2.Slot} {y z : Var} (h : BorSl (st y)) (hz : y ≠ z) :
    BorSl (A2.upd st z none y) := by rwa [upd_ne _ _ hz]

theorem TakeVal.borSl {m m1 : Mem} {y z : Var} {v : Val} (ht : TakeVal m z v m1) (h : BorSl (m.st y)) :
    BorSl (m1.st y) := by
  cases ht with
  | own hz => exact borSl_set_own h hz
  | bor _ _ => exact h

theorem EvalR.borSl {m m1 : Mem} {y : Var} {r : Rhs} {v : Val} {o : Bool} (he : EvalR m r (.ok v o m1))
    (h : BorSl (m.st y)) : BorSl (m1.st y) := by
  cases he with
  | moveOwn hz | fold hz => exact borSl_set_own h hz
  | pair h1 h2 => exact TakeVal.borSl h2 (TakeVal.borSl h1 h)
  | _ => first
    | exact h
    | exact borSl_set_own h (by assumption)
    | exact borSl_set_own (m := { m with alloc := _, nid := _ }) h (by assumption)
    | (have hh := TakeVal.borSl ‹TakeVal m _ _ _› h; exact hh)

theorem BindParams.borSl : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → BorSl (m.st y) → BorSl (m'.st y) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ h => h
  | @inp _ _ _ _ _ _ base i _ _ _ _ _ ih => exact fun hy h => ih hy (borSl_set h fun _ => rfl)
  | @sink _ _ _ _ _ _ base i _ ha _ ih =>
    intro y hy h
    refine ih hy (borSl_set (borSl_set_own h ha) fun e => ?_)
    exact absurd hy (Nat.not_lt.mpr (e ▸ Nat.le_add_right _ _))
  | inout _ ih => exact fun hy h => ih hy h

theorem _root_.A2.ExitAt.spine_sub {s e : Stmt} {n : Nat} (h : ExitAt s n e) : ∀ v ∈ e.spine, v ∈ s.spine := by
  induction h with
  | exit => intro v hv; simp [Stmt.spine] at hv
  | seq _ ih => exact ih
  | scope _ ih | scopeD _ ih =>
    intro v hv
    simp only [Stmt.spine, List.mem_cons] at hv ⊢
    exact hv.imp_right (ih v)
  | block _ ih | give _ ih => exact ih

/-- A right-hand side typed as a borrow owns nothing. -/
theorem rhs_bor_own {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} {v : Val} {o : Bool}
    (hi : MInv m Γ) (hr : RhsT Γ F r E Γ1) (he : EvalR m r (.ok v o m1)) (hb : E.mode = .bor) : o = false := by
  -- (what an integer's or a view's value owns: nothing)
  have hown : ∀ {t : Ty} {w : Val}, WFv t w → (t = .int ∨ ∃ s, t = .slice s) → w.owns = false := by
    intro t w hw ht
    rcases ht with rfl | ⟨s, rfl⟩ <;> cases hw <;> rfl
  have hpop : ∀ {y : Var} {E : Entry} {t : Ty}, (popE y E t).mode = .bor → t = .int ∨ ∃ s, t = .slice s := by
    intro y E t h; cases t <;> simp_all [popE, intE]
  have hcomp : ∀ {E : Entry} {t : Ty}, (compE E t).mode = .bor → t = .int ∨ ∃ s, t = .slice s := by
    intro E t h; cases t <;> simp_all [compE, intE]
  have hslot : ∀ {y : Var} {E : Entry} {w : Val}, Γ y = some E → E.live = true → E.mode ≠ .dyn → E.mode.ownSlot = false →
      m.st y = some ⟨true, some w⟩ → False := by
    intro y E w hy hl hd hos h
    obtain ⟨u, hu, _⟩ := hi.bor_val hy hl hos hd
    rw [h] at hu; cases hu
  cases hr <;> cases he <;> first
    | rfl
    | cases hb
    | skip
  case copyRoot.moveOwn hy hl hm h => exact (hslot hy hl (by rw [hm]; simp) (by rw [hm]; rfl) h).elim
  case copyBor.moveOwn hy hl hm h => exact (hslot hy hl (by rw [hm]; simp) (by rw [hm]; rfl) h).elim
  case copyUp.moveOwn hy hl hm _ _ h => exact (hslot hy hl (by rw [hm]; simp) (by rw [hm]; rfl) h).elim
  case pop.pop =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (canDo.ownSlot (by assumption))
    rw [‹m.st _ = some ⟨true, some (.node _ _ _ _)⟩›] at hT; cases hT
    rw [‹Entry.ty _ = Ty.vec _›] at hw
    cases hw with
    | node hes => exact hown (hes _ (by simp)) (hpop hb)
  case remove.remove =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (canDo.ownSlot (by assumption))
    rw [‹m.st _ = some ⟨true, some (.node _ _ _ _)⟩›] at hT; cases hT
    rw [‹Entry.ty _ = Ty.vec _›] at hw
    cases hw with
    | node hes => exact hown (hes _ (List.getElem_mem _)) (hpop hb)
  case takel.takel =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (by rw [‹Entry.mode _ = Mode.own›]; rfl)
    rw [‹m.st _ = some ⟨true, some (.inl _)⟩›] at hT; cases hT
    rcases ‹Entry.ty _ = Ty.sum _ _ ∨ _› with ht | ⟨f, ht, _⟩ <;> rw [ht] at hw
    · cases hw with | inl hw => exact hown hw (hcomp hb)
    · cases hw with | dtor _ hw => cases hw with | inl hw => exact hown hw (hcomp hb)
  case taker.taker =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (by rw [‹Entry.mode _ = Mode.own›]; rfl)
    rw [‹m.st _ = some ⟨true, some (.inr _)⟩›] at hT; cases hT
    rcases ‹Entry.ty _ = Ty.sum _ _ ∨ _› with ht | ⟨f, ht, _⟩ <;> rw [ht] at hw
    · cases hw with | inr hw => exact hown hw (hcomp hb)
    · cases hw with | dtor _ hw => cases hw with | inr hw => exact hown hw (hcomp hb)
  case takeS.take =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (canDo.ownSlot (by assumption))
    rw [‹m.st _ = some ⟨true, some (.node _ _ _ _)⟩›] at hT; cases hT
    rw [‹Entry.ty _ = Ty.sum _ _›] at hw; cases hw
  case takeS.takeS =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val (by assumption) (by assumption) (canDo.ownSlot (by assumption))
    rw [‹m.st _ = some ⟨true, some (.inr _)⟩›] at hT; cases hT
    rw [‹Entry.ty _ = Ty.sum _ _›] at hw
    cases hw with | inr hw => exact hown hw (hcomp hb)
  case lockTake.lockTake =>
    obtain ⟨_, hk⟩ := hi.lk_val (by assumption) (by assumption) (by assumption) (by assumption)
    rw [‹m.blk _ = some ⟨_, .lock, some _⟩›] at hk; cases hk
    refine hown ((hi.blocks _ _ ‹m.blk _ = some ⟨_, .lock, some _⟩›).2.2.1 _ rfl).1 (.inl ?_)
    unfold lockE at hb; split at hb
    · assumption
    · cases hb

/-- A typed assignment to a borrow stores one. -/
theorem assign_borSl {P : Prog} {m m1 : Mem} {x : Var} {r : Rhs} {v : Val} {o : Bool}
    (ht : TypedAt P m (.assign x r)) (hx : BorSl (m.st x)) (hev : EvalR m r (.ok v o m1)) : o = false := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  obtain ⟨w, hx⟩ := hx
  have hbor : ∀ {Ex : Entry} {Γ : Ctx}, MInv m Γ → Γ x = some Ex → Ex.mode.ownSlot = true → False := by
    intro Ex Γ hi hEx hos
    obtain ⟨sl, hsl, -, hok⟩ := hi.slotS x Ex hEx (hi.noDyn x Ex hEx)
    rw [hx] at hsl; cases hsl
    have := hok.1; rw [hos] at this; cases this
  generalize hs : Stmt.assign x r = s0 at ht
  induction ht with
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | assign hEx _ hpair hrt =>
    cases hs
    rcases hpair with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h2⟩
    · exact (hbor hi hEx (by rw [h1]; rfl)).elim
    · exact (hbor hi hEx (by rw [h1]; rfl)).elim
    · exact rhs_bor_own hi hrt hev h2
  | assignk hEx _ hxm => cases hs; exact (hbor hi hEx (by rw [hxm]; rfl)).elim
  | assignm hEx _ hxm => cases hs; exact (hbor hi hEx (by rw [hxm]; rfl)).elim
  | _ => cases hs

/-- A call's inside runs scopes of its own bindings alone. -/
theorem callIn_spine_ge {fn : Fn} (hb : fn.body.src = true) (args : List Var) (base : Nat) (x : Var) :
    ∀ v ∈ (callIn fn args base x).spine, base ≤ v := by
  intro v hv
  rw [callIn_spine, src_spine (by rw [RSetup.src_rename]; exact hb), List.append_nil] at hv
  rcases List.mem_cons.mp hv with rfl | hv
  · exact Nat.le_add_right _ _
  · obtain ⟨k, _, _, _, rfl⟩ := mem_wrapSpine hv
    exact Nat.le_trans (Nat.le_add_right base 0) (Nat.le_add_right _ k)

/-- **A step keeps a borrow's slot a borrow's**, unless its scope ends. -/
theorem Step.borKeep {P : Prog} (hP : ProgOK P) {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    TypedAt P m s → ∀ {y : Var}, BorSl (m.st y) → y ∉ s.spine → y < m.nv →
      BorSl (r.mem.st y) ∧ ∀ m' s', r = .ok m' s' → y ∉ s'.spine := by
  -- (a binding made is none that was)
  have hne : ∀ {m : Mem} {x y : Var}, BorSl (m.st y) → m.st x = none → y ≠ x := by
    intro m x y h hx e; obtain ⟨v, hv⟩ := h; rw [e, hx] at hv; cases hv
  have hrem : ∀ {m : Mem} {x y : Var}, BorSl (m.st y) → y ≠ x → BorSl ((m.remove x).st y) := by
    intro m x y h hx; simpa [Mem.remove, upd_ne _ _ hx] using h
  have hsrc : ∀ {s : Stmt} {y : Var}, s.src = true → y ∉ s.spine := fun hs => by rw [src_spine hs]; simp
  induction h with
  | seqSkip =>
    intro ht y hy hs _
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    exact ⟨hy, fun _ _ he => by cases he; exact hsrc ht'.seq_src⟩
  | seqL _ ih =>
    intro ht y hy hs hlt
    obtain ⟨h1, h2⟩ := ih ht.seq hy hs hlt
    exact ⟨h1, fun _ _ he => by cases he; have h3 := h2 _ _ rfl; exact h3⟩
  | seqP _ ih => intro ht y hy hs hlt; exact ⟨(ih ht.seq hy hs hlt).1, fun _ _ he => by cases he⟩
  | scopeIn _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    obtain ⟨h1, h2⟩ := ih ht.scope hy hs.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hs.1, h2 _ _ rfl⟩⟩
  | scopeDIn _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    obtain ⟨h1, h2⟩ := ih ht.scopeD hy hs.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hs.1, h2 _ _ rfl⟩⟩
  | scopeLIn _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    obtain ⟨h1, h2⟩ := ih ht.scopeL hy hs.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hs.1, h2 _ _ rfl⟩⟩
  | rbindIn _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    obtain ⟨h1, h2⟩ := ih ht.rbind hy hs.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hs.1, h2 _ _ rfl⟩⟩
  | frozenIn _ ih =>
    intro ht y hy hs hlt
    obtain ⟨h1, h2⟩ := ih ht.frozen hy hs hlt
    exact ⟨h1, fun _ _ he => by cases he; have h3 := h2 _ _ rfl; exact h3⟩
  | blockIn _ ih =>
    intro ht y hy hs hlt
    obtain ⟨h1, h2⟩ := ih ht.block hy hs hlt
    exact ⟨h1, fun _ _ he => by cases he; have h3 := h2 _ _ rfl; exact h3⟩
  | giveIn _ ih =>
    intro ht y hy hs hlt
    obtain ⟨h1, h2⟩ := ih ht.give hy hs hlt
    exact ⟨h1, fun _ _ he => by cases he; have h3 := h2 _ _ rfl; exact h3⟩
  | catchIn _ ih =>
    intro ht y hy hs hlt
    obtain ⟨h1, h2⟩ := ih ht.catchR hy hs hlt
    exact ⟨h1, fun _ _ he => by cases he; have h3 := h2 _ _ rfl; exact h3⟩
  | frozenP _ ih => intro ht y hy hs hlt; exact ⟨(ih ht.frozen hy hs hlt).1, fun _ _ he => by cases he⟩
  | blockP _ ih => intro ht y hy hs hlt; exact ⟨(ih ht.block hy hs hlt).1, fun _ _ he => by cases he⟩
  | giveP _ ih => intro ht y hy hs hlt; exact ⟨(ih ht.give hy hs hlt).1, fun _ _ he => by cases he⟩
  | scopeP _ _ _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_none (ih ht.scope hy hs.2 hlt).1 hs.1, fun _ _ he => by cases he⟩
  | rbindP _ _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨hrem (ih ht.rbind hy hs.2 hlt).1 hs.1, fun _ _ he => by cases he⟩
  | scopeDPMoved _ _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨hrem (ih ht.scopeD hy hs.2 hlt).1 hs.1, fun _ _ he => by cases he⟩
  | scopeDP _ _ _ ih | scopeDPDrain _ _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨(ih ht.scopeD hy hs.2 hlt).1, fun _ _ he => by cases he; simp [Stmt.spine, hs.1]⟩
  | scopeLPD _ _ _ _ _ ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨(ih ht.scopeL hy hs.2 hlt).1, fun _ _ he => by cases he; simp [Stmt.spine, hs.1]⟩
  | scopeLP _ hrl ih =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    refine ⟨?_, fun _ _ he => by cases he⟩
    rw [Res.mem, Release.st_eq hrl, upd_ne _ _ hs.1]; exact (ih ht.scopeL hy hs.2 hlt).1
  | scopeLSkip hrl _ =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    refine ⟨?_, fun _ _ he => by cases he; simp [Stmt.spine]⟩
    rw [Res.mem, Release.st_eq hrl, upd_ne _ _ hs.1]; exact hy
  | catchP _ _ ih =>
    intro ht y hy hs hlt
    exact ⟨borSl_set (ih ht.catchR hy hs hlt).1 fun _ => rfl, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | blockExit hx => intro ht y hy hs hlt; exact ⟨hy, fun _ _ he => by cases he; exact fun h => hs (hx.spine_sub _ h)⟩
  | letv hx hev =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set (EvalR.borSl hev hy) fun e => (hne hy hx e).elim, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | letd hx hev =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set (EvalR.borSl hev hy) fun e => (hne hy hx e).elim, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | letvU hx =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set_none hy hx, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | withLock _ _ hx _ =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU hy fun e => (hne hy hx e).elim, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | assign _ hev hx hd =>
    intro ht y hy hs hlt
    refine ⟨?_, fun _ _ he => by cases he; simp [Stmt.spine]⟩
    show BorSl (A2.upd _ _ _ y)
    have h1 := EvalR.borSl hev hy
    exact borU h1 fun e => by subst e; exact assign_borSl ht hy hev
  | letcall hf hx hb =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hyr : ∀ n, y ≠ _ + n := fun n e => absurd hlt (Nat.not_lt.mpr (e ▸ Nat.le_add_right _ n))
    refine ⟨?_, fun _ _ he => ?_⟩
    · refine borSl_set (borSl_set (BindParams.borSl hb hlt hy) fun e => (hne hy hx e).elim) fun e => (hyr _ e).elim
    · cases he
      simp only [callStmt, Stmt.spine, List.mem_cons, not_or]
      exact ⟨hne hy hx, fun h => absurd hlt (Nat.not_lt.mpr (callIn_spine_ge (body_src hP hf) _ _ _ _ h))⟩
  | letrec hf hps hx =>
    intro ht y hy hs hlt
    have hyr : ∀ n, y ≠ _ + n := fun n e => absurd hlt (Nat.not_lt.mpr (e ▸ Nat.le_add_right _ n))
    refine ⟨?_, fun _ _ he => ?_⟩
    · exact borSl_set (borSl_set hy fun e => (hne hy hx e).elim) fun e => (hyr _ e).elim
    · cases he
      simp only [recStmt, Stmt.spine, List.mem_cons, not_or]
      exact ⟨hne hy hx, fun h => absurd hlt (Nat.not_lt.mpr (callIn_spine_ge (body_src hP hf) _ _ _ _ h))⟩
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro ht y hy hs hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    refine ⟨?_, fun _ _ he => ?_⟩
    · refine borSl_set (borSl_set (BindParams.borSl hb (Nat.lt_succ_of_lt hlt) ?_) fun e => (hne hy hx e).elim)
        fun e => absurd hlt (Nat.not_lt.mpr (e ▸ Nat.le_trans (Nat.le_add_right _ 1) (Nat.le_add_right _ _)))
      show BorSl (A2.upd _ _ _ y)
      rw [upd_ne _ _ hyv]; exact hy
    · cases he
      simp only [Stmt.spine, List.mem_cons, not_or]
      exact ⟨hne hy hx, hyv, fun h => absurd hlt (Nat.not_lt.mpr
        (Nat.le_trans (Nat.le_succ _) (callIn_spine_ge (body_src hP hf) _ _ _ _ h)))⟩
  | callcE hc _ _ hx _ | callcD hc _ _ hx _ =>
    intro ht y hy hs hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    refine ⟨borSl_set (borSl_set (borSl_set_own hy hc) fun e => (hyv e).elim) fun e => (hne hy hx e).elim, fun _ _ he => ?_⟩
    cases he
    simp only [handStmt, handStmtD, Stmt.spine, List.mem_cons, List.not_mem_nil, or_false, not_or]
    first | exact ⟨hne hy hx, hyv⟩ | exact ⟨hyv, hne hy hx⟩ | exact hyv
  | reap hsr _ _ =>
    intro ht y hy hs hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    refine ⟨?_, fun _ _ he => by cases he; simp [Stmt.spine, hyv]⟩
    show BorSl (A2.upd _ _ _ y); rw [upd_ne _ _ hyv]; exact hy
  | scopeSkip _ _ =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_none hy hs.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | rbindSkip _ | scopeDMoved _ =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨hrem hy hs.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | scopeDEnd _ _ | scopeDDrain _ | scopeDEmpty _ =>
    intro ht y hy hs hlt
    simp only [Stmt.spine, List.mem_cons, not_or] at hs
    exact ⟨hy, fun _ _ he => by cases he; simp [Stmt.spine, hs.1]⟩
  | scopeLFail _ _ =>
    intro ht y hy hs hlt
    exact ⟨hy, fun _ _ he => by cases he; simpa [Stmt.spine] using hs⟩
  | push ht' hx _ _ =>
    intro ht y hy hs hlt
    exact ⟨borSl_set_own (TakeVal.borSl ht' hy) hx, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | pushRealloc ht' hx _ _ =>
    intro ht y hy hs hlt
    have h1 := TakeVal.borSl ht' hy
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_own h1 hx, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | editPush ht' hn _ =>
    intro ht y hy hs hlt
    exact ⟨borSl_set_own (TakeVal.borSl ht' hy) hn.2.2.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | editPushRealloc ht' hn _ =>
    intro ht y hy hs hlt
    have h1 := TakeVal.borSl ht' hy
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_own h1 hn.2.2.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | editTrunc _ hn _ _ =>
    intro ht y hy hs hlt
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_own hy hn.2.2.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | editSet _ _ ht' hn _ _ =>
    intro ht y hy hs hlt
    have h1 := TakeVal.borSl ht' hy
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_own h1 hn.2.2.1, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | editSetOOB _ ht' _ _ _ =>
    intro ht y hy hs hlt
    have h1 := TakeVal.borSl ht' hy
    exact ⟨h1, fun _ _ he => by cases he <;> simp [Stmt.spine]⟩
  | insert _ ht' hx _ _ =>
    intro ht y hy hs hlt
    exact ⟨borSl_set_own (TakeVal.borSl ht' hy) hx, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | withElem _ hv _ _ _ hx =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set (borSl_set_own hy hv) fun e => (hne hy hx e).elim, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | takeB _ _ hn hx _ =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set (borSl_set_own hy hn.2.2.1) fun e => (hne hy hx e).elim, fun _ _ he => by
      cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hsrc hs'⟩⟩
  | free hx _ =>
    intro ht y hy hs hlt
    exact ⟨by show BorSl (A2.upd _ _ _ y); exact borU_own hy hx, fun _ _ he => by cases he; simp [Stmt.spine]⟩
  | unpair hv hx hz _ =>
    intro ht y hy hs hlt
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    have hs' := ht'.binder_src rfl
    exact ⟨borSl_set (borSl_set (borSl_set_own hy hv) fun e => (hne hy hx e).elim) fun e => (hne hy hz e).elim,
      fun _ _ he => by
        cases he; simp only [Stmt.spine, List.mem_cons, not_or]; exact ⟨hne hy hx, hne hy hz, hsrc hs'⟩⟩
  | _ =>
    intro ht y hy hs hlt
    refine ⟨hy, fun _ _ he => ?_⟩
    first
      | (cases he; done)
      | (cases he; simp [Stmt.spine]; done)
      | (cases he
         obtain ⟨_, _, _, _, ht', _⟩ := ht
         have hs' := ht'.binder_src rfl
         simp only [Stmt.src, Bool.and_eq_true] at hs'
         first
           | exact hsrc hs'.1
           | exact hsrc hs'.2
           | exact hsrc (s := .seq _ _) (by simp [Stmt.src, hs'])
           | (simp [Stmt.spine, src_spine hs']; done))

end D.Tie
