module

public import A2.KillVarsStep

@[expose] public section

/-! AGORA-1175, part 1: which slots a step writes.

A step writes the slots of the names its statement may kill
(`Stmt.killVars`), fresh ones (`≥ m.nv`), and two more kinds, through
memory rather than by name:

* the owner of the node a borrow names (`NodeOf`): an element change or a
  take through a borrow (`editPush`, `editTrunc`, `editSet`, `takeB`)
  rewrites the node where it lies in its owner's tree, which may be any
  binding's (`HrefIn`);
* a binding a package captures by name, which a call through the package
  binds as an argument (`callc`), moving it if the code takes it `sink`
  (`CapIn`).

`Step.st_frame`: every other slot is as it was. Whether a typed program can
reach a slot through either of the two is the typing's business (part 2);
this part is the step relation's own. -/

namespace A2

/-- A slot of the names `vs` holds a borrow of a node in `w`'s tree. -/
def HrefIn (m : Mem) (vs : List Var) (w : Var) : Prop :=
  ∃ x ∈ vs, ∃ c T t d es, m.st x = some ⟨false, some (.href c)⟩ ∧ m.st w = some ⟨true, some T⟩ ∧
    Sub (.node t c d es) T

/-- A slot of the names `vs` holds a package that captures `w` by name. -/
def CapIn (m : Mem) (vs : List Var) (w : Var) : Prop :=
  ∃ c ∈ vs, ∃ o fs te ms env cs, m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩ ∧ w ∈ cs.map (·.1)

theorem HrefIn.mono {m : Mem} {vs vs' : List Var} {w : Var} (h : HrefIn m vs w) (hs : vs ⊆ vs') :
    HrefIn m vs' w := by
  obtain ⟨x, hx, rest⟩ := h; exact ⟨x, hs hx, rest⟩

theorem CapIn.mono {m : Mem} {vs vs' : List Var} {w : Var} (h : CapIn m vs w) (hs : vs ⊆ vs') :
    CapIn m vs' w := by
  obtain ⟨c, hc, rest⟩ := h; exact ⟨c, hs hc, rest⟩

theorem TakeVal.st_ne {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {w : Var} (hw : w ≠ y) :
    m1.st w = m.st w := by
  cases ht with
  | own _ => simp [Mem.set, upd, hw]
  | bor _ _ => rfl

/-- A borrow slot a value is taken out of is as it was. -/
theorem TakeVal.st_href {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {x : Var} {c : Nat}
    (hx : m1.st x = some ⟨false, some (.href c)⟩) : m.st x = some ⟨false, some (.href c)⟩ := by
  cases ht with
  | own _ =>
    by_cases h : x = y
    · subst h; simp [Mem.set, upd] at hx
    · simpa [Mem.set, upd, h] using hx
  | bor _ _ => exact hx

/-- A right-hand side writes only the slots it names. -/
theorem EvalR.st_frame {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1)) :
    ∀ w, w ∉ r.vars → m1.st w = m.st w := by
  intro w hw
  cases h
  all_goals (try simp only [Rhs.vars, List.mem_cons, List.mem_append, not_or,
    List.not_mem_nil] at hw)
  all_goals (first | rfl | (simp [Mem.set, upd, *]; done) | skip)
  case pair h1 h2 => rw [h2.st_ne hw.2.1, h1.st_ne hw.1]
  all_goals (first
    | (have ht := ‹TakeVal _ _ _ _›; have e := ht.st_ne (w := w) (by simp_all); simpa using e)
    | skip)

theorem BindParams.st_frame {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') : ∀ w, w ∉ as → w < base → m'.st w = m.st w := by
  induction h with
  | nil => intro _ _ _; rfl
  | @inp _ _ _ _ a _ base i _ _ _ _ _ ih =>
    intro w hw hlt
    rw [ih w (fun h => hw (List.mem_cons_of_mem _ h)) hlt]
    simp [Mem.set, upd, (Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right base i)))]
  | @sink _ _ _ _ a _ base i _ _ _ ih =>
    intro w hw hlt
    rw [ih w (fun h => hw (List.mem_cons_of_mem _ h)) hlt]
    have : w ≠ a := fun e => hw (e ▸ List.mem_cons_self ..)
    simp [Mem.set, upd, (Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right base i))), this]
  | inout _ ih => intro w hw hlt; exact ih w (fun h => hw (List.mem_cons_of_mem _ h)) hlt

theorem Release.st_eq {m m' : Mem} {k : Nat} {t : Ty} {x : Var} (h : Release m k t x m') :
    m'.st = upd m.st x none := by
  cases h <;> rfl

/-- The owner a borrow names, other than the borrow itself, is reached by a
    borrow slot (`HrefIn`). -/
theorem NodeOf.hrefIn {m : Mem} {x o : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeOf m x o T t c d es) {vs : List Var} (hx : x ∈ vs) (hox : o ∉ vs) : HrefIn m vs o := by
  obtain ⟨_, _, hT, (⟨rfl, _⟩ | ⟨hh, hs⟩)⟩ := h
  · exact absurd hx hox
  · exact ⟨x, hx, c, T, t, d, es, hh, hT, hs⟩

/-- ... in the store before a value was taken out of `y`. -/
theorem NodeOf.hrefIn_take {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {x o : Var} {T : Val}
    {t : Ty} {c d : Nat} {es : List Val} (h : NodeOf m1 x o T t c d es) {vs : List Var} (hx : x ∈ vs)
    (hy : y ∈ vs) (hox : o ∉ vs) : HrefIn m vs o := by
  obtain ⟨x', hx', c', T', t', d', es', h1, h2, h3⟩ := h.hrefIn hx hox
  exact ⟨x', hx', c', T', t', d', es', ht.st_href h1,
    by rw [← ht.st_ne (fun e => hox (by rw [e]; exact hy))]; exact h2, h3⟩

/-- A rewrite of the node a borrow names leaves every slot no borrow of
    the names reaches. -/
theorem upd_owner {m : Mem} {x o w : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (hno : NodeOf m x o T t c d es) {vs : List Var} (hx : x ∈ vs) (hw : w ∉ vs) (hh : ¬ HrefIn m vs w)
    (sl : Option Slot) : upd m.st o sl w = m.st w := by
  have hwo : w ≠ o := fun e => hh (e ▸ hno.hrefIn hx (e ▸ hw))
  simp [upd, hwo]

theorem upd_owner_take {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {x o w : Var} {T : Val}
    {t : Ty} {c d : Nat} {es : List Val} (hno : NodeOf m1 x o T t c d es) {vs : List Var} (hx : x ∈ vs)
    (hy : y ∈ vs) (hw : w ∉ vs) (hh : ¬ HrefIn m vs w) (sl : Option Slot) : upd m1.st o sl w = m.st w := by
  have hwo : w ≠ o := fun e => hh (e ▸ hno.hrefIn_take ht hx hy (e ▸ hw))
  simp only [upd, hwo, ↓reduceIte]; exact ht.st_ne fun e => hw (e ▸ hy)

/-- **A step writes no slot but the names it may kill, the fresh ones, the
    owner of a node a borrow it names points into (`HrefIn`) and a binding a
    package it names captures (`CapIn`).** -/
theorem Step.st_frame {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ w, w ∉ s.killVars → w < m.nv → ¬ HrefIn m s.killVars w → ¬ CapIn m s.killVars w →
      r.mem.st w = m.st w := by
  induction h
  all_goals intro w hw hlt hh hc
  all_goals have hw0 := hw
  all_goals simp only [Res.mem]
  all_goals first
    | rfl
    | (rename_i ih
       exact ih w (fun h => hw (by simp [Stmt.killVars, h])) hlt
        (fun h => hh (h.mono fun v hv => by simp [Stmt.killVars, hv]))
        (fun h => hc (h.mono fun v hv => by simp [Stmt.killVars, hv])))
    | skip

  all_goals try simp only [Stmt.killVars, List.mem_cons, List.mem_append, not_or, Edit.vars,
    List.not_mem_nil, or_false] at hw
  case letv _ hr | letd _ hr =>
    simp only [Mem.set, upd, hw.1.1, ↓reduceIte]; exact hr.st_frame w hw.1.2
  case letvU =>
    simp_all [Mem.set, upd]
  case assign _ hr _ _ =>
    simp only [Mem.set, upd, hw.1, ↓reduceIte]; exact hr.st_frame w hw.2
  case letcall _ _ hb =>
    have hne : ∀ k, w ≠ m.nv + k := fun k => Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ k))
    simp only [Mem.set, upd, hne, hw.1.1, ↓reduceIte]; exact hb.st_frame w hw.1.2 hlt
  case letrec =>
    have hne : ∀ k, w ≠ m.nv + k := fun k => Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ k))
    simp [Mem.set, upd, hne, hw.1]
  case scopeSkip | rbindSkip | scopeDMoved | free =>
    simp [Mem.set, Mem.remove, upd, hw]
  case scopeP _ _ _ ih | rbindP _ _ ih | scopeDPMoved _ _ ih | catchP _ _ ih =>
    simp only [Mem.set, Mem.remove, upd, hw.1, ↓reduceIte]
    exact ih w hw.2 hlt (fun h => hh (h.mono fun v hv => by simp [Stmt.killVars, hv]))
      (fun h => hc (h.mono fun v hv => by simp [Stmt.killVars, hv]))
  case scopeLP _ hrel ih =>
    have hs : _ = _ := Release.st_eq hrel
    rw [hs]; simp only [upd, hw.1, ↓reduceIte]
    exact ih w hw.2 hlt (fun h => hh (h.mono fun v hv => by simp [Stmt.killVars, hv]))
      (fun h => hc (h.mono fun v hv => by simp [Stmt.killVars, hv]))
  case scopeLSkip hrel _ => rw [Release.st_eq hrel]; simp [upd, hw]
  case push ht _ _ _ | pushRealloc ht _ _ _ =>
    simp only [Mem.set, upd, hw.1, ↓reduceIte]; exact ht.st_ne hw.2
  case insert _ ht _ _ _ =>
    simp only [Mem.set, upd, hw.1, ↓reduceIte]; exact ht.st_ne hw.2.1
  case withElem =>
    simp [Mem.set, upd, hw.1.1, hw.1.2.1]
  case unpair =>
    simp [Mem.set, upd, hw.1, hw.2.1, hw.2.2.1]
  case withLock =>
    simp [Mem.set, upd, hw.1]
  case reap =>
    simp [Mem.set, upd, Nat.ne_of_lt hlt]
  case callcE | callcD =>
    simp [handMem, Mem.set, upd, hw.1.1, hw.1.2.1, Nat.ne_of_lt hlt]
  case editPush ht hno _ | editPushRealloc ht hno _ | editSet _ ht hno _ _ =>
    exact upd_owner_take ht hno (by simp [Stmt.killVars]) (by simp [Stmt.killVars, Edit.vars]) hw0 hh _
  case editTrunc _ hno _ _ =>
    exact upd_owner hno (by simp [Stmt.killVars]) hw0 hh _
  case editSetOOB _ ht _ _ _ =>
    exact ht.st_ne hw.2.2
  case takeB _ hno _ _ =>
    simp only [Mem.set, upd, hw.1.1, ↓reduceIte]
    exact upd_owner hno (by simp [Stmt.killVars]) hw0 hh _
  case callc hpkg _ _ hx hb =>
    have hne : ∀ k, w ≠ m.nv + 1 + k := fun k =>
      Nat.ne_of_lt (Nat.lt_of_lt_of_le (Nat.lt_succ_of_lt hlt) (Nat.le_add_right _ k))
    simp only [Mem.set, upd, hne, hw.1.1, ↓reduceIte]
    rw [hb.st_frame w ?hn (Nat.lt_succ_of_lt hlt)]
    case hn =>
      simp only [List.mem_cons, List.mem_append, not_or]
      refine ⟨⟨Nat.ne_of_lt hlt, fun h => hw0 (by simp [Stmt.killVars, h])⟩, fun h => hc ?_⟩
      exact ⟨_, by simp [Stmt.killVars], _, _, _, _, _, _, hpkg, h⟩
    simp [envMem, Mem.set, upd, Nat.ne_of_lt hlt]
  all_goals done

end A2
