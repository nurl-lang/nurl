module

public import A2.Panic

@[expose] public section

/-! A2 — what a step can change in the store, read off the semantics alone:
it binds only what the scopes it opens bind, and the scopes it leaves are
unbound.  A panic only unbinds. -/

namespace A2

/-- `omega` reads facts about `Nat`; these restate facts about variables. -/
theorem vlt {a b : Var} (h : a < b) : @LT.lt Nat _ a b := h
theorem veq {a b : Var} (h : a = b) : @Eq Nat a b := h

/-- The scopes the parameters open, outermost first. -/
def wrapSpine : List (PMode × Ty) → Nat → Nat → List Var
  | [], _, _ => []
  | (.inout _, _) :: ps, base, i => wrapSpine ps base (i + 1)
  | _ :: ps, base, i => (base + i) :: wrapSpine ps base (i + 1)

/-- AGORA-1316: the scopes a call opens are the same whether a parameter
    is lent or a plain scope: only an `inout` one opens none. -/
theorem wrapSpine_mapIdx : ∀ (ps : List (PMode × Ty)) (f : Nat → PMode × Ty → PMode × Ty) (base i : Nat),
    (∀ j p, (∃ b, (f j p).1 = .inout b) ↔ (∃ b, p.1 = .inout b)) →
    wrapSpine (ps.mapIdx f) base i = wrapSpine ps base i
  | [], _, _, _, _ => rfl
  | (pm, t) :: ps, f, base, i, hf => by
    rw [List.mapIdx_cons]
    have ih := wrapSpine_mapIdx ps (fun j => f (j + 1)) base (i + 1) (fun j p => hf (j + 1) p)
    have h0 := hf 0 (pm, t)
    generalize f 0 (pm, t) = q at h0
    obtain ⟨qm, u⟩ := q
    cases pm <;> cases qm <;> simp_all [wrapSpine]

theorem Fn.wrapSpine_wps (fn : Fn) (base : Nat) : wrapSpine fn.wps base 0 = wrapSpine fn.params base 0 := by
  unfold Fn.wps
  refine wrapSpine_mapIdx _ _ base 0 fun j p => ?_
  obtain ⟨pm, t⟩ := p
  cases pm <;> simp <;> split <;> simp

theorem spine_wrap (s : Stmt) : ∀ (ps : List (PMode × Ty)) (base i : Nat),
    (wrapParams ps base i s).spine = wrapSpine ps base i ++ s.spine := by
  intro ps
  induction ps with
  | nil => intro base i; rfl
  | cons p ps ih =>
    intro base i
    obtain ⟨pm, t⟩ := p
    cases pm <;> simp [wrapParams, wrapSpine, Stmt.spine, ih]

theorem vars_wrap (s : Stmt) : ∀ (ps : List (PMode × Ty)) (base i : Nat),
    (wrapParams ps base i s).vars = wrapSpine ps base i ++ s.vars := by
  intro ps
  induction ps with
  | nil => intro base i; rfl
  | cons p ps ih =>
    intro base i
    obtain ⟨pm, t⟩ := p
    cases pm <;> simp [wrapParams, wrapSpine, Stmt.vars, ih]

theorem mem_wrapSpine : ∀ {ps : List (PMode × Ty)} {base i : Nat} {v : Var}, v ∈ wrapSpine ps base i →
    ∃ k p, ps[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧ v = base + i + k := by
  intro ps
  induction ps with
  | nil => intro base i v h; simp [wrapSpine] at h
  | cons p ps ih =>
    intro base i v h
    obtain ⟨pm, t⟩ := p
    have shift : ∀ {v}, v ∈ wrapSpine ps base (i + 1) →
        ∃ k p, ((pm, t) :: ps)[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧ v = base + i + k := by
      intro v hv
      obtain ⟨k, p, hk, hp, rfl⟩ := ih hv
      refine ⟨k + 1, p, by simpa using hk, hp, ?_⟩
      show base + (i + 1) + k = base + i + (k + 1); omega
    cases pm with
    | inout b => exact shift h
    | inp =>
      simp only [wrapSpine, List.mem_cons] at h
      rcases h with rfl | h
      · exact ⟨0, (.inp, t), by simp, fun b h => (by cases h), rfl⟩
      · exact shift h
    | sink =>
      simp only [wrapSpine, List.mem_cons] at h
      rcases h with rfl | h
      · exact ⟨0, (.sink, t), by simp, fun b h => (by cases h), rfl⟩
      · exact shift h

theorem wrapSpine_nodup : ∀ (ps : List (PMode × Ty)) (base i : Nat), (wrapSpine ps base i).Nodup := by
  intro ps
  induction ps with
  | nil => intro base i; simp [wrapSpine]
  | cons p ps ih =>
    intro base i
    obtain ⟨pm, t⟩ := p
    have hnot : base + i ∉ wrapSpine ps base (i + 1) := by
      intro hm
      obtain ⟨k, _, _, _, he⟩ := mem_wrapSpine hm
      have := veq he; omega
    cases pm with
    | inout b => exact ih base (i + 1)
    | inp => exact List.nodup_cons.mpr ⟨hnot, ih base (i + 1)⟩
    | sink => exact List.nodup_cons.mpr ⟨hnot, ih base (i + 1)⟩


/-- AGORA-1528: the write-back opens no scope. -/
theorem spine_backS : ∀ (l : List (Var × Var)) (s : Stmt), (backS l s).spine = s.spine
  | [], _ => rfl
  | (_, _) :: l, s => by rw [backS, spine_backS l]; rfl

theorem src_backS : ∀ (l : List (Var × Var)) (s : Stmt), (backS l s).src = s.src
  | [], _ => rfl
  | (_, _) :: l, s => by rw [backS, src_backS l]; simp [Stmt.src]

theorem vars_backS : ∀ (l : List (Var × Var)) (s : Stmt),
    ∀ v ∈ (backS l s).vars, v ∈ s.vars ∨ ∃ q ∈ l, v = q.1 ∨ v = q.2
  | [], _, _, h => Or.inl h
  | (a, p) :: l, s, v, h => by
    rcases vars_backS l _ v h with h | ⟨q, hq, h⟩
    · simp only [Stmt.vars, Rhs.vars, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at h
      rcases h with h | rfl | rfl
      · exact Or.inl h
      · exact Or.inr ⟨_, List.mem_cons_self, Or.inl rfl⟩
      · exact Or.inr ⟨_, List.mem_cons_self, Or.inr rfl⟩
    · exact Or.inr ⟨q, List.mem_cons_of_mem _ hq, h⟩

theorem Fn.spine_inB (fn : Fn) (args : List Var) (base : Nat) :
    (fn.inB args base).spine = (fn.body.rename (callRen fn.params args base)).spine := spine_backS _ _

theorem callIn_spine (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    (callIn fn args base x).spine =
      (base + fn.params.length) :: (wrapSpine fn.wps base 0 ++
        (fn.body.rename (callRen fn.params args base)).spine) := by
  simp [callIn, Stmt.spine, spine_wrap, Fn.spine_inB]

/-- A panic only unbinds. -/
theorem panic_none {P : Prog} {m m1 : Mem} {s : Stmt} (hst : Step P m s (.panic m1)) :
    ∀ v, m.st v = none → m1.st v = none := by
  generalize hr : Res.panic m1 = r at hst
  induction hst generalizing m1 with
  | letvP _ | assignP _ | panic => cases hr; exact fun _ h => h
  | seqP _ ih | frozenP _ ih | blockP _ ih | giveP _ ih => cases hr; exact ih rfl
  | @scopeP _ y _ _ _ _ _ _ ih | @rbindP _ y _ _ _ _ ih | @scopeDPMoved _ y _ _ _ _ ih =>
    cases hr; intro v hv
    simp only [Mem.remove_st]
    by_cases h : v = y
    · subst h; simp
    · rw [upd_ne _ _ h]; exact ih rfl v hv
  | @scopeLP _ _ _ _ y _ _ hrl ih =>
    cases hr; intro v hv
    rw [hrl.st]
    by_cases h : v = y
    · subst h; simp
    · rw [upd_ne _ _ h]; exact ih rfl v hv
  | letdP _ => cases hr; exact fun _ h => h
  | waitPanic _ => cases hr; exact fun _ h => h
  | withElemOOB _ _ _ _ | takeBOOB _ _ _ => cases hr; exact fun _ h => h
  | _ => cases hr

/-- A panic unbinds the scopes it leaves. -/
theorem panic_spine {P : Prog} {m m1 : Mem} {s : Stmt} (hst : Step P m s (.panic m1)) :
    ∀ v ∈ s.spine, m1.st v = none := by
  generalize hr : Res.panic m1 = r at hst
  induction hst generalizing m1 with
  | letvP _ | assignP _ | panic => cases hr; intro v hv; simp [Stmt.spine] at hv
  | seqP _ ih | frozenP _ ih | blockP _ ih | giveP _ ih => cases hr; exact ih rfl
  | @scopeP _ y _ _ _ _ _ _ ih | @rbindP _ y _ _ _ _ ih | @scopeDPMoved _ y _ _ _ _ ih =>
    cases hr; intro v hv
    simp only [Mem.remove_st]
    by_cases h : v = y
    · subst h; simp
    · rw [upd_ne _ _ h]
      simp only [Stmt.spine, List.mem_cons] at hv
      exact ih rfl v (hv.resolve_left h)
  | letdP _ | withElemOOB _ _ _ _ | takeBOOB _ _ _ => cases hr; intro v hv; simp [Stmt.spine] at hv
  | waitPanic hw => cases hr; intro v hv; rw [hw.spine] at hv; cases hv
  | @scopeLP _ _ _ _ y _ _ hrl ih =>
    cases hr; intro v hv
    rw [hrl.st]
    by_cases h : v = y
    · subst h; simp
    · rw [upd_ne _ _ h]
      simp only [Stmt.spine, List.mem_cons] at hv
      exact ih rfl v (hv.resolve_left h)
  | _ => cases hr

/-- Writing a slot that is already bound binds no other variable. -/
theorem Mem.set_bound_none {m : Mem} {o v : Var} {s sl : Slot} (ho : m.st o = some sl)
    (hv : m.st v = none) : (m.set o s).st v = none := by
  have hvo : v ≠ o := fun e => by subst e; rw [hv] at ho; cases ho
  simp [upd_ne _ _ hvo, hv]

/-- ... so a variable bound after such a write was bound before it. -/
theorem Mem.set_bound_ne_none {m : Mem} {o v : Var} {s sl : Slot} (ho : m.st o = some sl)
    (h' : (m.set o s).st v ≠ none) : m.st v ≠ none := fun hv => h' (Mem.set_bound_none ho hv)

theorem takeVal_none {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {x : Var}
    (hx : m.st x = none) : m1.st x = none := by
  cases ht with
  | own hy =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [upd_ne _ _ this, hx]
  | bor _ => exact hx

/-- Binding parameters binds only their slots. -/
theorem bind_new : ∀ {m m1 : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m1 → ∀ v, m.st v = none → m1.st v ≠ none → v ∈ wrapSpine ps base i := by
  intro m m1 ps as base i hb
  induction hb with
  | nil => intro v h h'; exact absurd h h'
  | @inp m m' t ps a as base i sl w _ _ _ ih =>
    intro v hv hv'
    by_cases h : v = base + i
    · subst h; simp [wrapSpine]
    · exact List.mem_cons_of_mem _ (ih v (by simp [upd_ne _ _ h, hv]) hv')
  | @sink m m' t ps a as base i w ha _ ih =>
    intro v hv hv'
    by_cases h : v = base + i
    · subst h; simp [wrapSpine]
    · have hva : v ≠ a := fun e => by subst e; rw [hv] at ha; cases ha
      exact List.mem_cons_of_mem _ (ih v (by simp [upd_ne _ _ h, upd_ne _ _ hva, hv]) hv')
  | inout _ ih =>
    intro v hv hv'; simp only [wrapSpine]; exact ih v hv hv'

theorem evalR_none {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (he : EvalR m r (.ok v o m1))
    {x : Var} (hx : m.st x = none) : m1.st x = none := by
  cases he with
  | new => exact hx
  | @moveOwn y _ hy =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | @pop y _ _ _ _ _ hy _ _ =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | @take y _ _ _ _ hy =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | @remove y _ _ _ _ _ _ _ hy _ _ _ =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | @splitOff y idx t c d n es hT haC haD hn =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hT; cases hT
    simp [Mem.set, upd_ne _ _ this, hx]
  | pair h1 h2 => exact takeVal_none h2 (takeVal_none h1 hx)
  | inl h1 | inr h1 | pack h1 => exact takeVal_none h1 hx
  | arcNew h1 _ => exact takeVal_none h1 hx
  | lockNew h1 _ => exact takeVal_none h1 hx
  | cellNew h1 _ => exact takeVal_none h1 hx
  | chanSend _ h1 _ _ _ => exact takeVal_none h1 hx
  | chanSendClosed _ h1 _ _ => exact takeVal_none h1 hx
  | lockRestore _ h1 _ => exact takeVal_none h1 hx
  | @takel y _ hy | @taker y _ hy | @takeS y _ hy =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | @fold y _ _ hy =>
    have : x ≠ y := fun e => by subst e; rw [hx] at hy; cases hy
    simp [Mem.set, upd_ne _ _ this, hx]
  | _ => exact hx

/-- Source code is inside no run-time scope. -/
theorem src_spine {s : Stmt} (h : s.src = true) : s.spine = [] := by
  induction s with
  | seq a b iha _ => simp only [Stmt.src, Bool.and_eq_true] at h; simp [Stmt.spine, iha h.1]
  | _ => simp_all [Stmt.src, Stmt.spine]

/-- A step binds only what the scopes it opens bind. -/
theorem step_new {P : Prog} {m m' : Mem} {s s' : Stmt} (hst : Step P m s (.ok m' s')) :
    ∀ v, m.st v = none → m'.st v ≠ none → v ∈ s'.spine := by
  generalize hr : Res.ok m' s' = r at hst
  induction hst generalizing m' s' with
  | seqSkip | iteT _ _ | iteF _ | «while» | frozenSkip | catchSkip | scopeLFail _ _ =>
    cases hr; intro v h h'; exact absurd h h'
  | seqL _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih =>
    cases hr; intro v h h'
    have := ih rfl v h h'
    simp only [Stmt.spine, List.mem_cons]; first | exact this | exact Or.inr this
  | @withLock _ x _ _ _ _ _ _ _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; simp [Stmt.spine]
    · simp [upd_ne _ _ hvx, h] at h'
  | @scopeLSkip _ _ _ y hrel =>
    cases hr; intro v h h'
    rw [hrel.st] at h'
    by_cases hvx : v = y
    · subst hvx; simp at h'
    · rw [upd_ne _ _ hvx] at h'; exact absurd h h'
  | @letd _ x _ _ _ _ _ _ he =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; simp [Stmt.spine]
    · simp [upd_ne _ _ hvx, evalR_none he h] at h'
  | scopeDEnd _ _ | scopeDDrain _ | scopeDEmpty _ => cases hr; intro v h h'; exact absurd h h'
  | reap _ _ _ =>
    -- Agora #610: the fresh binding is the new frame's
    cases hr; intro v h h'
    by_cases hvx : v = m.nv
    · subst hvx; simp [Stmt.spine]
    · simp [upd_ne _ _ hvx, h] at h'
  | @scopeDMoved y _ _ =>
    cases hr; intro v h h'
    simp only [Mem.remove_st] at h'
    by_cases hvx : v = y
    · subst hvx; simp at h'
    · rw [upd_ne _ _ hvx] at h'; exact absurd h h'
  | scopeDP hp _ _ | scopeDPDrain hp _ | scopeLPD hp _ _ _ _ => cases hr; intro v h h'; exact absurd (panic_none hp v h) h'
  | @letv _ x _ _ _ _ _ he =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; simp [Stmt.spine]
    · simp [upd_ne _ _ hvx, evalR_none he h] at h'
  | @letvU x _ _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; simp [Stmt.spine]
    · simp [Mem.set, upd_ne _ _ hvx, h] at h'
  | @letcall _ x _ _ _ fn _ _ hb =>
    cases hr; intro v h h'
    rw [callStmt, Stmt.spine, Stmt.spine, callIn_spine]
    by_cases hvx : v = x
    · subst hvx; simp
    by_cases hvr : v = m.nv + fn.params.length
    · subst hvr; simp
    simp only [Mem.set_st, upd_ne _ _ hvr, upd_ne _ _ hvx] at h'
    exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_left _ (by rw [Fn.wrapSpine_wps]; exact bind_new hb v h h')))
  | @letrec x _ _ fn _ _ _ =>
    cases hr; intro v h h'
    rw [recStmt, Stmt.spine, Stmt.spine, Stmt.spine, callIn_spine]
    by_cases hvx : v = x
    · subst hvx; simp
    by_cases hvr : v = m.nv + fn.params.length
    · subst hvr; simp
    simp only [Mem.set_st, upd_ne _ _ hvr, upd_ne _ _ hvx] at h'
    exact absurd h h'
  | @scopeSkip y _ _ _ _ | @rbindSkip y _ _ =>
    cases hr; intro v h h'
    simp only [Mem.remove_st] at h'
    by_cases hvx : v = y
    · subst hvx; simp at h'
    · rw [upd_ne _ _ hvx] at h'; exact absurd h h'
  | @assign _ x _ _ _ _ _ hx he _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; rw [h] at hx; cases hx
    · simp [upd_ne _ _ hvx, evalR_none he h] at h'
  | @push _ x _ _ _ _ _ _ ht hx _ _ | @pushRealloc _ x _ _ _ _ _ _ ht hx _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; rw [takeVal_none ht h] at hx; cases hx
    · simp [upd_ne _ _ hvx, takeVal_none ht h] at h'
  | @withElem v x _ _ _ _ _ _ _ _ hv _ _ _ _ =>
    cases hr; intro w h h'
    by_cases hwx : w = x
    · subst hwx; simp [Stmt.spine]
    · have hwv : w ≠ v := fun e => by subst e; rw [h] at hv; cases hv
      simp [upd_ne _ _ hwx, upd_ne _ _ hwv, h] at h'
  | @insert _ x _ _ _ _ _ _ _ _ _ ht hx _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; rw [takeVal_none ht h] at hx; cases hx
    · simp [upd_ne _ _ hvx, takeVal_none ht h] at h'
  | @free x _ _ hx _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; rw [h] at hx; cases hx
    · simp [upd_ne _ _ hvx, h] at h'
  | @unpair y x z _ _ _ hy _ _ _ =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; simp [Stmt.spine]
    by_cases hvz : v = z
    · subst hvz; simp [Stmt.spine]
    have hvy : v ≠ y := fun e => by subst e; rw [h] at hy; cases hy
    simp [upd_ne _ _ hvx, upd_ne _ _ hvz, upd_ne _ _ hvy, h] at h'
  | @catchP _ x _ _ hp hx =>
    cases hr; intro v h h'
    by_cases hvx : v = x
    · subst hvx; rw [panic_none hp v h] at hx; cases hx
    · simp [upd_ne _ _ hvx, panic_none hp v h] at h'
  | @callc _ x _ _ _ _ _ _ _ _ _ env _ _ fn _ _ _ _ hb =>
    cases hr; intro v h h'
    simp only [Stmt.spine, callIn_spine]
    by_cases hvx : v = x
    · subst hvx; simp
    by_cases hve : v = m.nv
    · subst hve; simp
    by_cases hvr : v = m.nv + 1 + fn.params.length
    · subst hvr; simp
    simp only [Mem.set_st, upd_ne _ _ hvr, upd_ne _ _ hvx] at h'
    have h0 : (envMem m env).st v = none := by simp [envMem, Mem.set, upd_ne _ _ hve, h]
    exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _
      (List.mem_append_left _ (by rw [Fn.wrapSpine_wps]; exact bind_new hb v h0 h'))))
  | @callcE x c _ _ _ _ _ _ _ _ _ hc _ _ _ =>
    cases hr; intro v h h'
    simp only [handStmt, Stmt.spine, List.mem_cons]
    by_cases hvx : v = x
    · exact Or.inl hvx
    by_cases hve : v = m.nv
    · exact Or.inr (Or.inl hve)
    have hvc : v ≠ c := fun e => by subst e; rw [h] at hc; cases hc
    simp [handMem, Mem.set, upd_ne _ _ hvx, upd_ne _ _ hve, upd_ne _ _ hvc, h] at h'
  | @callcD x c _ _ _ _ _ _ _ _ _ _ hc _ _ _ _ =>
    cases hr; intro v h h'
    simp only [handStmtD, Stmt.spine, List.mem_cons]
    by_cases hvx : v = x
    · exact Or.inl hvx
    by_cases hve : v = m.nv
    · exact Or.inr (Or.inl hve)
    have hvc : v ≠ c := fun e => by subst e; rw [h] at hc; cases hc
    simp [handMem, Mem.set, upd_ne _ _ hvx, upd_ne _ _ hve, upd_ne _ _ hvc, h] at h'
  | editPush ht hn _ | editPushRealloc ht hn _ =>
    cases hr; intro v h h'
    exact absurd (takeVal_none ht h) (Mem.set_bound_ne_none hn.2.2.1 h')
  | editTrunc _ hn _ _ =>
    cases hr; intro v h h'
    exact absurd h (Mem.set_bound_ne_none hn.2.2.1 h')
  | editSet _ _ ht hn _ _ =>
    cases hr; intro v h h'
    exact absurd (takeVal_none ht h) (Mem.set_bound_ne_none hn.2.2.1 h')
  | editSetOOB _ ht _ _ _ =>
    cases hr; intro v h h'
    exact absurd (takeVal_none ht h) h'
  | @takeB _ y _ _ _ _ _ _ _ _ _ _ _ _ hno _ _ =>
    cases hr; intro v h h'
    by_cases hvy : v = y
    · subst hvy; simp [Stmt.spine]
    · rw [Mem.set_st, upd_ne _ _ hvy] at h'
      exact absurd h (Mem.set_bound_ne_none hno.2.2.1 h')
  | blockSkip | blockExit _ | loop | giveSkip =>
    cases hr; intro v h h'; exact absurd h h'
  | _ => cases hr

/-- A step unbinds the scopes it leaves. -/
theorem step_gone {P : Prog} {m m' : Mem} {s s' : Stmt} (hst : Step P m s (.ok m' s'))
    (hck : CatchOK m s) : ∀ v ∈ s.spine, v ∉ s'.spine → m'.st v = none := by
  generalize hr : Res.ok m' s' = r at hst
  induction hst generalizing m' s' with
  | seqL _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih =>
    cases hr; intro v h h'; exact ih hck rfl v h h'
  | catchIn _ ih =>
    cases hr; intro v h h'; exact ih hck.2.2.2.2 rfl v h h'
  | scopeIn _ ih | rbindIn _ ih | scopeDIn _ ih | scopeLIn _ ih =>
    cases hr; intro v h h'
    simp only [Stmt.spine, List.mem_cons, not_or] at h h'
    exact ih hck rfl v (h.resolve_left h'.1) h'.2
  | scopeLSkip hrel =>
    cases hr; intro v h _
    simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at h
    subst h; rw [hrel.st]; simp
  | scopeLFail _ _ =>
    cases hr; intro v h h'
    simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at h h'
    exact absurd h h'
  | scopeSkip _ _ | rbindSkip _ | scopeDMoved _ =>
    cases hr; intro v h _
    simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at h
    subst h; simp
  | scopeDEnd _ _ | scopeDDrain _ | scopeDEmpty _ =>
    cases hr; intro v h h'
    simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at h h'
    exact absurd h h'
  | scopeDP hp _ _ | scopeDPDrain hp _ | scopeLPD hp _ _ _ _ =>
    cases hr; intro v h h'
    simp only [Stmt.spine, List.mem_cons, List.not_mem_nil, or_false] at h h'
    exact panic_spine hp v (h.resolve_left h')
  | @catchP _ x _ _ hp _ =>
    cases hr; intro v h _
    have hvx : v ≠ x := fun e => hck.2.1 (e ▸ h)
    simp [upd_ne _ _ hvx, panic_spine hp v h]
  | reap hsrc _ _ => cases hr; intro v h _; rw [src_spine hsrc] at h; cases h
  | blockExit he => cases hr; intro v h h'; rw [he.spine] at h'; exact absurd h h'
  | _ => cases hr <;> (intro v h _; simp [Stmt.spine] at h)

end A2
