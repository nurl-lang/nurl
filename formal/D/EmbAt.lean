module

public import D.EmbRun
public import D.ResHand

@[expose] public section

/-!
# A certificate's record, run at a call's frame (AGORA-1199, step b)

A2 runs a call of `fn` as its body inside its parameters' scopes with every
variable renamed by `callRen`: a parameter passed `inout` is the caller's
argument, every other variable `v` is `base + v`, `base` the frame's
(`A2.Step.call`). `FnEmb.ok_run` runs the record of the body as written, at
base `0`. Here the record is run renamed.

A renaming of the body is a renaming of its graph: the graph read through
the record's map and then through the renaming is the body's graph read
through the renamed map. Every relation the run theorem takes of the record
(`EmbE`, the walks, the shadows, the calls) holds renamed, by a bijection of
the slots, which pulls back every journal state (`pullSt`): `ShRun` speaks of
every state, and only a bijection reaches each. A renaming injective on the
finitely many variables that matter is extended to one (`swps_ext`), as a
product of swaps.
-/

namespace D.Tie

open A2 A3

/-! ## Bijections of the slots -/

/-- `β` is a bijection of the slots, `γ` its inverse. -/
structure Bij (β γ : Nat → Nat) : Prop where
  l : ∀ x, γ (β x) = x
  r : ∀ x, β (γ x) = x

theorem Bij.inj {β γ : Nat → Nat} (h : Bij β γ) : D.SlotInj β := fun a b e => by
  rw [← h.l a, e, h.l b]

theorem Bij.symm {β γ : Nat → Nat} (h : Bij β γ) : Bij γ β := ⟨h.r, h.l⟩

/-- The swap of `a` and `b`. -/
def swp (a b x : Nat) : Nat := if x = a then b else if x = b then a else x

theorem swp_swp (a b x : Nat) : swp a b (swp a b x) = x := by
  unfold swp
  by_cases h1 : x = a
  · subst h1
    by_cases h2 : b = x
    · subst h2; simp
    · simp [h2]
  · by_cases h2 : x = b
    · subst h2; simp [h1]
    · simp [h1, h2]

/-- Swaps, the first first. -/
def swps : List (Nat × Nat) → Nat → Nat
  | [], x => x
  | p :: L, x => swps L (swp p.1 p.2 x)

theorem swps_append (L : List (Nat × Nat)) (p : Nat × Nat) (x : Nat) :
    swps (L ++ [p]) x = swp p.1 p.2 (swps L x) := by
  induction L generalizing x with
  | nil => rfl
  | cons q L ih => exact ih _

theorem swps_l : ∀ (L : List (Nat × Nat)) (x : Nat), swps L.reverse (swps L x) = x
  | [], _ => rfl
  | p :: L, x => by
    simp only [List.reverse_cons, swps_append, swps]
    rw [swps_l L, swp_swp]

/-- Swaps are a bijection: undone in reverse. -/
theorem swps_bij (L : List (Nat × Nat)) : Bij (swps L) (swps L.reverse) :=
  ⟨swps_l L, fun x => by simpa using swps_l L.reverse x⟩

/-- **A renaming injective on a list of slots is a bijection's there.** -/
theorem swps_ext (f : Nat → Nat) :
    ∀ (D : List Nat), (∀ a ∈ D, ∀ b ∈ D, f a = f b → a = b) → ∃ L, ∀ v ∈ D, swps L v = f v
  | [], _ => ⟨[], fun _ h => nomatch h⟩
  | d :: D, hf => by
    obtain ⟨L, hL⟩ := swps_ext f D (fun a ha b hb => hf a (.tail _ ha) b (.tail _ hb))
    by_cases hd : d ∈ D
    · exact ⟨L, fun v hv => by
        rcases List.mem_cons.mp hv with rfl | hv
        · exact hL v hd
        · exact hL v hv⟩
    · refine ⟨L ++ [(swps L d, f d)], fun v hv => ?_⟩
      rw [swps_append]
      rcases List.mem_cons.mp hv with rfl | hv
      · simp [swp]
      · have h1 : swps L v ≠ swps L d := fun e => hd ((swps_bij L).inj _ _ e ▸ hv)
        have h2 : f v ≠ f d := fun e => hd (hf v (.tail _ hv) d (.head _) e ▸ hv)
        rw [hL v hv] at h1 ⊢
        simp [swp, h1, h2]

/-! ## Journal states, pulled back -/

/-- The state whose slot `x` is `b`'s `β x`, its journal renamed back. -/
def pullSt (β γ : Nat → Nat) (b : D.JState) : D.JState :=
  ⟨⟨fun x => b.fr.val (β x), fun x => b.fr.flg (β x), b.fr.next⟩, b.live, b.lentB,
    b.jr.map (D.renP γ)⟩

theorem renP_comp {β γ : Nat → Nat} (h : Bij β γ) (l : List (D.Slot × D.Slot)) :
    (l.map (D.renP γ)).map (D.renP β) = l := by
  rw [List.map_map]
  conv => rhs; rw [← List.map_id l]
  exact List.map_congr_left (fun p _ => by simp [D.renP, h.r])

theorem renP_comp' {β γ : Nat → Nat} (h : Bij β γ) (l : List (D.Slot × D.Slot)) :
    (l.map (D.renP β)).map (D.renP γ) = l := renP_comp h.symm l

/-- Every state is a renamed one, through a bijection. -/
theorem pull_ren {β γ : Nat → Nat} (h : Bij β γ) (b : D.JState) : D.RenSt β (pullSt β γ b) b :=
  ⟨fun _ => rfl, fun _ => rfl, rfl, rfl, rfl, (renP_comp h b.jr).symm⟩

/-- A run renamed is the run, renamed. -/
theorem runJOps_ren {φ : D.Slot → D.Slot} (hφ : D.SlotInj φ) :
    ∀ (os : List D.JOp) {st st' : D.JState}, D.RenSt φ st st' →
      D.StepRen φ (runJOps os st) (runJOps (os.map (D.JOp.ren φ)) st')
  | [], _, _, h => h
  | o :: os, st, st', h => by
    have hs := D.stepJC_ren hφ h o
    simp only [List.map, runJOps]
    revert hs
    cases D.stepJC st o <;> cases D.stepJC st' (o.ren φ) <;> intro hs
    · trivial
    · exact hs.elim
    · exact hs.elim
    · exact runJOps_ren hφ os hs

theorem runJOps_ren_some {φ : D.Slot → D.Slot} (hφ : D.SlotInj φ) {os : List D.JOp}
    {st st' b : D.JState} (h : D.RenSt φ st st') (hr : runJOps (os.map (D.JOp.ren φ)) st' = some b) :
    ∃ a, runJOps os st = some a ∧ D.RenSt φ a b := by
  have := runJOps_ren hφ os h
  rw [hr] at this
  revert this
  cases runJOps os st <;> intro this
  · exact this.elim
  · exact ⟨_, rfl, this⟩

theorem runJOps_ren_some' {φ : D.Slot → D.Slot} (hφ : D.SlotInj φ) {os : List D.JOp}
    {st st' a : D.JState} (h : D.RenSt φ st st') (hr : runJOps os st = some a) :
    ∃ b, runJOps (os.map (D.JOp.ren φ)) st' = some b ∧ D.RenSt φ a b := by
  have := runJOps_ren hφ os h
  rw [hr] at this
  revert this
  cases runJOps (os.map (D.JOp.ren φ)) st' <;> intro this
  · exact this.elim
  · exact ⟨_, rfl, this⟩

theorem mem_map_bij {β γ : Nat → Nat} (h : Bij β γ) {K : List Nat} {x : Nat} :
    β x ∈ K.map β ↔ x ∈ K := by
  constructor
  · intro hx
    obtain ⟨y, hy, e⟩ := List.mem_map.mp hx
    rw [h.inj _ _ e] at hy; exact hy
  · exact List.mem_map_of_mem

theorem Ag.pull {β γ : Nat → Nat} (h : Bij β γ) {J : Bool} {K : List D.Slot}
    {a0 b0 a b : D.JState} (ha : D.RenSt β a0 a) (hb : D.RenSt β b0 b)
    (hag : Ag J (K.map β) a b) : Ag J K a0 b0 where
  live := by rw [← ha.live, ← hb.live, hag.live]
  lentB := by rw [← ha.lentB, ← hb.lentB, hag.lentB]
  next := by rw [← ha.next, ← hb.next, hag.next]
  val x hx := by rw [← ha.val, ← hb.val]; exact hag.val _ (fun e => hx ((mem_map_bij h).mp e))
  flg x hx := by rw [← ha.flg, ← hb.flg]; exact hag.flg _ (fun e => hx ((mem_map_bij h).mp e))
  jr hJ := by
    have e := hag.jr hJ
    rw [ha.jr, hb.jr] at e
    rw [← renP_comp' h a0.jr, ← renP_comp' h b0.jr, e]

theorem Ag.push {β γ : Nat → Nat} (h : Bij β γ) {J : Bool} {K : List D.Slot}
    {a0 b0 a b : D.JState} (ha : D.RenSt β a0 a) (hb : D.RenSt β b0 b)
    (hag : Ag J K a0 b0) : Ag J (K.map β) a b where
  live := by rw [ha.live, hb.live, hag.live]
  lentB := by rw [ha.lentB, hb.lentB, hag.lentB]
  next := by rw [ha.next, hb.next, hag.next]
  val x hx := by
    rw [← h.r x, ha.val, hb.val]
    exact hag.val _ (fun e => hx (by rw [← h.r x]; exact List.mem_map_of_mem e))
  flg x hx := by
    rw [← h.r x, ha.flg, hb.flg]
    exact hag.flg _ (fun e => hx (by rw [← h.r x]; exact List.mem_map_of_mem e))
  jr hJ := by rw [ha.jr, hb.jr, hag.jr hJ]

theorem Off.pull {β : Nat → Nat} {Z : List D.Slot} {a0 a : D.JState} (ha : D.RenSt β a0 a)
    (h : Off (Z.map β) a) : Off Z a0 := fun x hx => by
  rw [← ha.flg]; exact h _ (List.mem_map_of_mem hx)

theorem Off.push {β : Nat → Nat} {Z : List D.Slot} {a0 a : D.JState}
    (ha : D.RenSt β a0 a) (h : Off Z a0) : Off (Z.map β) a := fun x hx => by
  obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hx
  rw [ha.flg]; exact h y hy

/-! ## The record's relations, renamed -/

/-- A promise renamed. -/
def SZ.ren (β : Nat → Nat) (K : SZ) : SZ := (K.1.map β, K.2.map β)

/-- **A shadow, renamed by a bijection.** -/
theorem ShRun.ren {β γ : Nat → Nat} (h : Bij β γ) {J : Bool} {A B : SZ} {p q : List D.JOp}
    (hs : ShRun J A p q B) :
    ShRun J (A.ren β) (p.map (D.JOp.ren β)) (q.map (D.JOp.ren β)) (B.ren β) := by
  intro a b a' b' hag hoff hp hq hf
  have ha := pull_ren h a
  have hb := pull_ren h b
  obtain ⟨a0', hp0, ha'⟩ := runJOps_ren_some h.inj ha hp
  obtain ⟨b0', hq0, hb'⟩ := runJOps_ren_some h.inj hb hq
  have hf0 : D.runJCPreF q (pullSt β γ b) = true := by
    rw [← runJCPreF_ren h.inj q hb]; exact hf
  obtain ⟨hag', hoff'⟩ := hs _ _ _ _ (hag.pull h ha hb) (hoff.pull ha) hp0 hq0 hf0
  exact ⟨hag'.push h ha' hb', hoff'.push ha'⟩

theorem SZ.le.ren {β : Nat → Nat} {x y : SZ} (h : SZ.le x y) : SZ.le (x.ren β) (y.ren β) := by
  refine ⟨fun s hs => ?_, fun s hs => ?_⟩
  · obtain ⟨t, ht, rfl⟩ := List.mem_map.mp hs; exact List.mem_map_of_mem (h.1 t ht)
  · obtain ⟨t, ht, rfl⟩ := List.mem_map.mp hs; exact List.mem_map_of_mem (h.2 t ht)

theorem cfg_ren_get {φ : D.Slot → D.Slot} {cfg : D.CFG} {i : Nat} {b : D.Block}
    (h : cfg[i]? = some b) : (cfg.ren φ)[i]? = some (b.ren φ) := by
  simp [D.CFG.ren, List.getElem?_map, h]

/-- A walk, renamed. -/
theorem Walk.ren {φ : D.Slot → D.Slot} {cfg : D.CFG} {A B : Nat × Nat} {q : List D.JOp}
    (h : Walk cfg A q B) : Walk (cfg.ren φ) A (q.map (D.JOp.ren φ)) B := by
  induction h with
  | refl => exact .refl
  | op hb ho _ ih =>
    exact .op (cfg_ren_get hb) (by simp [D.Block.ren, List.getElem?_map, ho]) ih
  | edge hb hk hj hbj _ ih =>
    exact .edge (cfg_ren_get hb) (by simp [D.Block.ren, hk]) (by simpa [D.Block.ren] using hj)
      (cfg_ren_get hbj) ih

theorem AtEq.ren {φ : D.Slot → D.Slot} {cfg : D.CFG} {A B : Nat × Nat} (h : AtEq cfg A B) :
    AtEq (cfg.ren φ) A B := by
  rcases h with h | ⟨a, b, ha, hb, h1, h2, h3, h4, h5, h6⟩
  · exact .inl h
  · refine .inr ⟨a.ren φ, b.ren φ, cfg_ren_get ha, cfg_ren_get hb, h1, h2, h3, ?_, ?_, ?_⟩
    · simpa [D.Block.ren] using h4
    · simpa [D.Block.ren] using h5
    · simp only [D.Block.ren, ← List.map_drop, h6]

/-! ## The body, renamed -/

def Lend.ren (β : Var → Var) : Lend → Lend
  | .view y => .view (β y)
  | .fst y => .fst (β y)
  | .snd y => .snd (β y)
  | .borrow y => .borrow (β y)
  | .at y i => .at (β y) (i.rename β)
  | .sat y i => .sat (β y) (i.rename β)
  | .getl y => .getl (β y)
  | .getr y => .getr (β y)
  | .slit bs => .slit bs

theorem Lend.rhs_ren (β : Var → Var) (l : Lend) : (l.ren β).rhs = l.rhs.rename β := by
  cases l <;> rfl

def Make.ren (β : Var → Var) : Make → Make
  | .pair y z => .pair (β y) (β z)
  | .pack fs te ms y cs => .pack fs te ms (β y) (cs.map (fun c => (β c.1, c.2)))
  | .inl y b => .inl (β y) b
  | .inr a y => .inr a (β y)

theorem Make.rhs_ren (β : Var → Var) (mk : Make) : (mk.ren β).rhs = mk.rhs.rename β := by
  cases mk <;> rfl

theorem Make.args_ren (β : Var → Var) (mk : Make) : (mk.ren β).args = mk.args.map β := by
  cases mk <;> rfl

/-- A body with its variables renamed. -/
def DtorC.ren {x : Var} (β : Var → Var) : DtorC x → DtorC (β x)
  | .scope b => .scope (b.rename β)
  | .scopeD f b => .scopeD f (b.rename β)
  | .unw c => .unw (c.ren β)

theorem DtorC.stmt_ren {x : Var} (β : Var → Var) :
    ∀ c : DtorC x, (c.ren β).stmt = c.stmt.rename β
  | .scope _ => rfl
  | .scopeD _ _ => rfl
  | .unw c => by simp [DtorC.ren, DtorC.stmt, Stmt.rename, DtorC.stmt_ren β c]

def SK.ren (β : Var → Var) : SK → SK
  | .skip => .skip
  | .seq a b => .seq (a.ren β) (b.ren β)
  | .letNew x t s => .letNew (β x) t (s.ren β)
  | .letUndef x t s => .letUndef (β x) t (s.ren β)
  | .letExpr x e s => .letExpr (β x) (e.rename β) (s.ren β)
  | .letLend x l s => .letLend (β x) (l.ren β) (s.ren β)
  | .letMake x mk s => .letMake (β x) (mk.ren β) (s.ren β)
  | .letVar x y s => .letVar (β x) (β y) (s.ren β)
  | .scope x s => .scope (β x) (s.ren β)
  | .rbind p s => .rbind (β p) (s.ren β)
  | .ite c a b => .ite (c.rename β) (a.ren β) (b.ren β)
  | .while c s => .while (c.rename β) (s.ren β)
  | .letcall x f args rs k => .letcall (β x) f (args.map β) (rs.map β) (k.ren β)
  | .callc x c j σ zs rs k => .callc (β x) (β c) j σ (zs.map β) (rs.map β) (k.ren β)
  | .mid x fn M w c k =>
      .mid (β x) fn M (w.map (fun hp => (hp.1.map β, β hp.2))) (c.rename β) (k.ren β)
  | .wrapEnd hd rb b => .wrapEnd (hd.map β) (rb.map β) (b.ren β)
  | .dtor M c k => .dtor M (c.rename β) (k.ren β)
  | .block s => .block (s.ren β)
  | .exit n => .exit n
  | .assignExpr x e => .assignExpr (β x) (e.rename β)
  | .assignVar x y => .assignVar (β x) (β y)
  | .loop s => .loop (s.ren β)
  | .push x y => .push (β x) (β y)
  | .free x r => .free (β x) (β r)
  | .edit b x e => .edit b (β x) (e.rename β)
  | .letChanNew q k p x el s => .letChanNew (β q) (β k) (β p) (β x) el (s.ren β)
  | .chanNewMid stg q k p x el M c s =>
      .chanNewMid stg (β q) (β k) (β p) (β x) el M (c.map (Stmt.rename β)) (s.ren β)
  | .letChanSend x a y s => .letChanSend (β x) (β a) (β y) (s.ren β)
  | .letChanRecv x w a s => .letChanRecv (β x) w (β a) (s.ren β)
  | .letChanClose x a s => .letChanClose (β x) (β a) (s.ren β)
  | .letdMake x f mk s => .letdMake (β x) f (mk.ren β) (s.ren β)
  | .letdVar x f y s => .letdVar (β x) f (β y) (s.ren β)
  | .scopeD x f s => .scopeD (β x) f (s.ren β)
  | .dtorEnd x M c => .dtorEnd (β x) M (c.ren β)
  | .panic => .panic

theorem SK.stmt_ren (β : Var → Var) : ∀ s : SK, (s.ren β).stmt = s.stmt.rename β := by
  intro s
  have fold_ren : ∀ (cs : List Stmt) (r : Stmt),
      (cs.map (Stmt.rename β)).foldr Stmt.seq (r.rename β) = (cs.foldr Stmt.seq r).rename β := by
    intro cs r
    induction cs with
    | nil => rfl
    | cons d ds ih => simp only [List.map_cons, List.foldr_cons, Stmt.rename, ih]
  induction s with
  | chanNewMid stg q k p x el M c s ih =>
    cases stg with
    | zero =>
      simp only [SK.ren, SK.stmt, Stmt.rename]
      rw [← fold_ren]; simp [Stmt.rename, Rhs.rename, ih]
    | succ n =>
      cases n with
      | zero =>
        simp only [SK.ren, SK.stmt, Stmt.rename]
        rw [← fold_ren]; simp [Stmt.rename, Rhs.rename, Expr.rename, ih]
      | succ n' =>
        cases n' with
        | zero =>
          simp only [SK.ren, SK.stmt, Stmt.rename]
          rw [← fold_ren]; simp [Stmt.rename, Rhs.rename, ih]
        | succ _ =>
          simp only [SK.ren, SK.stmt, Stmt.rename]
          rw [← fold_ren]; simp [Stmt.rename, Rhs.rename, ih]
  | mid x fn M w c k ih =>
    rcases w with _ | ⟨h, p⟩ <;> simp_all [SK.ren, SK.stmt, callWrap, Stmt.rename]
  | wrapEnd hd rb b ih =>
    rcases rb with _ | p <;> simp_all [SK.ren, SK.stmt, Stmt.rename]
  | _ => simp_all [SK.ren, SK.stmt, Stmt.rename, Rhs.rename, Expr.rename, Lend.rhs_ren, Make.rhs_ren, DtorC.stmt_ren]

theorem SK.vars_ren (β : Var → Var) : ∀ s : SK, (s.ren β).vars = s.vars.map β := by
  intro s
  induction s <;>
    simp_all [SK.ren, SK.vars, Edit.vars_rename, Make.args_ren, List.map_append]

theorem SK.ovars_ren (P : Prog) (β : Var → Var) :
    ∀ s : SK, (s.ren β).ovars P = (s.ovars P).map β := by
  intro s
  induction s with
  | letcall x f args rs k ih =>
    simp only [SK.ren, SK.ovars, ih, List.map_cons, List.map_append]
    congr 2
    split <;> simp [sinkArgs_map]
  | callc x c j σ zs rs k ih =>
    simp only [SK.ren, SK.ovars, ih, List.map_cons, List.map_append]
    congr 2
    split <;> simp [sinkArgs_map]
  | _ => simp_all [SK.ren, SK.ovars, Edit.vars_rename, Make.args_ren, List.map_append]

theorem SK.noMid_ren (β : Var → Var) : ∀ s : SK, (s.ren β).noMid ↔ s.noMid := by
  intro s
  induction s <;> simp_all [SK.ren, SK.noMid]

theorem SK.noNormal_ren (β : Var → Var) : ∀ s : SK, (s.ren β).noNormal = s.noNormal := by
  intro s
  induction s <;> simp_all [SK.ren, SK.noNormal]

theorem nodup_map_inj {β : Nat → Nat} (hβ : D.SlotInj β) :
    ∀ {l : List Nat}, l.Nodup → (l.map β).Nodup
  | [], _ => List.nodup_nil
  | a :: l, h => by
    rw [List.nodup_cons] at h
    rw [List.map_cons, List.nodup_cons]
    refine ⟨fun hm => h.1 ?_, nodup_map_inj hβ h.2⟩
    obtain ⟨b, hb, e⟩ := List.mem_map.mp hm
    rw [← hβ _ _ e]; exact hb

theorem SK.hlVars_ren (β : Var → Var) : ∀ s : SK, (s.ren β).hlVars = s.hlVars.map β := by
  intro s
  induction s with
  | letChanNew _ _ _ x el s ih | chanNewMid _ _ _ _ x el _ _ s ih =>
    simp only [SK.ren, SK.hlVars, ih]
    cases el.isHeapless <;> simp
  | _ => simp_all [SK.ren, SK.hlVars, List.map_append]

theorem SK.CallsHl.ren {β : Var → Var} (hβ : D.SlotInj β) {P : Prog} {S R : List Var}
    {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x) :
    ∀ {s : SK} {hl : List Var}, s.CallsHl P S R own hl →
      (s.ren β).CallsHl P (S.map β) (R.map β) own' (hl.map β)
  | .skip, _, h | .exit _, _, h | .panic, _, h => h
  | .push _ y, _, h => by show own' (β y) = false; rw [hown]; exact h
  | .free x _, _, h => ⟨by show own' (β x) = true; rw [hown]; exact h.1, List.mem_map_of_mem h.2⟩
  | .edit _ _ e, _, h => by
    cases e with
    | push y => show own' (β y) = false; rw [hown]; exact h
    | trunc _ => exact trivial
    | set _ y => show own' (β y) = false; rw [hown]; exact h
  | .seq a b, hl, ⟨ha, hb, hdis⟩ =>
    ⟨SK.CallsHl.ren hβ hown ha, SK.CallsHl.ren hβ hown hb, fun v hv hvb => by
      rw [SK.hlVars_ren] at hv; rw [SK.vars_ren] at hvb
      obtain ⟨v0, hv0, rfl⟩ := List.mem_map.mp hv
      obtain ⟨v1, hv1, he⟩ := List.mem_map.mp hvb
      exact hdis v0 hv0 (hβ _ _ he ▸ hv1)⟩
  | .ite _ a b, _, h => ⟨SK.CallsHl.ren hβ hown h.1, SK.CallsHl.ren hβ hown h.2⟩
  | .letNew x _ s, _, ⟨h1, h2, h3⟩ | .letUndef x _ s, _, ⟨h1, h2, h3⟩ | .letExpr x _ s, _, ⟨h1, h2, h3⟩
  | .letLend x _ s, _, ⟨h1, h2, h3⟩ | .letChanClose x _ s, _, ⟨h1, h2, h3⟩ =>
    ⟨by rw [hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown h3⟩
  | .letMake x mk s, _, ⟨h1, h2, h3, h4⟩ =>
    ⟨by rw [hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     fun y hy => by
      rw [Make.args_ren] at hy
      obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
      rw [hown]; exact h3 y0 h0,
     SK.CallsHl.ren hβ hown h4⟩
  | .letdMake x _ mk s, _, ⟨h2, h3, h4⟩ =>
    ⟨fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     fun y hy => by
      rw [Make.args_ren] at hy
      obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
      rw [hown]; exact h3 y0 h0,
     SK.CallsHl.ren hβ hown h4⟩
  | .letdVar x _ y s, _, ⟨h1, h2, h3⟩ =>
    ⟨by rw [hown, hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown h3⟩
  | .scopeD _ _ s, _, h => SK.CallsHl.ren hβ hown (s := s) h
  | .dtorEnd _ _ _, _, _ => trivial
  | .letVar x y s, _, ⟨h1, h2, h3⟩ =>
    ⟨by rw [hown, hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown h3⟩
  | .scope _ s, _, h | .rbind _ s, _, h | .block s, _, h | .dtor _ _ s, _, h =>
    SK.CallsHl.ren hβ hown (s := s) h
  | .while _ s, _, ⟨hs, hdis⟩ | .loop s, _, ⟨hs, hdis⟩ =>
    ⟨SK.CallsHl.ren hβ hown hs, fun v hv hvs => by
      rw [SK.hlVars_ren] at hv; rw [SK.vars_ren] at hvs
      obtain ⟨v0, hv0, rfl⟩ := List.mem_map.mp hv
      obtain ⟨v1, hv1, he⟩ := List.mem_map.mp hvs
      exact hdis v0 hv0 (hβ _ _ he ▸ hv1)⟩
  | .letcall x f args rs k, hl, h => by
    obtain ⟨hxh, ⟨fn, hf, ho, hsk, hio, hbk⟩, hlen, hn, hR, hk⟩ := h
    refine ⟨fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hxh (hβ _ _ he ▸ hv0),
      ⟨fn, hf, by rw [hown]; exact ho, fun a ha => ?_, fun a ha => ?_, fun p hp a ha hm => by
        rw [List.getElem?_map] at ha
        obtain ⟨a0, h0, rfl⟩ := Option.map_eq_some_iff.mp ha
        obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm
        exact hbk p hp a0 h0 (hβ _ _ he ▸ hv0)⟩,
      by simp [hlen], nodup_map_inj hβ hn, fun r hr => ?_, SK.CallsHl.ren hβ hown hk⟩
    · rw [sinkArgs_map] at ha
      obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
      rw [hown]; exact hsk a0 h0
    · rw [inoutArgsK_map] at ha
      obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
      refine ⟨fun haS => ?_, fun hm => ?_⟩
      · obtain ⟨s0, hs0, he⟩ := List.mem_map.mp haS
        rw [hown]; exact (hio a0 h0).1 (hβ _ _ he ▸ hs0)
      · obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm
        exact (hio a0 h0).2 (hβ _ _ he ▸ hv0)
    · obtain ⟨r0, h0, rfl⟩ := List.mem_map.mp hr; exact List.mem_map_of_mem (hR r0 h0)
  | .callc x c j σ zs rs k, hl, h => by
    obtain ⟨hxh, ⟨sig, hσ, ho, hsk, hio⟩, hlen, hn, hR, hk⟩ := h
    refine ⟨fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hxh (hβ _ _ he ▸ hv0),
      ⟨sig, hσ, by rw [hown]; exact ho, fun a ha => ?_, fun a ha => ?_⟩,
      by simp [hlen], nodup_map_inj hβ hn, fun r hr => ?_, SK.CallsHl.ren hβ hown hk⟩
    · rw [sinkArgs_map] at ha
      obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
      rw [hown]; exact hsk a0 h0
    · rw [inoutArgsK_map] at ha
      obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
      refine ⟨fun haS => ?_, fun hm => ?_⟩
      · obtain ⟨s0, hs0, he⟩ := List.mem_map.mp haS
        rw [hown]; exact (hio a0 h0).1 (hβ _ _ he ▸ hs0)
      · obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm
        exact (hio a0 h0).2 (hβ _ _ he ▸ hv0)
    · obtain ⟨r0, h0, rfl⟩ := List.mem_map.mp hr; exact List.mem_map_of_mem (hR r0 h0)
  | .mid x _ _ w _ k, _, ⟨h1, h2, h3, h4⟩ =>
    ⟨by rw [hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown h3, fun hd q hw hq => by
      rcases w with _ | ⟨hd0, q0⟩
      · cases hw
      · simp only [Option.map_some, Option.some.injEq, Prod.mk.injEq] at hw
        obtain ⟨-, rfl⟩ := hw
        obtain ⟨s0, hs0, he⟩ := List.mem_map.mp hq
        exact h4 hd0 q0 rfl (hβ _ _ he ▸ hs0)⟩
  | .wrapEnd _ rb b, _, ⟨h1, h2⟩ =>
    ⟨fun q hr hq => by
      rcases rb with _ | q0
      · cases hr
      · simp only [Option.map_some, Option.some.injEq] at hr
        subst hr
        obtain ⟨s0, hs0, he⟩ := List.mem_map.mp hq
        exact h1 q0 rfl (hβ _ _ he ▸ hs0),
     SK.CallsHl.ren hβ hown h2⟩
  | .assignExpr x _, _, ⟨h1, h2⟩ =>
    ⟨by show own' (β x) = false; rw [hown]; exact h1, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h2 (hβ _ _ he ▸ hv0)⟩
  | .assignVar x y, _, ⟨h1, h2, h3⟩ =>
    ⟨fun e => h1 (hβ _ _ e), by rw [hown, hown]; exact h2, fun hm => by
      obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact h3 (hβ _ _ he ▸ hv0)⟩
  | .letChanNew q k p x el s, hl, ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hs⟩
  | .chanNewMid _ q k p x el _ _ s, hl, ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hs⟩ =>
    ⟨fun e => hqk (hβ _ _ e), fun e => hqp (hβ _ _ e), fun e => hqx (hβ _ _ e),
     fun e => hkp (hβ _ _ e), fun e => hkx (hβ _ _ e), fun e => hpx (hβ _ _ e),
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hqhl (hβ _ _ he ▸ hv0),
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hkhl (hβ _ _ he ▸ hv0),
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hphl (hβ _ _ he ▸ hv0),
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hxhl (hβ _ _ he ▸ hv0),
     by rw [hown]; exact hoq, by rw [hown]; exact hok, by rw [hown]; exact hop, by rw [hown]; exact hox,
     by
       have hs' := SK.CallsHl.ren hβ hown hs
       by_cases hel : el.isHeapless = true <;> simp [hel] at hs' ⊢ <;> exact hs'⟩
  | .letChanSend x a y s, _, ⟨hox, hoy, hxhl, hs⟩ =>
    ⟨by rw [hown]; exact hox, by rw [hown]; exact hoy,
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hxhl (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown hs⟩
  | .letChanRecv x _ a s, _, ⟨hor, hxhl, hs⟩ =>
    ⟨hor.imp (fun h1 => by rw [hown]; exact h1) (fun h2 => List.mem_map_of_mem h2),
     fun hm => by obtain ⟨v0, hv0, he⟩ := List.mem_map.mp hm; exact hxhl (hβ _ _ he ▸ hv0),
     SK.CallsHl.ren hβ hown hs⟩

theorem SK.Calls.ren {β : Var → Var} (hβ : D.SlotInj β) {P : Prog} {S R : List Var}
    {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x) :
    ∀ {s : SK}, s.Calls P S R own → (s.ren β).Calls P (S.map β) (R.map β) own' :=
  fun h => SK.CallsHl.ren hβ hown h

/-! ## The ideal chunks, renamed -/

theorem endOps_ren {β : Var → Var} {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x)
    (x : Var) : endOps own' (β x) = (endOps own x).map (D.JOp.ren β) := by
  unfold endOps; rw [hown]; split <;> rfl

theorem varOps_ren {β : Var → Var} {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x)
    (x y : Var) : varOps own' (β x) (β y) = (varOps own x y).map (D.JOp.ren β) := by
  unfold varOps; rw [hown]; split <;> rfl

theorem asgOps_ren {β : Var → Var} {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x)
    (x y : Var) : asgOps own' (β x) (β y) = (asgOps own x y).map (D.JOp.ren β) := by
  unfold asgOps; rw [hown]; split <;> rfl

theorem loadsR_ren (β : Var → Var) :
    ∀ (ps : List (PMode × Ty)) (as rs : List Var),
      loadsR ps (as.map β) (rs.map β) = (loadsR ps as rs).map (D.JOp.ren β)
  | (.sink, _) :: ps, a :: as, r :: rs => by
    simp only [List.map_cons, loadsR, List.map_append, loadsR_ren β ps as rs]; rfl
  | (.inp, _) :: ps, _ :: as, _ :: rs => by simp only [List.map_cons, loadsR, loadsR_ren β ps as rs]
  | (.inout _, _) :: ps, _ :: as, _ :: rs => by
    simp only [List.map_cons, loadsR, loadsR_ren β ps as rs]
  | [], _, _ => by simp [loadsR]
  | _ :: _, [], _ => by simp [loadsR]
  | _ :: _, _ :: _, [] => by simp [loadsR]

theorem sinksR_ren (β : Var → Var) :
    ∀ (ps : List (PMode × Ty)) (as rs : List Var),
      sinksR ps (as.map β) (rs.map β) = (sinksR ps as rs).map (D.JOp.ren β)
  | (.sink, _) :: ps, a :: as, r :: rs => by
    simp only [List.map_cons, sinksR, List.map_append, sinksR_ren β ps as rs]; rfl
  | (.inp, _) :: ps, _ :: as, _ :: rs => by simp only [List.map_cons, sinksR, sinksR_ren β ps as rs]
  | (.inout _, _) :: ps, _ :: as, _ :: rs => by
    simp only [List.map_cons, sinksR, sinksR_ren β ps as rs]
  | [], _, _ => by simp [sinksR]
  | _ :: _, [], _ => by simp [sinksR]
  | _ :: _, _ :: _, [] => by simp [sinksR]

theorem callOps_ren {β : Var → Var} {rv rv' : Var → Option Var}
    (hrv : ∀ x, rv' (β x) = (rv x).map β) (fn : Fn) (o : Bool) (x : Var) (args rs : List Var) :
    callOps rv' fn o (β x) (args.map β) (rs.map β) =
      (callOps rv fn o x args rs).map (D.JOp.ren β) := by
  unfold callOps resOpsO
  rw [hrv, loadsR_ren, sinksR_ren]
  cases rv x <;> cases o <;> simp [resOps, resOpsV, resJ, D.JOp.ren]

/-- The blocks around a point, renamed. -/
def XS.ren (β : Var → Var) (Γ : XS) : XS := Γ.map fun t => ⟨t.pos, t.sz.ren β, t.scopes.map β⟩

theorem XS.push_ren (β : Var → Var) (x : Var) : ∀ Γ : XS, XS.push (β x) (Γ.ren β) = (XS.push x Γ).ren β
  | [] => rfl
  | _ :: _ => rfl

theorem tgt_ren (β : Var → Var) (Γ : XS) (n : Nat) :
    tgt (Γ.ren β) n = (tgt Γ n).map fun p => (p.1, p.2.ren β) := by
  unfold tgt XS.ren
  rw [List.getElem?_map]
  cases Γ[n]? <;> rfl

theorem exitOps_ren {β : Var → Var} {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x) :
    ∀ (Γ : XS) (n : Nat), exitOps own' (Γ.ren β) n = (exitOps own Γ n).map (D.JOp.ren β)
  | [], _ => rfl
  | t :: _, 0 => by
    simp only [XS.ren, List.map_cons, exitOps, List.flatMap_map, List.map_flatMap,
      endOps_ren hown]
  | t :: ts, n + 1 => by
    have ih := exitOps_ren hown ts n
    simp only [XS.ren] at ih
    simp only [XS.ren, List.map_cons, exitOps, List.flatMap_map, List.map_flatMap, List.map_append,
      ih, endOps_ren hown]

/-- **The record's placement, renamed by a bijection.** -/
theorem EmbE.ren {β γ : Nat → Nat} (h : Bij β γ) {J : Bool} {P : Prog} {cfg : D.CFG}
    {own own' : Var → Bool} (hown : ∀ x, own' (β x) = own x) {rv rv' : Var → Option Var}
    (hrv : ∀ x, rv' (β x) = (rv x).map β) {Γ : XS} {s : SK} {A C : Nat × Nat} {KA KC : SZ}
    (he : EmbE J P cfg own rv Γ s A KA C KC) :
    EmbE J P (cfg.ren β) own' rv' (Γ.ren β) (s.ren β) A (KA.ren β) C (KC.ren β) := by
  induction he with
  | skip hl => exact .skip hl.ren
  | seq _ _ iha ihb => exact .seq iha ihb
  | letNew hw hs _ ih => exact .letNew hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letUndef hw hs _ ih => exact .letUndef hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letExpr hw hs _ ih => exact .letExpr hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letLend hw hs _ ih => exact .letLend hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letMake hw hs _ ih => exact .letMake hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letChanNew hw hs _ ih => exact .letChanNew hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letChanSend hw hs _ ih => exact .letChanSend hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letChanRecv hw hs _ ih =>
    exact .letChanRecv hw.ren (by
      rw [hown]; split <;> rename_i hox <;> simpa [hox, D.JOp.ren] using hs.ren h) ih
  | letChanClose hw hs _ ih => exact .letChanClose hw.ren (by simpa [D.JOp.ren] using hs.ren h) ih
  | letdMake hw hs _ ih =>
    exact .letdMake hw.ren (by
      rw [hown]; split <;> rename_i hox <;> simpa [hox, D.JOp.ren] using hs.ren h) ih
  | letdVar hw hs _ ih =>
    exact .letdVar hw.ren (by
      simp only [dvarOps, hown]
      split <;> rename_i hox
      · simpa [dvarOps, hox, D.JOp.ren] using hs.ren h
      · rw [varOps_ren hown]; simpa [dvarOps, hox] using hs.ren h) ih
  | scopeD _ hw hs ih =>
    exact .scopeD (by rw [XS.push_ren]; exact ih) hw.ren (by rw [endOps_ren hown]; exact hs.ren h)
  | scopeDX hn _ ih =>
    exact .scopeDX (by rw [SK.noNormal_ren]; exact hn) (by rw [XS.push_ren]; exact ih)
  | letVar hw hs _ ih =>
    exact .letVar hw.ren (by rw [varOps_ren hown]; exact hs.ren h) ih
  | scope _ hw hs ih =>
    exact .scope (by rw [XS.push_ren]; exact ih) hw.ren (by rw [endOps_ren hown]; exact hs.ren h)
  | scopeX hn _ ih =>
    exact .scopeX (by rw [SK.noNormal_ren]; exact hn) (by rw [XS.push_ren]; exact ih)
  | rbind _ hw hs ih => exact .rbind ih hw.ren (by rw [endOps_ren hown]; exact hs.ren h)
  | ite hw1 _ hw2 _ ih1 ih2 => exact .ite hw1.ren ih1 hw2.ren ih2
  | iteP _ ih => exact .iteP ih
  | iteL hn _ ih => exact .iteL hn ih
  | iteL0 _ ih => exact .iteL0 ih
  | «while» hl hw1 _ hw2 ih => exact .while hl.ren hw1.ren ih hw2.ren
  | loop hl hw _ ih => exact .loop hl.ren hw.ren ih
  | letcall hf hw hs _ ih =>
    exact .letcall hf hw.ren (by rw [hown, callOps_ren hrv]; exact hs.ren h) ih
  | callc hσ hw hs _ ih =>
    exact .callc hσ hw.ren (by unfold callcOps at hs ⊢; rw [callOps_ren hrv]; exact hs.ren h) ih
  | block _ ih => exact .block ih
  | exit ht ha hw hs =>
    refine .exit (by rw [tgt_ren, ht]; rfl) ha.ren hw.ren ?_
    rw [exitOps_ren hown]; exact hs.ren h
  | assignExpr hw hs => exact .assignExpr hw.ren (by simpa using hs.ren h)
  | assignVar hw hs => exact .assignVar hw.ren (by rw [asgOps_ren hown]; exact hs.ren h)
  | push hw hs => exact .push hw.ren (by simpa using hs.ren h)
  | free hw hs => exact .free hw.ren (by simpa [freeOps, D.JOp.ren] using hs.ren h)
  | edit hw hs => exact .edit hw.ren (by simpa using hs.ren h)
  | panic => exact .panic

/-! ## The record, run renamed -/

theorem JOp.ren_ren (φ ψ : D.Slot → D.Slot) (o : D.JOp) :
    (o.ren φ).ren ψ = o.ren (fun x => ψ (φ x)) := by
  cases o <;> rfl

theorem CFG.ren_ren (φ ψ : D.Slot → D.Slot) (cfg : D.CFG) :
    (cfg.ren φ).ren ψ = cfg.ren (fun x => ψ (φ x)) := by
  simp only [D.CFG.ren, List.map_map]
  congr 1
  funext b
  simp [D.Block.ren, List.map_map, Function.comp_def, JOp.ren_ren]

/-- An arrival renamed. -/
def arrRen (β : Var → Var) (as : List (Var × Option Var)) : List (Var × Option Var) :=
  as.map fun a => (β a.1, a.2.map β)

theorem arrOps_ren (β : Var → Var) (as : List (Var × Option Var)) :
    (arrRen β as).flatMap arrOps = (as.flatMap arrOps).map (D.JOp.ren β) := by
  induction as with
  | nil => rfl
  | cons a as ih =>
    obtain ⟨p, r⟩ := a
    cases r <;> simp_all [arrRen, arrOps, D.JOp.ren]

theorem sinksOf_ren (β : Var → Var) (as : List (Var × Option Var)) :
    sinksOf (arrRen β as) = (sinksOf as).map β := by
  induction as with
  | nil => rfl
  | cons a as ih =>
    obtain ⟨p, r⟩ := a
    cases r <;> simp_all [arrRen, sinksOf]

/-- **A certificate's record, run renamed by a bijection.** `FnEmb.Holds.sim_args`
    for the body with its variables renamed by `β`: its graph read through the
    map and then `β`, the registers renamed, the store's slots those of the
    renamed body. -/
theorem FnEmb.Holds.sim_ren {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG}
    {maps : List D.SlotMap} {ix : Nat} {fn : Fn} (hH : E.Holds P cfgs maps ix fn)
    (hchk : D.checkCFGs cfgs = true) (hl : maps.all D.Lowers = true)
    {β γ : Nat → Nat} (hβ : Bij β γ) :
    ∃ s f sm as, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      s.noMid ∧ (∀ a ∈ as, a.1 ∈ s.ovars P) ∧ startB fn (ownOf E.own) E.J (s.ovars P) as = true ∧
      ∀ (_hP : ProgOK P) (I : Mem → SK → Prop)
        (_hI : ∀ m s', I m s' → (∀ y ∈ (s.ovars P).map β, y < m.nv) ∧ MemCodes P m ∧
          InvAt P m s'.stmt ∧ CatchOK m s'.stmt)
        (_hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
        (_hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) →
          I m'.sweepD s2)
        {m m' : Mem} (_hrun : Steps P m ((E.run fn).rename β) (.ok m' .skip)) (_hIs : I m (s.ren β))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st (β p) = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q →
          ∀ i ∈ idsAt m (β p), i ∉ idsAt m (β q))
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st (β y) = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st (β y)).isSome = true →
          ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map β) (E.R.map β) m' (regsOff (E.R.map β) (wipeSt Dd b'))
            ownMap' ∧
          (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
            HandRun f.cfg (fun x => β (sm.φ x)) ((s.ovars P).map β) (E.R.map β)
              (β fn.params.length) m') := by
  obtain ⟨s, hs, hst, hmid, ⟨b, st0, hb, hpre, hst0, hoff⟩, he, hret, hend, hJ, hc, hrv, hd,
    ⟨b1, as, hb1, hpre1, hn, has, har, hJa, hstB⟩⟩ := hH
  obtain ⟨f, sm, hf, hsm, hcfg⟩ := embCfg_some hret.retAt.choose_spec
  rw [hcfg] at hb hpre he hJ hb1
  rw [hb] at hb1
  have e1 : b1 = b := (Option.some.inj hb1).symm
  subst e1
  have hfc : D.checkCFG f.slots f.cfg f.invs = true := by
    have hm : f ∈ cfgs := List.mem_iff_getElem?.mpr ⟨ix, hf⟩
    have := List.all_eq_true.mp hchk f hm
    rwa [D.checkCFGF_eq] at this
  have hlw : D.Lowers sm = true :=
    List.all_eq_true.mp hl sm (List.mem_iff_getElem?.mpr ⟨ix, hsm⟩)
  refine ⟨s, f, sm, as, hs, hst, hf, hsm, ⟨b1, hb, hpre1⟩, hmid, has, hstB, ?_⟩
  intro hP I hI hstep hpres m m' hrun hIs hsk hdj hm hJm
  -- the renamed world
  have hinj : D.SlotInj (fun x => β (sm.φ x)) := fun a c e =>
    D.SlotMap.inj hlw _ _ (hβ.inj _ _ e)
  have hcfg' : (f.cfg.ren sm.φ).ren β = f.cfg.ren (fun x => β (sm.φ x)) := CFG.ren_ren _ _ _
  let own' : Var → Bool := fun x => ownOf E.own (γ x)
  have hown : ∀ x, own' (β x) = ownOf E.own x := fun x => by simp [own', hβ.l]
  let rv' : Var → Option Var := fun x => (rvOf E.rv (γ x)).map β
  have hrv' : ∀ x, rv' (β x) = (rvOf E.rv x).map β := fun x => by simp [rv', hβ.l]
  have hb0' : ((f.cfg.ren sm.φ).ren β)[0]? = some (b1.ren β) := cfg_ren_get hb
  have hflags : ∀ ops, D.PathPre ((f.cfg.ren sm.φ).ren β) 0 ops →
      D.runJCPreF ops D.JState.init = true := by
    rw [hcfg']; exact checkCFG_prefix_flags_ren hinj hfc
  obtain ⟨st0', hst0', hrs0⟩ := runJOps_ren_some' hβ.inj (D.renSt_init β) hst0
  have hoff' : Off (E.z0.map β) st0' := hoff.push hrs0
  have he' := he.ren hβ hown hrv'
  have hKC : ∀ x ∈ (SZ.ren β E.KC).1, x ∈ E.R.map β ∨ x ∈ (SZ.ren β E.KC).2 := by
    intro x hx
    obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hx
    rcases endB_sound hend y hy with h | h
    · exact .inl (List.mem_map_of_mem h)
    · exact .inr (List.mem_map_of_mem h)
  have hJ' : E.J = true ∨ ∀ ops, D.PathPre ((f.cfg.ren sm.φ).ren β) 0 ops →
      ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := by
    rcases Bool.or_eq_true _ _ ▸ hJ with h | h
    · exact .inl h
    · refine .inr fun ops hp o ho s' f' eo => ?_
      obtain ⟨o0, hp0, rfl⟩ := D.PathPre_ren hp
      obtain ⟨o1, ho1, rfl⟩ := List.mem_map.mp ho
      cases o1 <;> simp [D.JOp.ren] at eo
      exact noJpushB_sound h 0 _ hp0 _ ho1 _ _ rfl
  have hrun' : Steps P m (s.ren β).stmt (.ok m' .skip) := by rw [SK.stmt_ren, hst]; exact hrun
  have hwf : (s.ren β).WF := SK.WF.of_noMid ((SK.noMid_ren β s).mpr hmid)
  have hcl := (SK.callsB_sound hc).ren hβ.inj hown
  have hrvR : ∀ x v, rv' x = some v → v ∈ E.R.map β := fun x v h => by
    obtain ⟨v0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact List.mem_map_of_mem (hrv _ _ h0)
  -- the start, in the renamed world
  have hS' : (s.ren β).ovars P = (s.ovars P).map β := SK.ovars_ren P β s
  have hd' : ∀ r ∈ E.R.map β, r ∉ (s.ovars P).map β := fun r hr hs' => by
    obtain ⟨r0, h0, rfl⟩ := List.mem_map.mp hr
    exact hd r0 h0 (SK.ovars_sub P s _ ((mem_map_bij hβ).mp hs'))
  have has' : ∀ a ∈ arrRen β as, a.1 ∈ (s.ovars P).map β := fun a ha => by
    obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
    exact List.mem_map_of_mem (has a0 h0)
  have hn' : ((arrRen β as).map Prod.fst).Nodup := by
    have : (arrRen β as).map Prod.fst = (as.map Prod.fst).map β := by simp [arrRen]
    rw [this]; exact nodup_map_inj hβ.inj hn
  have har' : ∀ a ∈ arrRen β as, ∀ r, a.2 = some r → r ∈ E.R.map β := fun a ha r hr => by
    obtain ⟨a0, h0, rfl⟩ := List.mem_map.mp ha
    obtain ⟨r0, h1, rfl⟩ := Option.map_eq_some_iff.mp hr
    exact List.mem_map_of_mem (har a0 h0 r0 h1)
  have hst0'' : runJOps ((arrRen β as).flatMap arrOps) D.JState.init = some st0' := by
    rw [arrOps_ren, ← hpre1]; exact hst0'
  have hsk' : ∀ p ∈ sinksOf (arrRen β as), ∃ v, m.st p = some ⟨true, some v⟩ ∧ own' p = true ∧
      ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid := by
    intro p hp
    rw [sinksOf_ren] at hp
    obtain ⟨p0, h0, rfl⟩ := List.mem_map.mp hp
    rw [hown]; exact hsk p0 h0
  have hdj' : ∀ p ∈ sinksOf (arrRen β as), ∀ q ∈ sinksOf (arrRen β as), p ≠ q →
      ∀ i ∈ idsAt m p, i ∉ idsAt m q := by
    intro p hp q hq hpq
    rw [sinksOf_ren] at hp hq
    obtain ⟨p0, h0, rfl⟩ := List.mem_map.mp hp
    obtain ⟨q0, h1, rfl⟩ := List.mem_map.mp hq
    exact hdj p0 h0 q0 h1 (fun e => hpq (by rw [e]))
  have hm' : ∀ y ∈ (s.ovars P).map β, y ∉ sinksOf (arrRen β as) → ∀ sl, m.st y = some sl →
      (own' y = true → sl.own = true) ∧ (sl.own = true → sl.val = none) := by
    intro y hy hny sl hsl
    obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
    rw [hown]
    exact hm y0 h0 (fun e => hny (by rw [sinksOf_ren]; exact List.mem_map_of_mem e)) sl hsl
  have hJm' : E.J = false ∨ ∀ y ∈ (s.ovars P).map β, y ∉ sinksOf (arrRen β as) →
      (m.st y).isSome = true → own' y = false := by
    refine hJm.imp id fun h y hy hny hs => ?_
    obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
    rw [hown]
    exact h y0 h0 (fun e => hny (by rw [sinksOf_ren]; exact List.mem_map_of_mem e)) hs
  have hJa' : E.J = false ∨ sinksOf (arrRen β as) = [] := by
    rcases hJa with h | h
    · exact .inl h
    · exact .inr (by rw [sinksOf_ren, h]; rfl)
  obtain ⟨a0, ownMap, hag, hr⟩ :=
    relStart_argsJ hd' has' hn' har' hst0'' hsk' hdj' hm' hJa' hJm'
  have hr' : RelK P own' ((s.ovars P).map β) (E.R.map β) (s.ren β) m a0 ownMap :=
    (RelK.of_noMid ((SK.noMid_ren β s).mpr hmid)).mpr hr
  obtain ⟨q, b', ow', Dd, hq, hqb, hD, hrel⟩ :=
    stepsK_emb_at hP hrvR I hI hstep hpres hb0' hflags hpre.ren hst0' hoff' he' hKC hJ' hrun'
      hIs hwf hcl (fun x hx => by rw [hS'] at hx; exact hx) hag hr'
  rw [hcfg'] at hq
  obtain ⟨o, ho, ho'⟩ := D.PathPre_ren hq
  refine ⟨o, b', ow', Dd, ho, ho' ▸ hqb, hD, hrel, ?_⟩
  -- an owned result handed over (AGORA-1271)
  intro qf C' hfin
  have hF : FinAt E P (f.cfg.ren sm.φ) fn s := hcfg ▸ hret
  unfold FinAt at hF
  rw [hfin] at hF
  obtain ⟨-, -, hJf, ⟨offs, rfl, hoffs⟩, hwf', -, hresS, hothS⟩ := hF
  refine ⟨hresS, ?_⟩
  have hwh := hwf'.ren (φ := β)
  have ehand : (handOps fn.params.length offs).map (D.JOp.ren β) =
      handOps (β fn.params.length) (offs.map β) := by
    simp [handOps, D.JOp.ren]
  rw [ehand] at hwh
  rw [hJf] at he' hag
  have hJ'' : ∀ ops, D.PathPre ((f.cfg.ren sm.φ).ren β) 0 ops →
      ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f := hJ'.resolve_left (by simp [hJf])
  obtain ⟨q2, bb, blk, v, ow2, Dd2, hq2, hqb2, hv2, hl2, hst2, hmap2, hrun2, hnot2, hD2, hrel2⟩ :=
    stepsK_emb_hand hP hrvR I hI hstep hpres hb0' hflags hpre.ren hst0' hoff' he' hKC hJ'' hrun'
      hIs hwf hcl (fun x hx => by rw [hS'] at hx; exact hx) hag hr' hwh
      (fun r hr => by
        obtain ⟨r0, h0, rfl⟩ := List.mem_map.mp hr
        rcases hoffs r0 h0 with rfl | h
        · exact .inl rfl
        · exact .inr (List.mem_map_of_mem h))
      (List.mem_map_of_mem hresS)
      (fun x hx hne => by
        obtain ⟨x0, h0, rfl⟩ := List.mem_map.mp hx
        rw [hown]
        exact (hothS x0 h0 (fun e => hne (by rw [e]))).imp (fun h => List.mem_map_of_mem h) id)
  rw [hcfg'] at hq2
  obtain ⟨o', ho1, ho2⟩ := D.PathPre_ren hq2
  obtain ⟨o1, o2, rfl, e1, e2⟩ := List.map_eq_append_iff.mp ho2.symm
  exact ⟨o1, o2, bb, blk, v, ow2, Dd2, offs.map β, ho1, by rw [e1]; exact hqb2, e2, hv2, hl2,
    hst2, hmap2, hrun2, hnot2, hD2, hrel2⟩

/-- **The record, run renamed, on a typed store.** `FnEmb.ok_run` for the body
    with its variables renamed by a bijection: A2's run invariant, renamed. -/
theorem FnEmb.ok_run_at {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) {β γ : Nat → Nat} (hβ : Bij β γ) :
    ∃ s f sm as, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      s.noMid ∧ (∀ a ∈ as, a.1 ∈ s.ovars P) ∧ startB fn (ownOf E.own) E.J (s.ovars P) as = true ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) {ξ Γ F Δ} {m m' : Mem}
        (_ht : StmtT P ξ Γ F ((E.run fn).rename β) Δ) (_hi : A2.Inv m Γ F ((E.run fn).rename β))
        (_hc : Closed Γ ((E.run fn).rename β)) (_hcd : MemCodes P m)
        (_hsc : ((E.run fn).rename β).codesOK P) (_hz : HZ m Γ ((E.run fn).rename β))
        (_hrun : Steps P m ((E.run fn).rename β) (.ok m' .skip))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st (β p) = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q →
          ∀ i ∈ idsAt m (β p), i ∉ idsAt m (β q))
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st (β y) = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st (β y)).isSome = true →
          ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map β) (E.R.map β) m' (regsOff (E.R.map β) (wipeSt Dd b'))
            ownMap' ∧
          (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
            HandRun f.cfg (fun x => β (sm.φ x)) ((s.ovars P).map β) (E.R.map β)
              (β fn.params.length) m') := by
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, hstB, hrun⟩ :=
    (FnEmb.ok_sound hok).sim_ren hchk hl hβ
  refine ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, hstB, ?_⟩
  intro hP hPc ξ Γ F Δ m m' ht hi hc hcd hsc hz hr hsk hdj hm hJ
  refine hrun hP (RunInv P ((s.ovars P).map β)) (fun _ _ h => h.facts)
    (fun _ _ _ _ h hst => h.step hP hst) (fun _ _ _ _ h hst => h.pres hP hPc hst) hr ?_ hsk hdj
    hm hJ
  unfold RunInv
  rw [SK.stmt_ren, hst]
  refine ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, fun y hy => hi.nvS y ?_⟩
  obtain ⟨y0, h0, rfl⟩ := List.mem_map.mp hy
  rw [Stmt.vars_rename, ← hst]
  exact List.mem_map_of_mem (SK.vars_sub s y0 (SK.ovars_sub P s y0 h0))

/-! ## At a call -/

/-- A record's body renamed alike where its statement's variables are. -/
theorem SK.stmt_ren_congr {β σ : Var → Var} :
    ∀ (s : SK), s.noMid → (∀ v ∈ s.stmt.vars, β v = σ v) → s.stmt.rename β = s.stmt.rename σ := by
  intro s
  induction s with
  | skip | exit | panic => intro _ _; rfl
  | seq a b iha ihb =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append] at h ⊢
    rw [iha hm.1 (fun v hv => h v (.inl hv)), ihb hm.2 (fun v hv => h v (.inr hv))]
  | ite c a b iha ihb =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append] at h ⊢
    rw [Expr.rename_congr c (fun v hv => h v (.inl (.inl hv))),
      iha hm.1 (fun v hv => h v (.inl (.inr hv))), ihb hm.2 (fun v hv => h v (.inr hv))]
  | letNew x t k ih | letUndef x t k ih | letExpr x _ k ih | letLend x _ k ih | letMake x _ k ih | letVar x _ k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (.inl (.inl rfl)), Rhs.rename_congr _ (fun v hv => h v (.inl (.inr hv))),
      ih hm (fun v hv => h v (.inr hv))]
  | scope x k ih | rbind x k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl), ih hm (fun v hv => h v (.inr hv))]
  | «while» c k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append] at h ⊢
    rw [Expr.rename_congr c (fun v hv => h v (.inl hv)), ih hm (fun v hv => h v (.inr hv))]
  | block k ih | loop k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars] at h ⊢
    rw [ih hm h]
  | letcall x f args _ k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (.inl (.inl rfl)), List.map_congr_left (fun v hv => h v (.inl (.inr hv))),
      ih hm (fun v hv => h v (.inr hv))]
  | callc x c _ _ zs _ k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (by simp), h c (by simp), List.map_congr_left (fun v hv => h v (by simp [hv])),
      ih hm (fun v hv => h v (by simp [hv]))]
  | mid => intro hm; exact hm.elim
  | wrapEnd => intro hm; exact hm.elim
  | dtor => intro hm; exact hm.elim
  | chanNewMid => intro hm; exact hm.elim
  | letChanNew q k p x _ s ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Rhs.rename, Expr.rename, Stmt.vars, Rhs.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h q (.inl (.inl rfl)),
      h k (.inr (.inl (.inl rfl))),
      h p (.inr (.inr (.inl (.inl rfl)))),
      h x (.inr (.inr (.inr (.inl (.inl rfl))))),
      ih hm (fun v hv => h v (.inr (.inr (.inr (.inr hv)))))]
  | letChanSend x a y k ih | letChanRecv x _ a k ih | letChanClose x a k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (.inl (.inl rfl)), Rhs.rename_congr _ (fun v hv => h v (.inl (.inr hv))),
      ih hm (fun v hv => h v (.inr hv))]
  | letdMake x _ mk k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (.inl (.inl rfl)), Rhs.rename_congr _ (fun v hv => h v (.inl (.inr hv))),
      ih hm (fun v hv => h v (.inr hv))]
  | letdVar x _ y k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_append, List.mem_cons] at h ⊢
    rw [h x (.inl (.inl rfl)), Rhs.rename_congr _ (fun v hv => h v (.inl (.inr hv))),
      ih hm (fun v hv => h v (.inr hv))]
  | scopeD x _ k ih =>
    intro hm h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl), ih hm (fun v hv => h v (.inr hv))]
  | dtorEnd _ _ _ => intro hm; cases hm
  | assignExpr x e | assignVar x e =>
    intro _ h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl), Rhs.rename_congr _ (fun v hv => h v (.inr hv))]
  | push x y =>
    intro _ h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl), h y (.inr (.inl rfl))]
  | free x _ =>
    intro _ h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl)]
  | edit b x e =>
    intro _ h
    simp only [SK.stmt, Stmt.rename, Stmt.vars, List.mem_cons] at h ⊢
    rw [h x (.inl rfl), Edit.rename_congr _ (fun v hv => h v (.inr hv))]

theorem getElem?_of_drop {α : Type} {l : List α} {i : Nat} {a : α} {t : List α}
    (h : l.drop i = a :: t) : l[i]? = some a := by
  have := congrArg (·[0]?) h
  simpa [List.getElem?_drop] using this

/-- The renaming a direct call runs `E.run fn` under: `A2.callRen`, and the
    arguments written back at their slots. -/
def FnEmb.callR (E : FnEmb) (fn : Fn) (args : List Var) (base : Nat) (v : Var) : Var :=
  if E.gb fn ≤ v then args.getD (v - E.gb fn) 0 else callRen fn.params args base v

/-- The parameters' scopes, renamed by what renames each slot to its place in
    the frame. -/
theorem wrapParams_callR {ρ : Var → Var} {base : Nat} : ∀ (ps : List (PMode × Ty)) (s : Stmt) (i : Nat),
    (∀ j pt, ps[j]? = some pt → (∀ b, pt.1 ≠ .inout b) → ρ (i + j) = base + (i + j)) →
    (wrapParams ps 0 i s).rename ρ = wrapParams ps base i (s.rename ρ)
  | [], _, _, _ => rfl
  | (.inp, t) :: ps, s, i, h => by
    simp only [wrapParams, Stmt.rename, Nat.zero_add]
    rw [show ρ i = base + i from h 0 _ rfl (fun _ e => by cases e), wrapParams_callR ps s (i + 1) (fun j pt hj hm => by
      have := h (j + 1) pt (by simpa using hj) hm; rwa [show i + (j + 1) = i + 1 + j by omega] at this)]
  | (.sink, t) :: ps, s, i, h => by
    simp only [wrapParams, Stmt.rename, Nat.zero_add]
    rw [show ρ i = base + i from h 0 _ rfl (fun _ e => by cases e), wrapParams_callR ps s (i + 1) (fun j pt hj hm => by
      have := h (j + 1) pt (by simpa using hj) hm; rwa [show i + (j + 1) = i + 1 + j by omega] at this)]
  | (.inout _, t) :: ps, s, i, h =>
    wrapParams_callR ps s (i + 1) (fun j pt hj hm => by
      have := h (j + 1) pt (by simpa using hj) hm; rwa [show i + (j + 1) = i + 1 + j by omega] at this)

theorem FnEmb.callR_lt {E : FnEmb} {fn : Fn} {v : Var} (h : v < E.gb fn) (args : List Var) (base : Nat) :
    E.callR fn args base v = callRen fn.params args base v := by
  unfold FnEmb.callR; rw [ite_eq_right (Nat.not_le.mpr h)]

theorem FnEmb.callR_gb (E : FnEmb) (fn : Fn) (args : List Var) (base p : Nat) :
    E.callR fn args base (E.gb fn + p) = args.getD p 0 := by
  unfold FnEmb.callR; rw [ite_eq_left (Nat.le_add_right _ _), Nat.add_sub_cancel_left]

theorem rename_backS (ρ : Var → Var) : ∀ (l : List (Var × Var)) (s : Stmt),
    (backS l s).rename ρ = backS (l.map fun q => (ρ q.1, ρ q.2)) (s.rename ρ)
  | [], _ => rfl
  | (_, _) :: l, s => by rw [backS, rename_backS ρ l]; rfl

/-- **What a direct call runs of its callee is `E.run`, renamed.** -/
theorem FnEmb.run_callR (E : FnEmb) {fn : Fn} (hsrc : fn.body.src = true) (hvars : ∀ v ∈ fn.body.vars, v < fn.nvars)
    (args : List Var) (base : Nat) :
    (E.run fn).rename (E.callR fn args base) = wrapParams fn.wps base 0 (fn.inB args base) := by
  have hgb := E.nvars_lt_gb fn
  have hlt : ∀ v : Nat, v < fn.params.length + fn.nvars → E.callR fn args base v = callRen fn.params args base v :=
    fun v h => E.callR_lt (Nat.lt_trans h hgb) args base
  have hb : fn.body.rename (E.callR fn args base) = fn.body.rename (callRen fn.params args base) :=
    Stmt.rename_congr _ hsrc fun v hv => hlt v (Nat.lt_of_lt_of_le (hvars v hv) (Nat.le_add_left _ _))
  -- (the write-back: each argument at its slot, the parameter in its frame)
  let l' := (fn.thruBk.map fun p => (E.gb fn + p, p)).map fun q => (E.callR fn args base q.1, E.callR fn args base q.2)
  have hl : l' = fn.bks args base := by
    simp only [l', Fn.bks, List.map_map]
    refine List.map_congr_left fun p hp => ?_
    obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
    have hpl := (List.getElem?_eq_some_iff.mp ht).1
    simp only [Function.comp_def]
    rw [E.callR_gb, hlt p (Nat.lt_of_lt_of_le hpl (Nat.le_add_right _ _))]
    simp [callRen, ht]
  have h1 := rename_backS (E.callR fn args base) (fn.thruBk.map fun p => (E.gb fn + p, p)) fn.body
  rw [show List.map _ _ = fn.bks args base from hl, hb] at h1
  -- the parameters' scopes
  have hw := wrapParams_callR (ρ := E.callR fn args base) (base := base) fn.wps
    (backS (fn.thruBk.map fun p => (E.gb fn + p, p)) fn.body) 0 (fun i pt hi hm => ?_)
  · rw [FnEmb.run, hw, h1]; rfl
  · have hil : i < fn.params.length := by
      have := (List.getElem?_eq_some_iff.mp hi).1; simpa using this
    rw [Nat.zero_add, hlt i (Nat.lt_of_lt_of_le hil (Nat.le_add_right _ _))]
    unfold callRen
    split
    · rename_i b t h; exact absurd (Fn.wps_inout.mpr h ▸ hi) (fun e => hm b (by cases Option.some.inj e; rfl))
    · rfl

/-- **A certificate's record, run at a call.** What A2 runs of a call of `fn`
    on `args` at frame `base` is its body in its parameters' scopes, renamed
    by `callRen`. Where that renaming tells the body's variables apart, every
    run of it that ends, from a store A2's soundness starts from, in which
    each moved-in parameter owns a value (ids allocated, no two sharing one)
    that `own` drops, and in which each other variable of its frame (`ovars`:
    the body's variables but the call's non-sink arguments, which stay the
    caller's) owns as `own` says, holding no value where it does (nothing
    under `J`), has a path prefix of the extracted graph from the entry whose
    operations, read through the map and then a bijection of the slots that is
    `callRen` on the body's variables, run to a state the end store is related
    to, on the callee's slots. -/
theorem FnEmb.ok_call {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) (args : List Var) (base : Nat)
    (hσ : ∀ v ∈ (E.run fn).vars, ∀ w ∈ (E.run fn).vars,
      E.callR fn args base v = E.callR fn args base w → v = w) :
    ∃ s f sm as β, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      D.SlotInj β ∧ (∀ v ∈ (E.run fn).vars, β v = E.callR fn args base v) ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) (_hfn : fn ∈ P) {ξ Γ F Δ} {m m' : Mem}
        (_ht : StmtT P ξ Γ F (wrapParams fn.wps base 0 (fn.inB args base)) Δ) (_hi : A2.Inv m Γ F (wrapParams fn.wps base 0 (fn.inB args base))) (_hc : Closed Γ (wrapParams fn.wps base 0 (fn.inB args base)))
        (_hcd : MemCodes P m) (_hsc : (wrapParams fn.wps base 0 (fn.inB args base)).codesOK P) (_hz : HZ m Γ (wrapParams fn.wps base 0 (fn.inB args base)))
        (_hrun : Steps P m (wrapParams fn.wps base 0 (fn.inB args base)) (.ok m' .skip))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st (E.callR fn args base p) = some ⟨true, some v⟩ ∧
          ownOf E.own p = true ∧ ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q →
          ∀ i ∈ idsAt m (E.callR fn args base p), i ∉ idsAt m (E.callR fn args base q))
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl,
          m.st (E.callR fn args base y) = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as →
          (m.st (E.callR fn args base y)).isSome = true → ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren (fun x => β (sm.φ x)))) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R.map β) ∧
          FrameRelR ((s.ovars P).map (E.callR fn args base)) (E.R.map β) m'
            (regsOff (E.R.map β) (wipeSt Dd b')) ownMap' ∧
          (∀ q C', E.fin = some (q, C') → fn.params.length ∈ s.ovars P ∧
            HandRun f.cfg (fun x => β (sm.φ x)) ((s.ovars P).map (E.callR fn args base))
              (E.R.map β) (E.callR fn args base fn.params.length) m') := by
  let σ := E.callR fn args base
  obtain ⟨L, hL⟩ := swps_ext σ (E.run fn).vars hσ
  have hβ := swps_bij L
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hmid, has, -, hrun⟩ :=
    FnEmb.ok_run_at hok hchk hl hβ
  have hsv : ∀ v ∈ s.ovars P, swps L v = σ v := fun v hv =>
    hL v (hst ▸ SK.vars_sub s v (SK.ovars_sub P s v hv))
  have hbody (hsrc : fn.body.src = true) (hvars : ∀ v ∈ fn.body.vars, v < fn.nvars) :
      (E.run fn).rename (swps L) = wrapParams fn.wps base 0 (fn.inB args base) := by
    rw [← E.run_callR hsrc hvars, ← hst]
    exact SK.stmt_ren_congr s hmid (fun v hv => hL v (hst ▸ hv))
  have hsink : ∀ p ∈ sinksOf as, swps L p = σ p := fun p hp => by
    obtain ⟨r, hr⟩ := mem_sinksOf.mp hp
    exact hsv p (has _ hr)
  refine ⟨s, f, sm, as, swps L, hs, hst, hf, hsm, hb, hβ.inj, hL, ?_⟩
  intro hP hPc hfn ξ Γ F Δ m m' ht hi hc hcd hsc hz hr hsk hdj hm hJ
  have hbody := hbody (hP fn hfn).1 (hP fn hfn).2.2.1
  rw [← hbody] at ht hi hc hsc hz hr
  obtain ⟨o, b', ow, Dd, h1, h2, h3, h4⟩ := hrun hP hPc ht hi hc hcd hsc hz hr
    (fun p hp => by rw [hsink p hp]; exact hsk p hp)
    (fun p hp q hq hpq => by rw [hsink p hp, hsink q hq]; exact hdj p hp q hq hpq)
    (fun y hy hny sl hsl => hm y hy hny sl (by have e := hsv y hy; simp only [σ] at e; rw [← e]; exact hsl))
    (hJ.imp id fun h y hy hny => by have e := hsv y hy; simp only [σ] at e; rw [e]; exact h y hy hny)
  obtain ⟨h4, h5⟩ := h4
  refine ⟨o, b', ow, Dd, h1, h2, h3, by rwa [List.map_congr_left hsv] at h4, ?_⟩
  intro q C' hf
  obtain ⟨hm, hh⟩ := h5 q C' hf
  refine ⟨hm, ?_⟩
  have e := hsv _ hm
  simp only [σ] at e
  rw [e, List.map_congr_left hsv] at hh
  exact hh

end D.Tie
