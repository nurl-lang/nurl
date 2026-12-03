module

public import D.CallRes

@[expose] public section

/-!
# One step of a body with calls (AGORA-1100, step 2c-iii)

`SK` is a body with branches, loops and calls, `SC` with two more shapes:
`letcall x f args rs k`, a call whose `sink` arguments the extractor hands
over through the registers `rs`, and `mid x fn M c k`, that call in flight:
its inside `c`, started at the store `M`, runs as `scope x (seq c k)`.

`LowK` is one way through it as journal operations. A call is its `sink`
hand-overs (`sinkOpsR`), its panic point, the result's `new` if the callee
hands back an owned value (`resOps`), then the rest and the drop of `x`.

`stepK_low` is the step of the caller's simulation. Off a call, a step runs
a prefix of a way through the body, as `stepC_low` does, with the registers
untouched (`tie_lift`). At a call it runs the hand-overs and leaves the frame
related to the call's start (`letcall_frameR`, `midCall_start`). While the
call runs, it runs nothing, and `MidCall` carries the caller's slots
(`midCall_stepK`), unless the call unwinds, which leaves the whole body
`Dead`. At the call's end it runs the panic point, which the checker's
verdict makes safe (`panicPt_of_pre`), and the result's `new`
(`midCall_end_res`).

At the call's end `x` owns a value exactly when the callee's result is
owned: `RelK` tracks `x` through the call (`XInv`, D/CallRes.lean;
AGORA-1124's `call_res_owns`). The one premise the step takes from the run
around it is that no orphan waits where a source statement steps (`hno`).
A run without the sweep (`stepsK0_low`) meets it from a start with no
orphan, since no step marks a block dead (`A2.Step.noOrphan`).
-/

namespace D.Tie

open A2 A3

/-- A body with branches, loops and calls, and a call in flight. -/
inductive SK where
  | skip
  | seq (a b : SK)
  | letNew (x : Var) (t : Ty) (body : SK)
  | letExpr (x : Var) (e : Expr) (body : SK)
  | letVar (x y : Var) (body : SK)
  | scope (x : Var) (body : SK)
  | ite (c : Expr) (a b : SK)
  | while (c : Expr) (body : SK)
  | letcall (x : Var) (f : Nat) (args rs : List Var) (k : SK)
  | mid (x : Var) (fn : Fn) (M : Mem) (c : Stmt) (k : SK)

def SK.stmt : SK → Stmt
  | .skip => .skip
  | .seq a b => .seq a.stmt b.stmt
  | .letNew x t s => .letv x (.new t) s.stmt
  | .letExpr x e s => .letv x (.expr e) s.stmt
  | .letVar x y s => .letv x (.var y) s.stmt
  | .scope x s => .scope x s.stmt
  | .ite c a b => .ite c a.stmt b.stmt
  | .while c s => .while c s.stmt
  | .letcall x f args _ k => .letcall x f args k.stmt
  | .mid x _ _ c k => .scope x (.seq c k.stmt)

/-- The caller's slots it names. -/
def SK.vars : SK → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letNew x _ s => x :: s.vars
  | .letExpr x _ s => x :: s.vars
  | .letVar x y s => x :: y :: s.vars
  | .scope x s => x :: s.vars
  | .ite _ a b => a.vars ++ b.vars
  | .while _ s => s.vars
  | .letcall x _ args _ k => x :: (args ++ k.vars)
  | .mid x _ _ _ k => x :: k.vars

/-- No call in flight anywhere. -/
def SK.noMid : SK → Prop
  | .skip => True
  | .seq a b => a.noMid ∧ b.noMid
  | .letNew _ _ s => s.noMid
  | .letExpr _ _ s => s.noMid
  | .letVar _ _ s => s.noMid
  | .scope _ s => s.noMid
  | .ite _ a b => a.noMid ∧ b.noMid
  | .while _ s => s.noMid
  | .letcall _ _ _ _ k => k.noMid
  | .mid _ _ _ _ _ => False

/-- A call is in flight only where execution is. -/
def SK.WF : SK → Prop
  | .seq a b => a.WF ∧ b.noMid
  | .scope _ s => s.WF
  | .mid _ _ _ _ k => k.noMid
  | .skip => True
  | .letNew _ _ s => s.noMid
  | .letExpr _ _ s => s.noMid
  | .letVar _ _ s => s.noMid
  | .ite _ a b => a.noMid ∧ b.noMid
  | .while _ s => s.noMid
  | .letcall _ _ _ _ k => k.noMid

theorem SK.WF.of_noMid {s : SK} (h : s.noMid) : s.WF := by
  induction s with
  | seq _ _ iha _ => exact ⟨iha h.1, h.2⟩
  | scope _ _ ih => exact ih h
  | mid => exact h.elim
  | _ => exact h

/-- Each call names a function of `P` and a register per argument, among `R`. -/
def SK.Calls (P : Prog) (R : List Var) : SK → Prop
  | .skip => True
  | .seq a b => a.Calls P R ∧ b.Calls P R
  | .letNew _ _ s => s.Calls P R
  | .letExpr _ _ s => s.Calls P R
  | .letVar _ _ s => s.Calls P R
  | .scope _ s => s.Calls P R
  | .ite _ a b => a.Calls P R ∧ b.Calls P R
  | .while _ s => s.Calls P R
  | .letcall _ f args rs k =>
      (∃ fn, P[f]? = some fn) ∧ rs.length = args.length ∧ (∀ r ∈ rs, r ∈ R) ∧ k.Calls P R
  | .mid _ _ _ _ k => k.Calls P R

/-- The call in flight: its result binding, callee, start store and inside. -/
def SK.call? : SK → Option (Var × Fn × Mem × Stmt)
  | .seq a _ => a.call?
  | .scope _ s => s.call?
  | .mid x fn M c _ => some (x, fn, M, c)
  | _ => none

theorem SK.call?_of_noMid {s : SK} (h : s.noMid) : s.call? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | mid => exact h.elim
  | _ => rfl

/-- A body with a call in flight is not source code. -/
theorem SK.src_of_call : ∀ {s : SK} {q}, s.call? = some q → s.stmt.src = false
  | .seq a _, _, h => by
    have := SK.src_of_call (s := a) h
    simp [SK.stmt, Stmt.src, this]
  | .scope _ _, _, _ => rfl
  | .mid _ _ _ _ _, _, _ => rfl
  | .skip, _, h => by cases h
  | .letNew _ _ _, _, h => by cases h
  | .letExpr _ _ _, _, h => by cases h
  | .letVar _ _ _, _, h => by cases h
  | .ite _ _ _, _, h => by cases h
  | .while _ _, _, h => by cases h
  | .letcall _ _ _ _ _, _, h => by cases h

theorem SK.stmt_skip {s : SK} (h : s.stmt = .skip) : s = .skip := by
  cases s <;> simp [SK.stmt] at h ⊢

/-- `p` is the journal operations of one way through `s`. -/
inductive LowK (P : Prog) : SK → List D.JOp → Prop
  | skip : LowK P .skip []
  | seq {a b : SK} {p q : List D.JOp} : LowK P a p → LowK P b q → LowK P (.seq a b) (p ++ q)
  | letNew {x : Var} {t : Ty} {s : SK} {p : List D.JOp} :
      LowK P s p → LowK P (.letNew x t s) (.new x :: (p ++ [.drop x, .off x]))
  | letExpr {x : Var} {e : Expr} {s : SK} {p : List D.JOp} :
      LowK P s p → LowK P (.letExpr x e s) (.put x :: (p ++ [.drop x, .off x]))
  | letVar {x y : Var} {s : SK} {p : List D.JOp} :
      LowK P s p → LowK P (.letVar x y s) (.copy x y :: .off y :: (p ++ [.drop x, .off x]))
  | scope {x : Var} {s : SK} {p : List D.JOp} :
      LowK P s p → LowK P (.scope x s) (p ++ [.drop x, .off x])
  | iteT {c : Expr} {a b : SK} {p : List D.JOp} : LowK P a p → LowK P (.ite c a b) p
  | iteF {c : Expr} {a b : SK} {p : List D.JOp} : LowK P b p → LowK P (.ite c a b) p
  | whileExit {c : Expr} {s : SK} : LowK P (.while c s) []
  | whileRound {c : Expr} {s : SK} {p q : List D.JOp} :
      LowK P s p → LowK P (.while c s) q → LowK P (.while c s) (p ++ q)
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {q : List D.JOp} :
      P[f]? = some fn → LowK P k q →
      LowK P (.letcall x f args rs k)
        (sinkOpsR fn.params args rs ++ .panicPt :: (resOps fn.resOwn x ++ (q ++ [.drop x, .off x])))
  | mid {x : Var} {fn : Fn} {M : Mem} {c : Stmt} {k : SK} {q : List D.JOp} :
      LowK P k q →
      LowK P (.mid x fn M c k) (.panicPt :: (resOps fn.resOwn x ++ (q ++ [.drop x, .off x])))

/-- Every body whose calls name functions has a way through it. -/
theorem LowK.exists {P : Prog} {R : List Var} : ∀ s : SK, s.Calls P R → ∃ p, LowK P s p
  | .skip, _ => ⟨_, .skip⟩
  | .seq a b, h => by
    obtain ⟨p, hp⟩ := LowK.exists a h.1
    obtain ⟨q, hq⟩ := LowK.exists b h.2
    exact ⟨_, .seq hp hq⟩
  | .letNew _ _ s, h => by obtain ⟨p, hp⟩ := LowK.exists s h; exact ⟨_, .letNew hp⟩
  | .letExpr _ _ s, h => by obtain ⟨p, hp⟩ := LowK.exists s h; exact ⟨_, .letExpr hp⟩
  | .letVar _ _ s, h => by obtain ⟨p, hp⟩ := LowK.exists s h; exact ⟨_, .letVar hp⟩
  | .scope _ s, h => by obtain ⟨p, hp⟩ := LowK.exists s h; exact ⟨_, .scope hp⟩
  | .ite _ a _, h => by obtain ⟨p, hp⟩ := LowK.exists a h.1; exact ⟨_, .iteT hp⟩
  | .while _ _, _ => ⟨_, .whileExit⟩
  | .letcall _ _ _ _ k, h => by
    obtain ⟨⟨fn, hf⟩, -, -, hk⟩ := h
    obtain ⟨q, hq⟩ := LowK.exists k hk
    exact ⟨_, .letcall hf hq⟩
  | .mid _ _ _ _ k, h => by obtain ⟨q, hq⟩ := LowK.exists k h; exact ⟨_, .mid hq⟩

/-- A run the checker accepts accepts each of its prefixes. -/
theorem runJCPre_prefix {a b : List D.JOp} {st : D.JState}
    (h : D.runJCPre (a ++ b) st = true) : D.runJCPre a st = true := by
  induction a generalizing st with
  | nil => rfl
  | cons o os ih =>
    simp only [List.cons_append, D.runJCPre] at h ⊢
    cases hs : D.stepJC st o with
    | none => rw [hs] at h; cases h
    | some s1 => rw [hs] at h; exact ih h

/-- **The caller's relation to its frame**: off a call, `FrameRelR` at the
    store; while a call runs, `FrameRelR` at the call's start and `MidCall`
    at the store, the result binding owning nothing at the start, and
    tracked through the call (`XInv`). -/
def RelK (S R : List Var) (s : SK) (m : Mem) (st : D.JState) (ownMap : Nat → List Nat) : Prop :=
  match s.call? with
  | none => FrameRelR S R m st ownMap
  | some (x, fn, M, c) =>
      FrameRelR S R M st ownMap ∧ MidCall S x M m c ∧ ¬ Owns M x ∧ x ∈ S ∧ (InCall c ∨ c = .skip) ∧
        M.st x = some ⟨fn.resOwn, none⟩ ∧ XInv M x fn m c

/-- Waiting orphans are reaped before a source statement steps, so no
    orphan waits where `s` steps at source level: off a call, or at a call's
    end. -/
def SK.Settled (s : SK) (m : Mem) : Prop :=
  ∀ q, s.call? = q → (∀ x fn M c, q = some (x, fn, M, c) → c = .skip) → ¬ Orphan m

/-- `tie_lift` for one operation on variables of the frame. -/
theorem lift1 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o : D.Op} (ho : ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat} (hst : D.stepC (scrub R st.fr) st.live o = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o])
    (fun o' ho' y hy hyR => by
      simp only [List.mem_singleton] at ho'; subst ho'; exact hr.disj y hyR (ho y hy))
    (by rw [runOpsC_one]; exact hst) hrel
  exact ⟨st', h1, h2⟩

/-- `tie_lift` for two operations on variables of the frame. -/
theorem lift2 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o1 o2 : D.Op} (ho : ∀ o ∈ [o1, o2], ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat}
    (hst : runOpsC [o1, o2] (scrub R st.fr) st.live = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o1.toJOp, o2.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o1, o2])
    (fun o' ho' y hy hyR => hr.disj y hyR (ho o' ho' y hy)) hst hrel
  exact ⟨st', h1, h2⟩

/-- **One step of a body with calls, with registers.** From a frame related
    to the caller (`RelK`), a step of the body either leaves it unable to end
    normally (`Dead`: the call in flight unwinds), or runs a prefix `ops` of
    one way through it, into a frame related to the body it stepped to. -/
theorem stepK_low {P : Prog} (hP : ProgOK P) {S R : List Var} :
    ∀ (s : SK) {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat},
      Step P m s.stmt (.ok m' s') → s.WF → s.Calls P R → (∀ x ∈ s.vars, x ∈ S) →
      (∀ y ∈ S, y < m.nv) → s.Settled m → MemCodes P m →
      TypedAt P m s.stmt → CatchOK m s.stmt → m.nv ≤ m'.nv → HeapOK m' →
      (∀ p, LowK P s p → D.runJCPre p st = true) → RelK S R s m st ownMap →
      Dead s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.Calls P R ∧ (∀ x ∈ s2.vars, x ∈ S) ∧
        ∃ ops st' ownMap', (∀ p2, LowK P s2 p2 → LowK P s (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK S R s2 m' st' ownMap'
  | .skip, _, _, _, _, _, h, _, _, _, _, hno, _, _, _, _, _, _, _ => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
  | .seq a b, m, m', s', st, ownMap, h, hwf, hcl, hS, hlt, hno, hcd, ht, hck, hnv, hh,
      hsafe, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SK.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SK.vars, hx])
    simp only [SK.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap hs hb _ =>
      subst hA
      cases hq : a.call? with
      | none => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?, hq]))
      | some q => simp [Stmt.src, SK.src_of_call hq] at hs
    | seqSkip =>
      obtain rfl := SK.stmt_skip hA
      refine .inr ⟨b, rfl, SK.WF.of_noMid hwf.2, hcl.2, hSb, [], st, ownMap,
        fun p2 h2 => .seq .skip h2, rfl, ?_⟩
      have hb := SK.call?_of_noMid hwf.2
      simp only [RelK, SK.call?] at hr ⊢
      rw [hb]; exact hr
    | seqL ha' =>
      subst hA
      obtain ⟨q, hq⟩ := LowK.exists (R := R) b hcl.2
      have hsafe' : ∀ p, LowK P a p → D.runJCPre p st = true := fun p hp =>
        runJCPre_prefix (hsafe _ (.seq hp hq))
      rcases stepK_low hP a ha' hwf.1 hcl.1 hSa hlt hno hcd ht.seq hck hnv hh hsafe' hr with
        hd | ⟨a2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.seqL _ hd)
      refine .inr ⟨.seq a2 b, rfl, ⟨hwf2, hwf.2⟩, ⟨hcl2, hcl.2⟩, ?_, ops, st', ow', ?_, hrun, hr'⟩
      · intro x hx
        simp only [SK.vars, List.mem_append] at hx
        exact hx.elim (hS2 x) (hSb x)
      · intro p2 h2
        cases h2 with
        | seq hpa hpb => rw [← List.append_assoc]; exact .seq (hlow _ hpa) hpb
  | .letNew x t body, m, m', s', st, ownMap, h, hwf, hcl, hS, _, hno, _, _, _, _, _, _, hr => by
    have hx : x ∈ S := hS x (by simp [SK.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr.rel hx hnone t
      obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .new x) (by simp [D.Op.slots, hx]) hst hr'
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl,
        fun y hy => hS y (by simpa [SK.vars] using hy), [.new x], st', _,
        fun p2 h2 => by cases h2 with | scope hb => exact .letNew hb, hrun,
        by simp only [RelK, SK.call?, SK.call?_of_noMid hwf]; exact hr2⟩
  | .letExpr x e body, m, m', s', st, ownMap, h, hwf, hcl, hS, _, hno, _, _, _, _, _, _, hr => by
    have hx : x ∈ S := hS x (by simp [SK.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr.rel hx hnone _
      obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl,
        fun y hy => hS y (by simpa [SK.vars] using hy), [.put x], st', _,
        fun p2 h2 => by cases h2 with | scope hb => exact .letExpr hb, hrun,
        by simp only [RelK, SK.call?, SK.call?_of_noMid hwf]; exact hr2⟩
  | .letVar x y body, m, m', s', st, ownMap, h, hwf, hcl, hS, _, hno, _, _, _, _, _, _, hr => by
    have hx : x ∈ S := hS x (by simp [SK.vars])
    have hy : y ∈ S := hS y (by simp [SK.vars])
    have hSc : ∀ z ∈ (SK.scope x body).vars, z ∈ S := fun z hz => hS z (by
      simp only [SK.vars, List.mem_cons] at hz ⊢
      rcases hz with h | h
      · exact Or.inl h
      · exact Or.inr (Or.inr h))
    have hlow : ∀ p2, LowK P (.scope x body) p2 →
        LowK P (.letVar x y body) ([.copy x y, .off y] ++ p2) :=
      fun p2 h2 => by cases h2 with | scope hb => exact .letVar hb
    have hops : ∀ o ∈ [D.Op.copy x y, .off y], ∀ z ∈ o.slots, z ∈ S := by
      intro o ho z hz
      simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
      rcases ho with rfl | rfl <;> simp [D.Op.slots] at hz <;> rcases hz with rfl | rfl <;> assumption
    have hrel : ∀ {st' ow'}, FrameRelR S R m' st' ow' → RelK S R (.scope x body) m' st' ow' :=
      fun h => by simp only [RelK, SK.call?, SK.call?_of_noMid hwf]; exact h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | letv hnone hev =>
      cases hev with
      | moveOwn hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr.rel hx hy hne hnone hyv
        obtain ⟨st', hrun2, hr2⟩ := lift2 hr hops hrun hr'
        exact .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl, hSc, _, st', _,
          hlow, hrun2, hrel hr2⟩
      | copy hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_copy hr.rel hx hy hne hnone hyv
        obtain ⟨st', hrun2, hr2⟩ := lift2 hr hops hrun hr'
        exact .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl, hSc, _, st', _,
          hlow, hrun2, hrel hr2⟩
  | .scope x body, m, m', s', st, ownMap, h, hwf, hcl, hS, hlt, hno, hcd, ht, hck, hnv, hh,
      hsafe, hr => by
    have hx : x ∈ S := hS x (by simp [SK.vars])
    have hSb : ∀ z ∈ body.vars, z ∈ S := fun z hz => hS z (by simp [SK.vars, hz])
    simp only [SK.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | scopeSkip hst hd =>
      obtain rfl := SK.stmt_skip hB
      obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr.rel hx hst hd
      obtain ⟨st', hrun2, hr2⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
        (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
      refine .inr ⟨.skip, rfl, trivial, trivial, by simp [SK.vars], _, st', _, ?_, hrun2, hr2⟩
      intro p2 h2
      cases h2
      exact .scope .skip
    | scopeIn hb =>
      subst hB
      have hsafe' : ∀ p, LowK P body p → D.runJCPre p st = true := fun p hp =>
        runJCPre_prefix (hsafe _ (.scope hp))
      rcases stepK_low hP body hb hwf hcl hSb hlt hno hcd ht.scope hck hnv hh hsafe' hr with
        hd | ⟨b2, rfl, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl (.scope _ hd)
      refine .inr ⟨.scope x b2, rfl, hwf2, hcl2, ?_, ops, st', ow', ?_, hrun, hr'⟩
      · intro z hz
        simp only [SK.vars, List.mem_cons] at hz
        exact hz.elim (fun e => e ▸ hx) (hS2 z)
      · intro p2 h2
        cases h2 with
        | scope hb2 => rw [← List.append_assoc]; exact .scope (hlow _ hb2)
  | .ite c a b, m, m', s', st, ownMap, h, hwf, hcl, hS, _, hno, _, _, _, _, _, _, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SK.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SK.vars, hx])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | iteT _ _ =>
      refine .inr ⟨a, rfl, SK.WF.of_noMid hwf.1, hcl.1, hSa, [], st, ownMap,
        fun p2 h2 => .iteT h2, rfl, ?_⟩
      simp only [RelK, SK.call?, SK.call?_of_noMid hwf.1] at hr ⊢; exact hr
    | iteF _ =>
      refine .inr ⟨b, rfl, SK.WF.of_noMid hwf.2, hcl.2, hSb, [], st, ownMap,
        fun p2 h2 => .iteF h2, rfl, ?_⟩
      simp only [RelK, SK.call?, SK.call?_of_noMid hwf.2] at hr ⊢; exact hr
  | .while c body, m, m', s', st, ownMap, h, hwf, hcl, hS, _, hno, _, _, _, _, _, _, hr => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | «while» =>
      refine .inr ⟨.ite c (.seq body (.while c body)) .skip, rfl, ⟨⟨hwf, hwf⟩, trivial⟩, ⟨⟨hcl, hcl⟩, trivial⟩,
        ?_, [], st, ownMap, ?_, rfl, ?_⟩
      · intro x hx
        simp only [SK.vars, List.mem_append, List.not_mem_nil, or_false] at hx
        exact hS x (by simp only [SK.vars]; exact hx.elim id id)
      · intro p2 h2
        cases h2 with
        | iteT h2 =>
          cases h2 with
          | seq hp hq => rw [List.nil_append]; exact .whileRound hp hq
        | iteF h2 => cases h2; exact .whileExit
      · simp only [RelK, SK.call?] at hr ⊢; exact hr
  | .letcall x f args rs k, m, m', s', st, ownMap, h, hwf, hcl, hS, hlt, hno, _hcd, ht,
      _hck, _hnv, _hh, _hsafe, hr => by
    clear _hcd _hck _hsafe
    have hx : x ∈ S := hS x (by simp [SK.vars])
    have hargs : ∀ a ∈ args, a ∈ S := fun a ha => hS a (by simp [SK.vars, ha])
    obtain ⟨-, hlen, hrR, hclk⟩ := hcl
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ (hno _ rfl (by simp [SK.call?]))
    | letcall hf hxn hb =>
      clear _hnv _hh
      rename_i m1 fn
      obtain ⟨st', hrun, hr'⟩ := letcall_frameR hxn hb hlen hrR hargs hlt hr
      refine .inr ⟨.mid x fn (callStart m m1 fn x) (callIn fn args m.nv x) k, rfl, hwf, hclk,
        fun y hy => hS y (by
          simp only [SK.vars, List.mem_cons, List.mem_append] at hy ⊢
          exact hy.elim .inl (fun h => .inr (.inr h))),
        sinkOpsR fn.params args rs, st', ownMap, ?_, hrun, ?_⟩
      · intro p2 h2
        cases h2 with
        | mid hq => exact .letcall hf hq
      · have hnx := callStart_x_not_owns (m := m) (m1 := m1) (fn := fn) (hlt x hx)
        have hxr : x ≠ m.nv + fn.params.length := fun e =>
          Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (hlt x hx) (e ▸ Nat.le_add_right _ _))
        have hio : x ∉ inoutArgs fn.params args := fun hm =>
          hnx (letcall_inout_start ht hf hxn hb (fun a ha => hlt a (hargs a ha)) x hm)
        exact ⟨hr', midCall_start hP ht hf hxn hb hargs hlt, hnx, hx,
          .inl (InCall.callIn _ _ _ _), by simp [callStart, Mem.set, upd_ne _ _ hxr],
          XInv.start (body_src hP hf) (hlt x hx) hio⟩
  | .mid x fn M c k, m, m', s', st, ownMap, h, hwf, hcl, hS, hlt, hno, hcd, ht, hck, hnv, hh,
      hsafe, hr => by
    obtain ⟨hrM, hmc, hnx, hxS, hfc, hMx, hxi⟩ := hr
    rcases hfc with hfc | rfl
    · -- the call runs on
      obtain ⟨c', hs', hc', hmc'⟩ := midCall_stepK hP .hole hfc hcd ht hck h hnv hmc
      simp only [ECtx.plug] at hs'
      subst hs'
      obtain ⟨c'', he, hstc⟩ := callStmt_step h hfc.src
      simp only [Stmt.scope.injEq, Stmt.seq.injEq] at he
      obtain ⟨-, rfl, -⟩ := he
      have hxi' := XInv.step hP hMx hstc hcd ht.scope.seq hck (hlt x hxS) hxi
      rcases hc' with hc' | rfl | hu
      · exact .inr ⟨.mid x fn M c' k, rfl, hwf, hcl, hS, [], st, ownMap,
          fun p2 h2 => by cases h2 with | mid hq => exact .mid hq, rfl,
          hrM, hmc', hnx, hxS, .inl hc', hMx, hxi'⟩
      · exact .inr ⟨.mid x fn M .skip k, rfl, hwf, hcl, hS, [], st, ownMap,
          fun p2 h2 => by cases h2 with | mid hq => exact .mid hq, rfl,
          hrM, hmc', hnx, hxS, .inr rfl, hMx, hxi'⟩
      · exact .inl (Dead.ctx hu.dead .hole)
    · -- the call has returned: its panic point, then the result's `new`
      simp only [SK.stmt] at h
      have hno' := hno _ rfl (by intro _ _ _ _ he; simp only [SK.call?] at he; cases he; rfl)
      cases h with
      | reap hs _ _ => simp [Stmt.src] at hs
      | scopeIn h1 =>
        cases h1 with
        | seqL h2 => cases h2 with | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno'
        | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno'
        | seqSkip =>
          obtain ⟨q, hq⟩ := LowK.exists (R := R) k hcl
          have hpre := hsafe _ (.mid (x := x) (fn := fn) (M := M) (c := .skip) hq)
          obtain ⟨-, hpp, -⟩ := panicPt_of_pre (pre := []) (st0 := st) (by simpa using hpre) rfl hrM
          obtain ⟨st2, hrun2, -, -, ow2, hr2⟩ :=
            midCall_end_res hrM hxS hnx hmc hh hxi.end_owns
          refine .inr ⟨.scope x k, rfl, SK.WF.of_noMid (s := k) hwf, hcl, hS,
            .panicPt :: resOps fn.resOwn x, st2, ow2, ?_, ?_, ?_⟩
          · intro p2 h2
            cases h2 with
            | scope hb => simp only [List.cons_append]; exact .mid hb
          · show runJOps ([.panicPt] ++ resOps fn.resOwn x) st = some st2
            rw [runJOps_append, hpp]; exact hrun2
          · simp only [RelK, SK.call?, SK.call?_of_noMid hwf]; exact hr2

/-- **A whole run of a body with calls** (`Steps0`) runs one whole way
    through its lowering between related frames. `I` is what A2's side keeps
    over each step (the typing, the stores' codes). No orphan waits at any
    store of the run if none waits at its start: without the sweep, no step
    marks a block dead (`A2.Step.noOrphan`). The run's frames stay safe by the
    checker's verdict, carried along each step's operations
    (`runJCPre_after`). A call that unwinds cannot end the run (`Dead`). -/
theorem stepsK0_low {P : Prog} (hP : ProgOK P) {S R : List Var} (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ TypedAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) → ¬ Orphan m →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P R → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat},
      (∀ p, LowK P s p → D.runJCPre p st = true) → RelK S R s m st ownMap →
      ∃ p st' ownMap', LowK P s p ∧ runJOps p st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R0 at h
  induction h with
  | refl =>
    intro _ s hs _ _ _ _ st ownMap _ hr
    cases hR
    obtain rfl := SK.stmt_skip hs
    exact ⟨[], st, ownMap, .skip, rfl, hr⟩
  | @step m1 m2 t1 t2 _ hst hrest ih =>
    intro hno0 s hs hIs hwf hcl hS st ownMap hsafe hr
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    have hno : s.Settled m1 := fun _ _ _ => hno0
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low hP s hst hwf hcl hS hlt hno hcd ht hck hnv hh hsafe hr with
      hd | ⟨s2, rfl, hwf2, hcl2, hS2, ops, st1, ow1, hlow, hrun, hr1⟩
    · subst hR
      exact absurd rfl (Dead.steps0 hrest hd).ne_skip
    have hsafe2 : ∀ p, LowK P s2 p → D.runJCPre p st1 = true := fun p hp =>
      runJCPre_after (hsafe _ (hlow _ hp)) hrun
    obtain ⟨p2, st', ow', hp2, hrun2, hr'⟩ :=
      ih hR (Step.noOrphan hst hno0) s2 rfl (hpres _ _ _ _ hIs hst) hwf2 hcl2 hS2 hsafe2 hr1
    refine ⟨ops ++ p2, st', ow', hlow _ hp2, ?_, hr'⟩
    rw [runJOps_append, hrun]
    exact hrun2
  | panic => cases hR

end D.Tie
